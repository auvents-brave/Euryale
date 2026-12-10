internal import CoreLocation
public import MapKit
public import Stheno
public import SwiftUI

#if canImport(UIKit)
	internal import UIKit
#elseif canImport(AppKit)
	internal import AppKit
#endif

// MARK: - MapVectorArrow

/// One arrow of a ``MapVectorField``: a direction and a magnitude at a point.
///
/// The direction follows the current convention rather than the wind's — it is
/// the way the water (or whatever is drawn) flows *towards*, in degrees true.
public struct MapVectorArrow: Sendable, Equatable {

	/// Where the arrow is anchored. The shaft is drawn centred on it.
	public var coordinate: Coordinate

	/// The direction the arrow points, in degrees true.
	public var direction: Double

	/// How strong the vector is, in the caller's own unit — compared against
	/// ``MapVectorFieldStyle/reference`` to set the drawn length.
	public var magnitude: Double

	/// Creates an arrow.
	/// - Parameters:
	///   - coordinate: Where to anchor it.
	///   - direction: Degrees true, the way it points.
	///   - magnitude: Its strength, in the same unit as the style's reference.
	public init(coordinate: Coordinate, direction: Double, magnitude: Double) {
		self.coordinate = coordinate
		self.direction = direction
		self.magnitude = magnitude
	}
}

// MARK: - MapVectorFieldStyle

/// How a ``MapVectorField`` is drawn. Lengths are in screen points and stay
/// constant as the chart is zoomed, so the field reads the same at every scale.
public struct MapVectorFieldStyle: Equatable, Sendable {

	/// The arrow colour.
	public var color: Color

	/// The magnitude drawn at ``maximumLength``. Anything stronger is clamped,
	/// so one very fast node cannot shrink the rest of the field to nothing.
	public var reference: Double

	/// The length of a full-strength arrow, in screen points.
	public var maximumLength: Double

	/// The shaft width, in screen points.
	public var lineWidth: Double

	/// Below this fraction of ``reference`` an arrow is drawn as a slack dot
	/// instead: a vanishing vector has no meaningful direction to point in.
	public var slackFraction: Double

	/// Creates a style.
	/// - Parameters:
	///   - color: The arrow colour.
	///   - reference: The magnitude drawn at full length.
	///   - maximumLength: Full-strength arrow length in points.
	///   - lineWidth: Shaft width in points.
	///   - slackFraction: Fraction of `reference` below which a dot is drawn.
	public init(
		color: Color, reference: Double, maximumLength: Double = 34,
		lineWidth: Double = 1.6, slackFraction: Double = 0.06
	) {
		self.color = color
		self.reference = reference
		self.maximumLength = maximumLength
		self.lineWidth = lineWidth
		self.slackFraction = slackFraction
	}
}

// MARK: - MapVectorField

/// A field of arrows drawn as a single map overlay.
///
/// One overlay carries the whole field, so a grid of several hundred arrows
/// costs one renderer rather than several hundred annotations. Intended for a
/// tidal stream or a surface current; anything with a direction and a strength
/// at a point will do.
public struct MapVectorField: Equatable, Sendable {

	/// The arrows to draw.
	public var arrows: [MapVectorArrow]

	/// How to draw them.
	public var style: MapVectorFieldStyle

	/// Creates a field.
	/// - Parameters:
	///   - arrows: The arrows to draw.
	///   - style: How to draw them.
	public init(arrows: [MapVectorArrow], style: MapVectorFieldStyle) {
		self.arrows = arrows
		self.style = style
	}
}

// MARK: - The modifier

extension MapKitView {

	/// Draws a field of arrows over the chart, or clears it with `nil`.
	///
	/// - Parameter field: The field to draw.
	/// - Returns: A copy of the view carrying the field.
	public func vectorField(_ field: MapVectorField?) -> MapKitView {
		var copy = self
		copy.config.vectorField = field
		return copy
	}
}

#if !os(watchOS)

	// MARK: - VectorFieldOverlay

	/// The single `MKOverlay` carrying a whole ``MapVectorField``.
	final class VectorFieldOverlay: NSObject, MKOverlay {

		/// The arrows to draw.
		let arrows: [MapVectorArrow]

		/// How to draw them.
		let style: MapVectorFieldStyle

		/// The field's centre, as `MKOverlay` requires.
		let coordinate: CLLocationCoordinate2D

		/// The rectangle the arrows occupy, padded so a shaft reaching outside
		/// the last node's cell is not clipped away.
		let boundingMapRect: MKMapRect

		/// Wraps a field as an overlay.
		/// - Parameter field: The field to draw.
		init(field: MapVectorField) {
			arrows = field.arrows
			style = field.style
			var rect = MKMapRect.null
			for arrow in field.arrows {
				let point = MKMapPoint(
					CLLocationCoordinate2D(
						latitude: arrow.coordinate.latitude, longitude: arrow.coordinate.longitude))
				rect = rect.union(MKMapRect(origin: point, size: MKMapSize(width: 0, height: 0)))
			}
			// A generous pad: the overlay is only ever asked to draw, and too
			// small a rect silently clips the field's edges.
			let pad = max(rect.size.width, rect.size.height) * 0.1 + 1
			boundingMapRect = rect.isNull ? .world : rect.insetBy(dx: -pad, dy: -pad)
			coordinate =
				rect.isNull
				? CLLocationCoordinate2D(latitude: 0, longitude: 0)
				: MKMapPoint(x: rect.midX, y: rect.midY).coordinate
			super.init()
		}
	}

	// MARK: - VectorFieldRenderer

	/// Draws a ``VectorFieldOverlay``: one stroked arrow per node, sized in
	/// screen points so the field keeps its look at every zoom.
	final class VectorFieldRenderer: MKOverlayRenderer {

		/// The field being drawn.
		private let field: VectorFieldOverlay

		/// Creates the renderer.
		/// - Parameter overlay: The field overlay to draw.
		init(field overlay: VectorFieldOverlay) {
			field = overlay
			super.init(overlay: overlay)
		}

		override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
			guard !field.arrows.isEmpty, field.style.reference > 0 else { return }
			// Everything below is expressed in screen points and divided by the
			// zoom scale, which is what keeps an arrow the same size on screen
			// whatever the chart's scale.
			let scale = 1 / Double(zoomScale)
			let full = field.style.maximumLength * scale
			let width = field.style.lineWidth * scale
			let colour = PlatformColor(field.style.color).cgColor
			context.setLineCap(.round)
			context.setLineJoin(.round)
			context.setStrokeColor(colour)
			context.setFillColor(colour)
			context.setLineWidth(width)

			// Only the arrows whose anchor falls in the requested tile are drawn,
			// padded by a full arrow so one straddling the edge is not halved.
			let margin = full
			let wanted = mapRect.insetBy(dx: -margin, dy: -margin)

			for arrow in field.arrows {
				let anchor = MKMapPoint(
					CLLocationCoordinate2D(
						latitude: arrow.coordinate.latitude, longitude: arrow.coordinate.longitude))
				guard wanted.contains(anchor) else { continue }
				let centre = point(for: anchor)
				let strength = min(arrow.magnitude / field.style.reference, 1)

				guard strength >= field.style.slackFraction else {
					// Slack water: a dot, because a vanishing vector has no
					// direction worth drawing an arrow for.
					let radius = width
					context.fillEllipse(
						in: CGRect(
							x: centre.x - radius, y: centre.y - radius,
							width: radius * 2, height: radius * 2))
					continue
				}

				// Map points run +x east and +y *south*, so north is -y.
				let radians = arrow.direction * .pi / 180
				let length = full * strength
				let dx = sin(radians) * length
				let dy = -cos(radians) * length
				// The shaft is centred on the node: the arrow marks the water at
				// that point, it does not start there and travel somewhere else.
				let tail = CGPoint(x: centre.x - dx / 2, y: centre.y - dy / 2)
				let head = CGPoint(x: centre.x + dx / 2, y: centre.y + dy / 2)

				context.beginPath()
				context.move(to: tail)
				context.addLine(to: head)
				context.strokePath()

				// Two barbs swept back from the head, a third of the shaft long.
				let barb = max(length * 0.33, width * 2.5)
				for sweep in [2.6, -2.6] {
					let angle = radians + sweep
					context.beginPath()
					context.move(to: head)
					context.addLine(
						to: CGPoint(
							x: head.x + sin(angle) * barb,
							y: head.y - cos(angle) * barb))
					context.strokePath()
				}
			}
		}
	}

#endif
