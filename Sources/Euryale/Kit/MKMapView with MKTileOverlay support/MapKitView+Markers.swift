internal import CoreLocation
internal import CoreText
public import MapKit
public import Stheno
public import SwiftUI

#if canImport(UIKit)
	internal import UIKit
#elseif canImport(AppKit)
	internal import AppKit
#endif

// MARK: - MapPositionStyle

/// How a position marker is drawn on a ``MapKitView``. Common to any app using
/// the map; the colours are supplied by the caller.
public enum MapPositionStyle: Sendable {

	/// A filled dot with a white ring — a fixed position.
	case dot(Color)
	/// A dot with a small directional triangle (e.g. a moving position). The
	/// triangle uses `indicator`, which may differ from the `dot` colour, and
	/// points along the marker's direction.
	case heading(dot: Color, indicator: Color)
	/// A boat-hull silhouette oriented along the marker's direction, with a
	/// white outline for contrast. When no direction is known (e.g. stationary),
	/// the hull points north.
	case boatHull(Color)
	/// A coloured disc badge carrying a white SF Symbol glyph — for fixed,
	/// non-vessel objects such as aids to navigation, base stations, aircraft or
	/// chart marks. Always drawn upright (direction is ignored).
	case symbol(systemName: String, color: Color)
	/// An image-asset glyph (e.g. an official chart symbol) loaded from the host
	/// app's asset catalog by `name`, drawn as-is — or tinted with `tint` when set
	/// (for shapes whose colour the caller supplies, such as lateral buoys). Drawn
	/// upright (direction is ignored). Falls back to a dot when the asset is missing.
	case image(name: String, tint: Color?)
	/// A plain tinted mark shape — a pin, a square or a circle — drawn with the
	/// same white outline as ``dot(_:)``. For chart marks whose symbol is a basic
	/// shape rather than a glyph or an image.
	case shape(MapMarkerShape, Color)
}

/// The plain mark shapes available to ``MapPositionStyle/shape(_:_:)``.
public enum MapMarkerShape: Sendable {
	case pin, square, circle
}

// MARK: - MapTrackStyle

/// Visual style for a ``MapTrack`` polyline.
public struct MapTrackStyle: Equatable, Sendable {

	/// Base stroke colour.
	public var color: Color
	/// Width of the bright core line, in points.
	public var lineWidth: Double
	/// Width of the soft translucent halo drawn beneath the core, in points.
	/// Set to `lineWidth` or less to disable the glow.
	public var haloWidth: Double
	/// When `true`, the line fades from transparent at the first coordinate to
	/// opaque at the last (a gradient along the line's length).
	public var fadesAlongLength: Bool
	/// When `true`, the core line is dashed rather than solid — for predictor
	/// vectors (course/heading lines) that should read apart from a solid track.
	/// Ignored when ``fadesAlongLength`` is `true`.
	public var dashed: Bool

	/// Creates a track style.
	public init(
		color: Color = .blue,
		lineWidth: Double = 4,
		haloWidth: Double = 12,
		fadesAlongLength: Bool = true,
		dashed: Bool = false
	) {
		self.color = color
		self.lineWidth = lineWidth
		self.haloWidth = haloWidth
		self.fadesAlongLength = fadesAlongLength
		self.dashed = dashed
	}

	/// A blue line with a soft halo that fades along its length.
	public static var `default`: MapTrackStyle { .init() }
}

// MARK: - MapMarker

/// A position marker shown on a ``MapKitView``.
public struct MapMarker: Identifiable {

	/// Stable identity so the marker animates in place across updates.
	public let id: AnyHashable
	/// Where the marker is anchored.
	public var coordinate: Coordinate
	/// Direction in degrees clockwise from north, used by ``MapPositionStyle/heading(dot:indicator:)``.
	public var direction: Double?
	/// How the marker is drawn.
	public var style: MapPositionStyle
	/// Optional label drawn just below the marker (e.g. a vessel name).
	public var title: String?
	/// Drawing opacity in `0...1`. Use values below `1` to fade stale markers.
	public var opacity: Double

	/// Creates a marker.
	/// - Parameters:
	///   - id: Stable identity so the marker animates in place across updates.
	///   - coordinate: Anchor coordinate.
	///   - direction: Heading in degrees, for directional styles.
	///   - style: How the marker is drawn.
	///   - title: Optional label drawn just below the marker.
	///   - opacity: Drawing opacity in `0...1` (values below `1` fade the marker).
	public init(
		id: AnyHashable = UUID(),
		coordinate: Coordinate,
		direction: Double? = nil,
		style: MapPositionStyle,
		title: String? = nil,
		opacity: Double = 1
	) {
		self.id = id
		self.coordinate = coordinate
		self.direction = direction
		self.style = style
		self.title = title
		self.opacity = opacity
	}
}

// MARK: - MapTrack

/// A styled polyline drawn on a ``MapKitView``.
public struct MapTrack: Identifiable {

	/// Stable identity so the track animates in place across updates.
	public let id: AnyHashable
	/// The polyline's coordinates, in draw order (first → last).
	public var coordinates: [Coordinate]
	/// How the line is stroked.
	public var style: MapTrackStyle

	/// Creates a track.
	public init(id: AnyHashable = UUID(), coordinates: [Coordinate], style: MapTrackStyle = .default) {
		self.id = id
		self.coordinates = coordinates
		self.style = style
	}
}

// MARK: - MapVisibleRegion

/// The map's currently visible region — centre plus latitude/longitude span,
/// reported by `onVisibleRegion(_:)`. Use ``contains(_:)`` to keep only the
/// objects on screen (e.g. when drawing a large library only where it shows).
public struct MapVisibleRegion: Equatable, Sendable {

	/// The region's centre coordinate.
	public var center: Coordinate
	/// Full height of the region, in degrees of latitude.
	public var latitudeDelta: Double
	/// Full width of the region, in degrees of longitude.
	public var longitudeDelta: Double

	/// Creates a visible region.
	public init(center: Coordinate, latitudeDelta: Double, longitudeDelta: Double) {
		self.center = center
		self.latitudeDelta = latitudeDelta
		self.longitudeDelta = longitudeDelta
	}

	/// Whether `coordinate` lies within the region (antimeridian wrap is not
	/// handled — fine for a regional chart).
	public func contains(_ coordinate: Coordinate) -> Bool {
		abs(coordinate.latitude - center.latitude) <= latitudeDelta / 2
			&& abs(coordinate.longitude - center.longitude) <= longitudeDelta / 2
	}
}

// MARK: - MapKitView modifiers

extension MapKitView {

	/// Places position markers on the map, replacing any previously set.
	public func marking(_ markers: [MapMarker]) -> MapKitView {
		var copy = self
		copy.config.markers = markers
		return copy
	}

	/// Draws styled polylines on the map, replacing any previously set.
	public func tracking(_ tracks: [MapTrack]) -> MapKitView {
		var copy = self
		copy.config.tracks = tracks
		return copy
	}

	/// Filters which points of interest the map displays — on every platform,
	/// including the watchOS map.
	///
	/// - Parameter value: ``MapPointsOfInterest/all``, ``MapPointsOfInterest/none``,
	///   or ``MapPointsOfInterest/including(_:)`` naming the categories to keep.
	public func pointsOfInterest(_ value: MapPointsOfInterest) -> MapKitView {
		var copy = self
		copy.config.pointOfInterestFilter = value
		return copy
	}

	/// Draws a WMS tile layer beneath the map's tile overlays, or removes it when
	/// `source` is `nil`. Toggling is live. Has no effect on watchOS.
	///
	/// - Parameter source: The WMS underlay to show, or `nil` to remove it.
	public func wmsUnderlay(_ source: WMSTileSource?) -> MapKitView {
		var copy = self
		copy.config.wmsUnderlay = source
		return copy
	}

	#if !os(watchOS)
		/// Draws a raster chart whose tiles the app supplies, or removes it when
		/// `source` is `nil`. There may be one at each level, always under the
		/// tracks and the markers. Toggling is live.
		///
		/// - Parameters:
		///   - source: The chart to draw, or `nil` to remove it.
		///   - level: Whether it covers the map's place names.
		public func rasterChart(
			_ source: RasterChartSource?, level: RasterChartLevel = .aboveLabels
		) -> MapKitView {
			var copy = self
			copy.config.rasterCharts[level] = source
			return copy
		}
	#endif

	/// Replaces Apple's base map with a slippy-map tile layer (e.g. OpenStreetMap)
	/// drawn at the very bottom; `nil` restores Apple Maps. Toggling is live. Has
	/// no effect on watchOS.
	///
	/// - Parameter source: The base tile source to show, or `nil` for Apple Maps.
	public func baseTileSource(_ source: MapTileSource?) -> MapKitView {
		var copy = self
		copy.config.baseTileSource = source
		return copy
	}

	/// Caches every tile layer in the given App Group's shared container instead of
	/// the app's own sandbox Caches, so the cache survives app reinstalls and is
	/// shared with extensions. `nil` keeps the per-app cache. Has no effect on
	/// watchOS. (Still a `Caches` folder, so the system may reclaim it under genuine
	/// disk pressure — by design for regenerable tiles.)
	///
	/// - Parameter identifier: The App Group identifier, or `nil` for per-app caches.
	public func tileCacheAppGroup(_ identifier: String?) -> MapKitView {
		var copy = self
		copy.config.cacheAppGroup = identifier
		return copy
	}

	/// Locks the map's orientation, using `course` (COG) for course-up and
	/// `heading` (HDG) for head-up. The user cannot rotate the map by gesture.
	public func orientation(_ orientation: MapOrientation, course: Double? = nil, heading: Double? = nil)
		-> MapKitView
	{
		var copy = self
		copy.config.orientation = orientation
		copy.config.courseDegrees = course
		copy.config.headingDegrees = heading
		return copy
	}

	/// Enables autoscroll: the camera keeps the boat a third up from the bottom,
	/// auto-zooms (to `destination` if set, otherwise five hours ahead at
	/// `speedKnots`), and locks scroll / zoom — 3D tilt stays allowed. Disable for
	/// free panning.
	public func autoScroll(_ enabled: Bool, speedKnots: Double? = nil, destination: Coordinate? = nil)
		-> MapKitView
	{
		var copy = self
		copy.config.autoscroll = enabled
		copy.config.speedKnots = speedKnots
		copy.config.destination = destination
		return copy
	}

	/// Centres the map on `coordinate` once — the first time it becomes
	/// available (initial positioning) — then recentres only when `recenterToken`
	/// changes. Between those the map is free to pan; the marker still updates in
	/// place. Drive `recenterToken` from a "recentre" button.
	public func centering(on coordinate: Coordinate?, recenterToken: AnyHashable = 0) -> MapKitView {
		var copy = self
		copy.config.centerCoordinate = coordinate
		copy.config.recenterToken = recenterToken
		return copy
	}

	/// Keeps the map continuously centred on `coordinate` as it changes (no free
	/// panning) — for compact, glanceable maps such as a menu-bar item.
	public func following(_ coordinate: Coordinate?, span: Double = 0.02) -> MapKitView {
		var copy = self
		copy.config.centerCoordinate = coordinate
		copy.config.continuousFollow = true
		copy.config.zoomSpan = span
		return copy
	}

	/// Enables or disables user interaction (scroll / zoom / rotate / pitch).
	/// Disable for a passive, glanceable map.
	public func interactive(_ enabled: Bool) -> MapKitView {
		var copy = self
		copy.config.isInteractive = enabled
		return copy
	}

	/// Reports the id of a tapped marker, so the caller can present details for
	/// it. Not available on watchOS.
	public func onMarkerSelected(_ handler: @escaping (AnyHashable) -> Void) -> MapKitView {
		var copy = self
		copy.config.onSelectMarker = handler
		return copy
	}

	/// Reports the map's visible region once it settles after a pan, zoom or
	/// rotate (not continuously during the gesture), so the caller can filter
	/// what it draws to the screen. No-op on watchOS.
	public func onVisibleRegion(_ handler: @escaping (MapVisibleRegion) -> Void) -> MapKitView {
		var copy = self
		copy.config.onRegionSettled = handler
		return copy
	}

	/// Reports the chart coordinate of a single tap on open water (a tap on a
	/// marker selects it instead, via `onMarkerSelected(_:)`). Lets the caller
	/// pick points on the map — e.g. the start and end of a planned route. No-op
	/// on watchOS.
	public func onMapTap(_ handler: @escaping (Coordinate) -> Void) -> MapKitView {
		var copy = self
		copy.config.onMapTap = handler
		return copy
	}

	/// Reports the chart coordinate of a long-press (iOS / iPadOS) or a secondary
	/// (right) click (macOS) on open water — for raising a context menu at that
	/// point. A press on a marker is ignored (it selects the marker). No-op on
	/// watchOS / tvOS.
	public func onMapLongPress(_ handler: @escaping (Coordinate) -> Void) -> MapKitView {
		var copy = self
		copy.config.onMapLongPress = handler
		return copy
	}
}

// MARK: - Marker drawing (MapKit platforms)

#if !os(watchOS)

	/// A movable image annotation backing a ``MapMarker``. `coordinate` is
	/// `@objc dynamic` so MapKit animates the marker when the position updates.
	final class MarkerAnnotation: NSObject, MKAnnotation {
		@objc dynamic var coordinate: CLLocationCoordinate2D
		var image: PlatformImage
		/// Shifts the view so the glyph (not the labelled image's centre) anchors
		/// on the coordinate.
		var centerOffset: CGPoint
		let key: AnyHashable

		init(key: AnyHashable, coordinate: CLLocationCoordinate2D, image: PlatformImage, centerOffset: CGPoint) {
			self.key = key
			self.coordinate = coordinate
			self.image = image
			self.centerOffset = centerOffset
		}
	}

	enum MapMarkerImage {

		private static let glyphBox: CGFloat = 52
		private static var titleFont: PlatformFont { .systemFont(ofSize: 11, weight: .semibold) }

		/// Renders a marker bitmap for the given style, direction, optional title
		/// and opacity, in a UIKit-like top-left, y-down space on every platform.
		///
		/// The glyph (dot/triangle/hull) is drawn in a 52×52 box; when a title is
		/// present it sits just below, in a wider/taller canvas. The returned
		/// `centerOffset` shifts the annotation so the glyph — not the canvas
		/// centre — stays anchored on the coordinate.
		static func make(
			style: MapPositionStyle,
			direction: Double?,
			title: String?,
			opacity: Double
		) -> (image: PlatformImage, centerOffset: CGPoint) {
			var line: CTLine?
			var lineWidth: CGFloat = 0
			if let title, title.isEmpty == false {
				let attributes: [NSAttributedString.Key: Any] = [
					.font: titleFont,
					NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
				]
				let ctLine = CTLineCreateWithAttributedString(
					NSAttributedString(string: title, attributes: attributes)
				)
				line = ctLine
				lineWidth = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
			}
			let gap: CGFloat = 1
			let nameHeight = line == nil ? 0 : ceil(titleFont.ascender - titleFont.descender) + gap
			let width = max(glyphBox, ceil(lineWidth) + 10)
			let size = CGSize(width: width, height: glyphBox + nameHeight)
			let image = render(size: size) { ctx in
				ctx.setAlpha(CGFloat(opacity))
				let centre = CGPoint(x: width / 2, y: glyphBox / 2)
				switch style {
				case .dot(let color):
					drawDot(ctx, centre: centre, color: color)
				case .heading(let dot, let indicator):
					if let direction {
						drawTriangle(ctx, centre: centre, direction: direction, color: indicator)
					}
					drawDot(ctx, centre: centre, color: dot)
				case .boatHull(let color):
					// Stationary / no heading → point north.
					drawHull(ctx, centre: centre, direction: direction ?? 0, color: color)
				case .symbol(let systemName, let color):
					drawSymbolBadge(ctx, centre: centre, systemName: systemName, color: color)
				case .image(let name, let tint):
					drawChartSymbol(ctx, centre: centre, name: name, tint: tint)
				case .shape(let shape, let color):
					drawShape(ctx, centre: centre, shape: shape, color: color)
				}
				if let line {
					// Sit the label a touch closer to the hull (the glyph occupies
					// only the upper part of its box, leaving a gap below it).
					drawTitle(ctx, line: line, lineWidth: lineWidth, width: width, topY: glyphBox - 7)
				}
			}
			return (image, CGPoint(x: 0, y: nameHeight / 2))
		}

		/// Draws the title line, centred horizontally below the glyph, with a soft
		/// dark halo so it stays legible over the chart. The context is y-down, so
		/// we flip locally for upright glyphs.
		private static func drawTitle(
			_ ctx: CGContext, line: CTLine, lineWidth: CGFloat, width: CGFloat, topY: CGFloat
		) {
			ctx.saveGState()
			ctx.setShadow(offset: .zero, blur: 2.5, color: PlatformColor.black.withAlphaComponent(0.9).cgColor)
			ctx.setFillColor(PlatformColor.white.cgColor)
			ctx.textMatrix = .identity
			ctx.translateBy(x: (width - lineWidth) / 2, y: topY + titleFont.ascender)
			ctx.scaleBy(x: 1, y: -1)
			ctx.textPosition = .zero
			CTLineDraw(line, ctx)
			ctx.restoreGState()
		}

		private static func drawDot(_ ctx: CGContext, centre: CGPoint, color: Color) {
			let radius: CGFloat = 7
			ctx.setFillColor(PlatformColor.white.cgColor)
			ctx.fillEllipse(
				in: CGRect(
					x: centre.x - radius - 2, y: centre.y - radius - 2,
					width: (radius + 2) * 2, height: (radius + 2) * 2
				))
			ctx.setFillColor(PlatformColor(color).cgColor)
			ctx.fillEllipse(
				in: CGRect(
					x: centre.x - radius, y: centre.y - radius,
					width: radius * 2, height: radius * 2
				))
		}

		/// Draws a plain mark shape with the same white outline as ``drawDot``.
		private static func drawShape(_ ctx: CGContext, centre: CGPoint, shape: MapMarkerShape, color: Color) {
			switch shape {
			case .circle:
				drawDot(ctx, centre: centre, color: color)
			case .square:
				let side: CGFloat = 13
				let ring: CGFloat = 2
				let outer = CGRect(
					x: centre.x - side / 2 - ring, y: centre.y - side / 2 - ring,
					width: side + 2 * ring, height: side + 2 * ring)
				let inner = CGRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side)
				ctx.setFillColor(PlatformColor.white.cgColor)
				ctx.addPath(CGPath(roundedRect: outer, cornerWidth: 3.5, cornerHeight: 3.5, transform: nil))
				ctx.fillPath()
				ctx.setFillColor(PlatformColor(color).cgColor)
				ctx.addPath(CGPath(roundedRect: inner, cornerWidth: 2, cornerHeight: 2, transform: nil))
				ctx.fillPath()
			case .pin:
				// A teardrop: a round head over a triangle tapering to the tip,
				// drawn twice — inflated in white for the outline, then in colour.
				// Arc-free on purpose (a circle/triangle union), so the flipped
				// y-axis cannot invert an arc direction.
				func teardrop(head: CGFloat, spread: CGFloat, baseY: CGFloat, tipY: CGFloat, fill: CGColor) {
					ctx.setFillColor(fill)
					ctx.fillEllipse(
						in: CGRect(
							x: centre.x - head, y: centre.y - 4 - head,
							width: head * 2, height: head * 2))
					ctx.beginPath()
					ctx.move(to: CGPoint(x: centre.x - spread, y: centre.y + baseY))
					ctx.addLine(to: CGPoint(x: centre.x + spread, y: centre.y + baseY))
					ctx.addLine(to: CGPoint(x: centre.x, y: centre.y + tipY))
					ctx.closePath()
					ctx.fillPath()
				}
				teardrop(head: 8.5, spread: 7, baseY: 0.6, tipY: 12.6, fill: PlatformColor.white.cgColor)
				teardrop(head: 6.5, spread: 5.2, baseY: 0, tipY: 10, fill: PlatformColor(color).cgColor)
			}
		}

		private static func drawTriangle(_ ctx: CGContext, centre: CGPoint, direction: Double, color: Color) {
			ctx.saveGState()
			ctx.translateBy(x: centre.x, y: centre.y)
			ctx.rotate(by: CGFloat(direction) * .pi / 180)
			ctx.setFillColor(PlatformColor(color).cgColor)
			// Offset outwards from the dot's white ring (radius ~9) so the arrow
			// sits just clear of the circle.
			let triangle = CGMutablePath()
			triangle.move(to: CGPoint(x: 0, y: -23))
			triangle.addLine(to: CGPoint(x: -6.5, y: -13))
			triangle.addLine(to: CGPoint(x: 6.5, y: -13))
			triangle.closeSubpath()
			ctx.addPath(triangle)
			ctx.fillPath()
			ctx.restoreGState()
		}

		private static func drawHull(_ ctx: CGContext, centre: CGPoint, direction: Double, color: Color) {
			ctx.saveGState()
			ctx.translateBy(x: centre.x, y: centre.y)
			ctx.rotate(by: CGFloat(direction) * .pi / 180)
			// Hull pointing up (bow at top): pointed bow, flat transom.
			let hull = CGMutablePath()
			hull.move(to: CGPoint(x: 0, y: -16))
			hull.addQuadCurve(to: CGPoint(x: -5, y: 14), control: CGPoint(x: -9, y: 0))
			hull.addLine(to: CGPoint(x: 5, y: 14))
			hull.addQuadCurve(to: CGPoint(x: 0, y: -16), control: CGPoint(x: 9, y: 0))
			hull.closeSubpath()
			// White outline first, then the coloured fill on top.
			ctx.addPath(hull)
			ctx.setLineWidth(3)
			ctx.setLineJoin(.round)
			ctx.setStrokeColor(PlatformColor.white.cgColor)
			ctx.strokePath()
			ctx.addPath(hull)
			ctx.setFillColor(PlatformColor(color).cgColor)
			ctx.fillPath()
			ctx.restoreGState()
		}

		/// A coloured disc with a white ring carrying a white SF Symbol glyph — the
		/// fixed-object counterpart to the boat hull. Drawn upright (no rotation).
		private static func drawSymbolBadge(
			_ ctx: CGContext, centre: CGPoint, systemName: String, color: Color
		) {
			let radius: CGFloat = 11
			ctx.setFillColor(PlatformColor.white.cgColor)
			ctx.fillEllipse(
				in: CGRect(
					x: centre.x - radius - 2, y: centre.y - radius - 2,
					width: (radius + 2) * 2, height: (radius + 2) * 2))
			ctx.setFillColor(PlatformColor(color).cgColor)
			ctx.fillEllipse(
				in: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
			guard let glyph = symbolImage(systemName, pointSize: 13) else { return }
			let side: CGFloat = 15
			let aspect = CGFloat(glyph.height) / CGFloat(max(glyph.width, 1))
			let w = side
			let h = side * aspect
			let rect = CGRect(x: centre.x - w / 2, y: centre.y - h / 2, width: w, height: h)
			// The render context is y-down on both platforms, so flip locally to
			// draw the (y-up) symbol bitmap upright.
			ctx.saveGState()
			ctx.translateBy(x: rect.minX, y: rect.maxY)
			ctx.scaleBy(x: 1, y: -1)
			ctx.draw(glyph, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
			ctx.restoreGState()
		}

		/// Draws an image-asset chart symbol centred on the glyph box, scaled to fit.
		/// When `tint` is set the asset is treated as a template and recoloured (for
		/// shapes whose colour the caller supplies, e.g. lateral buoys); otherwise the
		/// asset's own colours are kept. Falls back to a plain dot when the asset is
		/// missing, so an unknown name never leaves the mark invisible.
		private static func drawChartSymbol(
			_ ctx: CGContext, centre: CGPoint, name: String, tint: Color?
		) {
			guard let glyph = chartAssetImage(name, tint: tint) else {
				drawDot(ctx, centre: centre, color: tint ?? .gray)
				return
			}
			let side: CGFloat = 34
			let aspect = CGFloat(glyph.height) / CGFloat(max(glyph.width, 1))
			let w = side
			let h = side * aspect
			let rect = CGRect(x: centre.x - w / 2, y: centre.y - h / 2, width: w, height: h)
			// The render context is y-down on both platforms, so flip locally to
			// draw the (y-up) symbol bitmap upright.
			ctx.saveGState()
			ctx.translateBy(x: rect.minX, y: rect.maxY)
			ctx.scaleBy(x: 1, y: -1)
			ctx.draw(glyph, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
			ctx.restoreGState()
		}

		/// Loads a named image asset from the host app's main bundle as a `CGImage`,
		/// optionally tinted. Returns `nil` when the asset is unknown.
		private static func chartAssetImage(_ name: String, tint: Color?) -> CGImage? {
			#if canImport(UIKit)
				guard var base = UIImage(named: name) else { return nil }
				if let tint {
					base = base.withTintColor(PlatformColor(tint), renderingMode: .alwaysTemplate)
				}
				return UIGraphicsImageRenderer(size: base.size).image { _ in base.draw(at: .zero) }.cgImage
			#elseif canImport(AppKit)
				guard let base = NSImage(named: name) else { return nil }
				let size = base.size
				guard size.width > 0, size.height > 0 else { return nil }
				if let tint {
					let tinted = NSImage(size: size)
					tinted.lockFocus()
					base.draw(at: .zero, from: CGRect(origin: .zero, size: size), operation: .sourceOver, fraction: 1)
					PlatformColor(tint).set()
					CGRect(origin: .zero, size: size).fill(using: .sourceAtop)
					tinted.unlockFocus()
					return tinted.cgImage(forProposedRect: nil, context: nil, hints: nil)
				}
				return base.cgImage(forProposedRect: nil, context: nil, hints: nil)
			#else
				return nil
			#endif
		}

		/// Rasterises an SF Symbol, tinted white, to a `CGImage` for compositing on
		/// the coloured badge. Returns `nil` when the symbol name is unknown.
		private static func symbolImage(_ name: String, pointSize: CGFloat) -> CGImage? {
			#if canImport(UIKit)
				let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .black)
				guard let base = UIImage(systemName: name)?.applyingSymbolConfiguration(config) else { return nil }
				let tinted = base.withTintColor(.white, renderingMode: .alwaysOriginal)
				return UIGraphicsImageRenderer(size: tinted.size).image { _ in tinted.draw(at: .zero) }.cgImage
			#elseif canImport(AppKit)
				let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .black)
				guard
					let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
						.withSymbolConfiguration(config)
				else { return nil }
				let size = base.size
				let tinted = NSImage(size: size)
				tinted.lockFocus()
				base.draw(at: .zero, from: CGRect(origin: .zero, size: size), operation: .sourceOver, fraction: 1)
				PlatformColor.white.set()
				CGRect(origin: .zero, size: size).fill(using: .sourceAtop)
				tinted.unlockFocus()
				return tinted.cgImage(forProposedRect: nil, context: nil, hints: nil)
			#else
				return nil
			#endif
		}

		#if canImport(UIKit)
			private static func render(size: CGSize, _ draw: (CGContext) -> Void) -> PlatformImage {
				UIGraphicsImageRenderer(size: size).image { ctx in draw(ctx.cgContext) }
			}
		#elseif canImport(AppKit)
			private static func render(size: CGSize, _ draw: (CGContext) -> Void) -> PlatformImage {
				let image = NSImage(size: size)
				image.lockFocus()
				if let ctx = NSGraphicsContext.current?.cgContext {
					ctx.translateBy(x: 0, y: size.height)
					ctx.scaleBy(x: 1, y: -1)
					draw(ctx)
				}
				image.unlockFocus()
				return image
			}
		#endif
	}

	// MARK: - MarkableMapRepresentable

	/// Renders ``MapKitView``'s markers, tracks and follow target onto the
	/// view's existing `MKMapView` (which already carries the tile overlays).
	#if os(macOS)
		struct MarkableMapRepresentable: NSViewRepresentable {
			let config: MapViewConfiguration

			func makeCoordinator() -> MarkableMapState { MarkableMapState() }
			func makeNSView(context: Context) -> MKMapView {
				installMap(coordinator: context.coordinator)
			}
			func updateNSView(_ map: MKMapView, context: Context) {
				updateMap(map, coordinator: context.coordinator)
			}
		}
	#else
		struct MarkableMapRepresentable: UIViewRepresentable {
			let config: MapViewConfiguration

			func makeCoordinator() -> MarkableMapState { MarkableMapState() }
			func makeUIView(context: Context) -> MKMapView {
				installMap(coordinator: context.coordinator)
			}
			func updateUIView(_ map: MKMapView, context: Context) {
				updateMap(map, coordinator: context.coordinator)
			}
		}
	#endif

	/// The platform-agnostic body of the two ``MarkableMapRepresentable`` variants,
	/// so the field list and update logic are written once.
	extension MarkableMapRepresentable {
		/// Wires the shared delegate and tap recogniser when the view is made. The
		/// coordinator (which SwiftUI keeps alive) owns the delegate; `MKMapView`'s
		/// `delegate` is weak, so the transient view's own delegate would otherwise be
		/// deallocated and custom rendering (vessel marker, tile overlays) would stop.
		func installMap(coordinator: MarkableMapState) -> MKMapView {
			let map = coordinator.map
			map.delegate = coordinator.mapDelegate
			coordinator.installMapTapIfNeeded(on: map)
			coordinator.addTileOverlaysIfNeeded(config.tileOverlays, appGroup: config.cacheAppGroup, on: map)
			if let region = config.initialRegion {
				map.setRegion(region, animated: false)
			}
			return map
		}

		/// Applies the current configuration to the map on every SwiftUI update.
		func updateMap(_ map: MKMapView, coordinator: MarkableMapState) {
			// Rotation is locked to the orientation setting; pan/zoom are locked in
			// autoscroll; 3D tilt stays allowed in both modes.
			map.isScrollEnabled = config.isInteractive && !config.autoscroll
			map.isZoomEnabled = config.isInteractive && !config.autoscroll
			#if !os(tvOS)
				// Rotation and pitch gestures don't exist on tvOS.
				map.isRotateEnabled = false
				map.isPitchEnabled = config.isInteractive
			#endif
			map.pointOfInterestFilter = config.pointOfInterestFilter.mkFilter
			coordinator.applyBaseTileSource(config.baseTileSource, appGroup: config.cacheAppGroup, on: map)
			coordinator.applyWMSUnderlay(config.wmsUnderlay, appGroup: config.cacheAppGroup, on: map)
			coordinator.applyRasterCharts(config.rasterCharts, on: map)
			coordinator.mapDelegate.onSelect = config.onSelectMarker
			coordinator.bindRegionSettled(config.onRegionSettled)
			coordinator.bindMapTap(config.onMapTap)
			coordinator.bindMapLongPress(config.onMapLongPress)
			coordinator.applyCamera(
				center: config.centerCoordinate, recenterToken: config.recenterToken,
				continuousFollow: config.continuousFollow, autoscroll: config.autoscroll,
				orientation: config.orientation, course: config.courseDegrees, heading: config.headingDegrees,
				speedKnots: config.speedKnots, destination: config.destination, zoomSpan: config.zoomSpan, on: map)
			coordinator.apply(markers: config.markers, tracks: config.tracks, on: map)
			coordinator.applyVectorField(config.vectorField, on: map)
		}
	}

	/// Diff state for ``MarkableMapRepresentable``: tracks which annotations and
	/// overlays are currently on the map so updates animate in place.
	@MainActor
	final class MarkableMapState {
		/// Owned here so it outlives the transient `MapKitView`/representable and
		/// keeps serving the map's (weak) delegate for the view's whole lifetime.
		let mapDelegate = MapDelegate()
		/// The map view itself — created ONCE here, not in the transient `MapKitView`
		/// struct, so a flurry of SwiftUI updates can't re-allocate it (and its tile
		/// overlays) and keep the chart from settling.
		let map = MKMapView()
		/// Whether the configured tile overlays have already been added (once).
		private var didAddTileOverlays = false

		/// Adds the configured tile overlays to the map exactly once.
		func addTileOverlaysIfNeeded(
			_ specs: [(cacheDirectory: String, urlTemplate: String)], appGroup: String?, on map: MKMapView
		) {
			guard !didAddTileOverlays else { return }
			didAddTileOverlays = true
			for spec in specs {
				// The level is always given: left out, it is not the same one on every
				// platform, and these tiles would cover the charts on some.
				map.addOverlay(
					CachedTileOverlay(
						directory: spec.cacheDirectory, urlTemplate: spec.urlTemplate, appGroup: appGroup,
						cover: chartCover),
					level: .aboveRoads)
			}
		}
		private var didInitialCenter = false
		private var lastRecenterToken: AnyHashable?
		private var annotations: [AnyHashable: MarkerAnnotation] = [:]
		private var overlays: [AnyHashable: (halo: MKPolyline, core: MKPolyline)] = [:]
		/// The coordinates each overlay was built from, so a track that keeps its
		/// point count but moves (a course predictor following the boat, the MOB
		/// return line) is rebuilt instead of frozen in place.
		private var lastCoordinates: [AnyHashable: [Coordinate]] = [:]
		/// The style each overlay was built with — a style-only edit (e.g. a route
		/// recoloured in the library) must rebuild the overlay too.
		private var trackStyleCache: [AnyHashable: MapTrackStyle] = [:]
		/// The most recently applied markers, kept so directional glyphs can be
		/// re-rendered against a new map rotation without a SwiftUI update.
		private var lastMarkers: [MapMarker] = []
		/// The map rotation (degrees) the marker images were last rendered for.
		private var renderedHeading: Double = 0
		/// Whether the rotation-tracking callback has been installed.
		private var observingRegion = false
		/// Whether the tap recogniser has been attached to the map.
		private var didInstallMapTap = false
		/// The WMS underlay currently applied, kept to detect changes.
		private var wmsUnderlaySource: WMSTileSource?
		/// The live WMS underlay overlay, so it can be removed or replaced.
		private var wmsUnderlayOverlay: MKTileOverlay?
		/// The raster charts currently applied, so they can be removed or replaced.
		private(set) var rasterChartOverlays: [RasterChartLevel: RasterChartOverlay] = [:]
		/// Tells the tiles under the charts where they are hidden.
		let chartCover = RasterChartCover()
		/// Hides Apple's base map while the charts cover the whole view.
		private(set) var curtain: BaseMapCurtain?
		/// The parts of the charts to draw anew.
		private var staleRects: [ObjectIdentifier: [MKMapRect]] = [:]
		/// Lifts the curtain if it stays unknown whether the charts cover the view.
		private var curtainDoubt: Task<Void, Never>?
		/// Fetches again the tiles wrongly left out under the charts.
		private var underlyingReload: Task<Void, Never>?
		/// The base tile source currently applied, kept to detect changes.
		private var baseTileSource: MapTileSource?
		/// The live base tile overlay, so it can be removed or replaced.
		private var baseTileOverlay: MKTileOverlay?
		/// The vector field currently applied, kept to detect changes.
		private var vectorField: MapVectorField?
		/// The live vector-field overlay, so it can be removed or replaced.
		private var vectorFieldOverlay: VectorFieldOverlay?

		/// Adds, removes or replaces the arrow field to match `field`, drawn
		/// above the chart layers but below the markers and tracks. Idempotent:
		/// a repeat call with the same field does nothing, which matters because
		/// the field is rebuilt on a clock and the map updates many times a
		/// second.
		///
		/// - Parameters:
		///   - field: The field to draw, or `nil` to clear it.
		///   - map: The map to draw it on.
		func applyVectorField(_ field: MapVectorField?, on map: MKMapView) {
			guard field != vectorField else { return }
			vectorField = field
			if let existing = vectorFieldOverlay {
				map.removeOverlay(existing)
				vectorFieldOverlay = nil
			}
			guard let field, !field.arrows.isEmpty else { return }
			let overlay = VectorFieldOverlay(field: field)
			vectorFieldOverlay = overlay
			map.addOverlay(overlay, level: .aboveLabels)
		}

		/// Attaches a single tap recogniser to the map (once), routed to the
		/// delegate which converts the point and forwards a coordinate.
		func installMapTapIfNeeded(on map: MKMapView) {
			guard !didInstallMapTap else { return }
			didInstallMapTap = true
			mapDelegate.tappedMap = map
			#if canImport(UIKit)
				let recognizer = UITapGestureRecognizer(
					target: mapDelegate, action: #selector(MapDelegate.handleMapTap(_:)))
				recognizer.delegate = mapDelegate
				// Never swallow the touch — MapKit keeps its own pan/selection handling,
				// and the delegate simply ignores taps when no handler is bound.
				recognizer.cancelsTouchesInView = false
				map.addGestureRecognizer(recognizer)
				// A long-press (held finger) for the context menu, alongside the tap.
				let longPress = UILongPressGestureRecognizer(
					target: mapDelegate, action: #selector(MapDelegate.handleMapLongPress(_:)))
				longPress.delegate = mapDelegate
				longPress.cancelsTouchesInView = false
				map.addGestureRecognizer(longPress)
			#elseif canImport(AppKit)
				let recognizer = NSClickGestureRecognizer(
					target: mapDelegate, action: #selector(MapDelegate.handleMapTap(_:)))
				map.addGestureRecognizer(recognizer)
				// A secondary (right) click for the context menu.
				let rightClick = NSClickGestureRecognizer(
					target: mapDelegate, action: #selector(MapDelegate.handleMapLongPress(_:)))
				rightClick.buttonMask = 0x2
				map.addGestureRecognizer(rightClick)
			#endif
		}

		/// Installs (or clears) the public map-tap callback, wrapping the delegate's
		/// CoreLocation coordinate as a Stheno ``Coordinate``.
		func bindMapTap(_ handler: ((Coordinate) -> Void)?) {
			guard let handler else {
				mapDelegate.onMapTap = nil
				return
			}
			mapDelegate.onMapTap = { coordinate in
				handler(Coordinate(latitude: coordinate.latitude, longitude: coordinate.longitude))
			}
		}

		/// Installs (or clears) the public map-long-press callback, wrapping the
		/// delegate's CoreLocation coordinate as a Stheno ``Coordinate``.
		func bindMapLongPress(_ handler: ((Coordinate) -> Void)?) {
			guard let handler else {
				mapDelegate.onMapLongPress = nil
				return
			}
			mapDelegate.onMapLongPress = { coordinate in
				handler(Coordinate(latitude: coordinate.latitude, longitude: coordinate.longitude))
			}
		}

		/// Installs (or clears) the public "region settled" callback, translating the
		/// map's `MKCoordinateRegion` into a ``MapVisibleRegion`` for the caller.
		func bindRegionSettled(_ handler: ((MapVisibleRegion) -> Void)?) {
			guard let handler else {
				mapDelegate.onRegionSettled = nil
				return
			}
			mapDelegate.onRegionSettled = { map in
				let region = map.region
				handler(
					MapVisibleRegion(
						center: Coordinate(
							latitude: region.center.latitude, longitude: region.center.longitude),
						latitudeDelta: region.span.latitudeDelta,
						longitudeDelta: region.span.longitudeDelta))
			}
		}

		/// Adds, removes or replaces the opaque base tile layer to match `source`,
		/// drawn at the very bottom (so it replaces Apple's base map). Idempotent: a
		/// repeat call with the same source does nothing.
		func applyBaseTileSource(_ source: MapTileSource?, appGroup: String?, on map: MKMapView) {
			guard source != baseTileSource else { return }
			baseTileSource = source
			if let existing = baseTileOverlay {
				map.removeOverlay(existing)
				baseTileOverlay = nil
			}
			if let source {
				// Full-zoom, opaque, content-replacing — and inserted at the bottom so
				// it sits under the WMS underlay, the seamark tiles and the markers.
				// (Apple's base is hidden — a pure OSM chart.) Black gaps while a tile
				// loads are avoided by a persistent on-disk cache, not by Apple showing
				// through: see the App Group cache (`tileCacheAppGroup`).
				let overlay = CachedTileOverlay(
					directory: source.cacheDirectory, urlTemplate: source.urlTemplate,
					appGroup: source.appGroup ?? appGroup,
					minimumZ: 0, maximumZ: 19, canReplaceMapContent: true, cover: chartCover)
				baseTileOverlay = overlay
				map.insertOverlay(overlay, at: 0, level: .aboveRoads)
			}
			updateCurtain(on: map)
		}

		/// Adds, removes or replaces the WMS underlay to match `source`, drawing it
		/// beneath the tile overlays (and the markers/tracks). Idempotent: a repeat
		/// call with the same source does nothing.
		func applyWMSUnderlay(_ source: WMSTileSource?, appGroup: String?, on map: MKMapView) {
			guard source != wmsUnderlaySource else { return }
			wmsUnderlaySource = source
			if let existing = wmsUnderlayOverlay {
				map.removeOverlay(existing)
				wmsUnderlayOverlay = nil
			}
			if let source {
				let overlay = WMSTileOverlay(
					directory: source.cacheDirectory, getMapBaseURL: source.getMapBaseURL, appGroup: appGroup,
					cover: chartCover)
				wmsUnderlayOverlay = overlay
				if let baseTileOverlay {
					map.insertOverlay(overlay, above: baseTileOverlay)
				} else {
					map.insertOverlay(overlay, at: 0, level: .aboveRoads)
				}
			}
		}

		/// Adds, removes or replaces the raster charts to match `sources`: under
		/// the map's labels, over all other tiles; or over the labels, and under
		/// all else there. Idempotent, as the others are.
		func applyRasterCharts(_ sources: [RasterChartLevel: RasterChartSource], on map: MKMapView) {
			var hasChanged = false
			let hadCharts = chartCover.isInUse
			for level in RasterChartLevel.allCases {
				let previous = rasterChartOverlays[level]
				guard sources[level] != previous?.source else { continue }
				hasChanged = true
				let overlay = sources[level].map { source in
					RasterChartOverlay(source: source) { [weak self, weak map] tile in
						guard let self, let map else { return }
						chartTileArrived(tile, at: level, of: source, on: map)
					}
				}
				rasterChartOverlays[level] = overlay
				// The new one goes in before the old one goes, or the map would flash.
				if let overlay {
					switch level {
					case .belowLabels: map.addOverlays([overlay, overlay.detail], level: .aboveRoads)
					case .aboveLabels:
						map.insertOverlay(overlay.detail, at: 0, level: .aboveLabels)
						map.insertOverlay(overlay, at: 0, level: .aboveLabels)
					}
				}
				if let previous { map.removeOverlays([previous, previous.detail]) }
			}
			guard hasChanged else { return }
			chartCover.charts = RasterChartLevel.allCases.compactMap { rasterChartOverlays[$0]?.tiles }
			if chartCover.forgetHidden() { reloadUnderlyingTiles(on: map) }
			// Down until it is known whether there is a chart here, so as not to show
			// the base map for a moment only.
			if !hadCharts, chartCover.isInUse, baseTileSource == nil { setCurtain(true, on: map) }
			chartsDidMove(on: map)
		}

		private func chartTileArrived(
			_ tile: TileIndex, at level: RasterChartLevel, of source: RasterChartSource, on map: MKMapView
		) {
			guard let overlay = rasterChartOverlays[level], overlay.source == source else { return }
			redraw(tile.mapRect, of: overlay, on: map)
			if chartCover.hasWronglyHidden(tile), underlyingReload == nil {
				underlyingReload = Task { [weak self, weak map] in
					try? await Task.sleep(for: .milliseconds(300))
					guard let self, let map else { return }
					underlyingReload = nil
					if chartCover.forgetHidden() { reloadUnderlyingTiles(on: map) }
				}
			}
			updateCurtain(on: map)
		}

		/// Draws a part of a chart anew, together with those that follow closely:
		/// MapKit begins again at each request, and shows nothing until it is done.
		private func redraw(_ rect: MKMapRect, of overlay: RasterChartOverlay, on map: MKMapView) {
			let id = ObjectIdentifier(overlay)
			let isWaiting = staleRects[id] != nil
			staleRects[id, default: []].append(rect)
			guard !isWaiting else { return }
			Task { [weak self, weak map] in
				try? await Task.sleep(for: .milliseconds(100))
				guard let self, let rects = staleRects.removeValue(forKey: id), let map else { return }
				let renderer = map.renderer(for: overlay)
				for rect in rects { renderer?.setNeedsDisplay(rect) }
			}
		}

		private func reloadUnderlyingTiles(on map: MKMapView) {
			for overlay in map.overlays where overlay is CachedTileOverlay {
				(map.renderer(for: overlay) as? MKTileOverlayRenderer)?.reloadData()
			}
		}

		/// Has the charts fetch what has come into view first.
		func chartsDidMove(on map: MKMapView) {
			guard chartCover.isInUse, let area = chartArea(on: map) else { return }
			#if os(macOS)
				let scale = map.window?.backingScaleFactor ?? 2
			#else
				let scale = map.traitCollection.displayScale
			#endif
			for chart in chartCover.charts { chart.look(at: area, scale: max(1, Int(scale.rounded()))) }
			updateCurtain(on: map)
		}

		/// The tiles in view, at the zoom level the map draws at.
		private func chartArea(on map: MKMapView) -> RasterChartTiles.Area? {
			let (visible, width) = (map.visibleMapRect, map.bounds.width)
			guard width > 0, visible.width > 0, let level = chartCover.charts.lazy.compactMap(\.level).first
			else { return nil }
			let area = RasterChartTiles.Area(visible, zoomScale: width / visible.width)
			// MapKit picks between two levels in its own way.
			return abs(level - area.zoom) == 1 ? RasterChartTiles.Area(visible, zoom: level) : area
		}

		/// Hides Apple's base map while the charts cover the view, and shows it
		/// again as soon as they do not.
		private func updateCurtain(on map: MKMapView) {
			let isHidden =
				baseTileSource == nil && chartCover.isInUse
				? chartArea(on: map).flatMap(chartCover.hides) : false
			if let isHidden {
				curtainDoubt?.cancel()
				curtainDoubt = nil
				setCurtain(isHidden, on: map)
			} else if curtain != nil, curtainDoubt == nil {
				curtainDoubt = Task { [weak self, weak map] in
					try? await Task.sleep(for: .seconds(3))
					guard !Task.isCancelled, let self, let map else { return }
					curtainDoubt = nil
					setCurtain(false, on: map)
				}
			}
		}

		private func setCurtain(_ isDown: Bool, on map: MKMapView) {
			if let curtain, !isDown {
				map.removeOverlay(curtain)
				self.curtain = nil
			} else if curtain == nil, isDown {
				let curtain = BaseMapCurtain()
				self.curtain = curtain
				map.insertOverlay(curtain, at: 0, level: .aboveRoads)
			}
		}

		func apply(markers: [MapMarker], tracks: [MapTrack], on map: MKMapView) {
			// Install the rotation observer once, so directional markers stay
			// aligned to the chart when the map rotates (course-up, head-up).
			if !observingRegion {
				observingRegion = true
				mapDelegate.onRegionChange = { [weak self] map in
					self?.headingDidChange(on: map)
					self?.chartsDidMove(on: map)
				}
			}
			applyTracks(tracks, on: map)
			applyMarkers(markers, on: map)
		}

		// MARK: Camera — orientation, follow and autoscroll

		/// Boat sits a third up from the bottom in autoscroll, so the look-at point
		/// is ahead of it by this fraction of the forward-visible distance.
		private static let lookAheadFraction = 0.25
		/// Maps a forward-visible ground distance to an `MKMapCamera` distance —
		/// tune on device (it depends on MapKit's field of view and the view size).
		private static let zoomDistanceFactor = 2.2
		/// Smallest forward-visible distance, so the view never collapses when stopped.
		private static let minForwardMetres = 600.0

		/// Drives the camera: the orientation heading always, plus continuous-follow
		/// or autoscroll centring/zoom. In plain pan mode it only (re)centres on
		/// demand, leaving the user's pan and zoom alone.
		func applyCamera(
			center: Coordinate?, recenterToken: AnyHashable,
			continuousFollow: Bool, autoscroll: Bool,
			orientation: MapOrientation, course: Double?, heading: Double?,
			speedKnots: Double?, destination: Coordinate?,
			zoomSpan: Double, on map: MKMapView
		) {
			guard let center else { return }
			let boat = CLLocationCoordinate2D(center)
			let target = Self.resolveHeading(
				orientation, course: course, heading: heading, fallback: map.camera.heading)

			if autoscroll {
				let forward = Self.autoscrollForward(
					boat: boat, destination: destination, speedKnots: speedKnots,
					current: map.camera.centerCoordinateDistance / Self.zoomDistanceFactor)
				let bearing = course ?? heading ?? target
				let lookAt = Self.project(boat, bearing: bearing, metres: forward * Self.lookAheadFraction)
				// Keep the user's 3D tilt (pitch); lock everything else.
				let camera = MKMapCamera(
					lookingAtCenter: lookAt, fromDistance: forward * Self.zoomDistanceFactor,
					pitch: map.camera.pitch, heading: target)
				map.setCamera(camera, animated: didInitialCenter)
				didInitialCenter = true
				return
			}

			let recentre: Bool
			if continuousFollow {
				recentre = true
			} else if !didInitialCenter {
				recentre = true
				lastRecenterToken = recenterToken
			} else if recenterToken != lastRecenterToken {
				recentre = true
				lastRecenterToken = recenterToken
			} else {
				recentre = false
			}
			guard recentre || abs(map.camera.heading - target) > 0.5 else { return }

			let lookAt = recentre ? boat : map.camera.centerCoordinate
			let distance =
				(continuousFollow || !didInitialCenter)
				? Self.cameraDistance(forSpan: zoomSpan)
				: map.camera.centerCoordinateDistance
			let camera = MKMapCamera(
				lookingAtCenter: lookAt, fromDistance: distance, pitch: map.camera.pitch, heading: target)
			map.setCamera(camera, animated: didInitialCenter)
			didInitialCenter = true
		}

		private static func resolveHeading(
			_ orientation: MapOrientation, course: Double?, heading: Double?, fallback: Double
		) -> Double {
			switch orientation {
			case .northUp: return 0
			case .headUp: return heading ?? course ?? fallback
			case .courseUp: return course ?? heading ?? fallback
			}
		}

		private static func autoscrollForward(
			boat: CLLocationCoordinate2D, destination: Coordinate?, speedKnots: Double?, current: Double
		) -> Double {
			if let destination {
				let metres = CLLocation(latitude: boat.latitude, longitude: boat.longitude)
					.distance(from: CLLocation(latitude: destination.latitude, longitude: destination.longitude))
				return max(minForwardMetres, metres * 1.15)  // a little past the waypoint
			}
			if let speedKnots, speedKnots > 0.3 {
				return max(minForwardMetres, speedKnots * 1852.0 * 5.0)  // five hours ahead
			}
			return max(minForwardMetres, current)
		}

		private static func cameraDistance(forSpan span: Double) -> Double {
			max(minForwardMetres, span * 111_320.0 * zoomDistanceFactor)
		}

		/// The point `metres` ahead of `coord` along `bearing` (great-circle).
		private static func project(
			_ coord: CLLocationCoordinate2D, bearing: Double, metres: Double
		) -> CLLocationCoordinate2D {
			let angular = metres / 6_371_000.0
			let theta = bearing * .pi / 180
			let phi1 = coord.latitude * .pi / 180
			let lambda1 = coord.longitude * .pi / 180
			let phi2 = asin(sin(phi1) * cos(angular) + cos(phi1) * sin(angular) * cos(theta))
			let lambda2 = lambda1 + atan2(sin(theta) * sin(angular) * cos(phi1), cos(angular) - sin(phi1) * sin(phi2))
			return CLLocationCoordinate2D(latitude: phi2 * 180 / .pi, longitude: lambda2 * 180 / .pi)
		}

		/// Re-renders the directional markers when the map's rotation changes, so a
		/// boat hull keeps pointing along its true heading on the chart instead of
		/// staying fixed to the screen. Gated on a meaningful heading delta so pans
		/// and zooms (which also change the visible region) don't re-render.
		private func headingDidChange(on map: MKMapView) {
			let heading = map.camera.heading
			guard abs(heading - renderedHeading) > 0.25 else { return }
			applyMarkers(lastMarkers, on: map)
		}

		private func applyMarkers(_ markers: [MapMarker], on map: MKMapView) {
			lastMarkers = markers
			// Counter-rotate directional glyphs by the map's rotation so they stay
			// aligned to true north on the chart; the label stays upright because
			// it is drawn separately from the rotated glyph.
			let heading = map.camera.heading
			renderedHeading = heading
			var seen = Set<AnyHashable>()
			for marker in markers {
				seen.insert(marker.id)
				let glyphDirection: Double?
				switch marker.style {
				case .boatHull: glyphDirection = (marker.direction ?? 0) - heading
				default: glyphDirection = marker.direction.map { $0 - heading }
				}
				let rendered = MapMarkerImage.make(
					style: marker.style, direction: glyphDirection,
					title: marker.title, opacity: marker.opacity
				)
				let coordinate = CLLocationCoordinate2D(marker.coordinate)
				if let existing = annotations[marker.id] {
					existing.coordinate = coordinate
					existing.image = rendered.image
					existing.centerOffset = rendered.centerOffset
					if let view = map.view(for: existing) {
						view.image = rendered.image
						view.centerOffset = rendered.centerOffset
					}
				} else {
					let annotation = MarkerAnnotation(
						key: marker.id, coordinate: coordinate,
						image: rendered.image, centerOffset: rendered.centerOffset
					)
					annotations[marker.id] = annotation
					map.addAnnotation(annotation)
				}
			}
			for (key, annotation) in annotations where !seen.contains(key) {
				map.removeAnnotation(annotation)
				annotations[key] = nil
			}
		}

		private func applyTracks(_ tracks: [MapTrack], on map: MKMapView) {
			let delegate = map.delegate as? MapDelegate
			var seen = Set<AnyHashable>()
			for track in tracks {
				seen.insert(track.id)
				if lastCoordinates[track.id] == track.coordinates,
					trackStyleCache[track.id] == track.style
				{
					continue
				}
				removeTrack(track.id, on: map)
				guard track.coordinates.count >= 2 else { continue }

				var coords = track.coordinates.map(CLLocationCoordinate2D.init)
				// Geodesic so a leg follows the great circle (matching the router's
				// great-circle distances) rather than a straight line in the map's
				// projection.
				let halo = MKGeodesicPolyline(coordinates: &coords, count: coords.count)
				let core = MKGeodesicPolyline(coordinates: &coords, count: coords.count)
				delegate?.trackStyles[ObjectIdentifier(halo)] = (track.style, true)
				delegate?.trackStyles[ObjectIdentifier(core)] = (track.style, false)
				overlays[track.id] = (halo, core)
				lastCoordinates[track.id] = track.coordinates
				trackStyleCache[track.id] = track.style
				map.addOverlay(halo, level: .aboveLabels)
				map.addOverlay(core, level: .aboveLabels)
			}
			for key in overlays.keys where !seen.contains(key) {
				removeTrack(key, on: map)
			}
		}

		private func removeTrack(_ id: AnyHashable, on map: MKMapView) {
			guard let pair = overlays[id] else { return }
			let delegate = map.delegate as? MapDelegate
			map.removeOverlay(pair.halo)
			map.removeOverlay(pair.core)
			delegate?.trackStyles[ObjectIdentifier(pair.halo)] = nil
			delegate?.trackStyles[ObjectIdentifier(pair.core)] = nil
			overlays[id] = nil
			lastCoordinates[id] = nil
			trackStyleCache[id] = nil
		}
	}

#else

	// MARK: - Marker content (watchOS)

	extension MapKitView {
		/// SwiftUI map content for the markers and tracks, used inside the
		/// watchOS `Map`.
		@MapContentBuilder
		var markerAndTrackContent: some MapContent {
			ForEach(config.tracks) { track in
				if track.coordinates.count >= 2 {
					MapPolyline(coordinates: track.coordinates.map(CLLocationCoordinate2D.init))
						.stroke(track.style.color, lineWidth: track.style.lineWidth)
				}
			}
			ForEach(config.markers) { marker in
				Annotation(marker.title ?? "", coordinate: CLLocationCoordinate2D(marker.coordinate)) {
					MarkerShape(style: marker.style, direction: marker.direction)
						.opacity(marker.opacity)
				}
			}
		}
	}

	/// SwiftUI rendering of a ``MapPositionStyle`` for watchOS.
	struct MarkerShape: View {
		let style: MapPositionStyle
		let direction: Double?

		var body: some View {
			switch style {
			case .dot(let color):
				dot(color)
			case .heading(let dotColor, let indicator):
				ZStack {
					if let direction {
						DirectionTriangle()
							.fill(indicator)
							.frame(width: 12, height: 10)
							.offset(y: -16)
							.rotationEffect(.degrees(direction))
					}
					dot(dotColor)
				}
			case .boatHull(let color):
				HullShape()
					.fill(color)
					.overlay(HullShape().stroke(.white, lineWidth: 2))
					.frame(width: 20, height: 30)
					.rotationEffect(.degrees(direction ?? 0))
			case .symbol(let systemName, let color):
				Image(systemName: systemName)
					.font(.system(size: 11, weight: .black))
					.foregroundStyle(.white)
					.padding(5)
					.background(Circle().fill(color))
					.overlay(Circle().stroke(.white, lineWidth: 2))
			case .image(let name, let tint):
				chartImage(name: name, tint: tint)
			case .shape(let shape, let color):
				markShape(shape, color)
			}
		}

		/// The plain mark shapes, with the same white outline as ``dot(_:)``.
		@ContentBuilder
		private func markShape(_ shape: MapMarkerShape, _ color: Color) -> some View {
			switch shape {
			case .circle:
				dot(color)
			case .square:
				RoundedRectangle(cornerRadius: 3.5)
					.fill(.white)
					.frame(width: 17, height: 17)
					.overlay(RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 13, height: 13))
			case .pin:
				Teardrop()
					.fill(.white)
					.frame(width: 17, height: 23)
					.overlay(Teardrop().fill(color).frame(width: 13, height: 17.5))
			}
		}

		/// The image-asset glyph, tinted when a colour is supplied (the shared buoy
		/// shapes), else drawn in its own colours; falls back to a dot when missing.
		@ContentBuilder
		private func chartImage(name: String, tint: Color?) -> some View {
			if let image = PlatformImage(named: name) {
				if let tint {
					Image(uiImage: image)
						.renderingMode(.template)
						.resizable().scaledToFit().frame(width: 28, height: 28)
						.foregroundStyle(tint)
				} else {
					Image(uiImage: image)
						.resizable().scaledToFit().frame(width: 28, height: 28)
				}
			} else {
				dot(tint ?? .gray)
			}
		}

		private func dot(_ color: Color) -> some View {
			Circle()
				.fill(color)
				.frame(width: 16, height: 16)
				.overlay(Circle().stroke(.white, lineWidth: 2))
		}
	}

	/// A map-pin teardrop: a round head over a triangle tapering to the tip —
	/// the union of a circle and a triangle, mirroring the bitmap renderer.
	private struct Teardrop: Shape {
		func path(in rect: CGRect) -> Path {
			var path = Path()
			let radius = rect.width / 2
			path.addEllipse(in: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.width))
			path.move(to: CGPoint(x: rect.midX - radius * 0.8, y: rect.minY + radius * 1.55))
			path.addLine(to: CGPoint(x: rect.midX + radius * 0.8, y: rect.minY + radius * 1.55))
			path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
			path.closeSubpath()
			return path
		}
	}

	private struct DirectionTriangle: Shape {
		func path(in rect: CGRect) -> Path {
			var path = Path()
			path.move(to: CGPoint(x: rect.midX, y: rect.minY))
			path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
			path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
			path.closeSubpath()
			return path
		}
	}

	/// A boat-hull silhouette: pointed bow at the top, flat transom at the
	/// bottom, widest amidships.
	private struct HullShape: Shape {
		func path(in r: CGRect) -> Path {
			var p = Path()
			p.move(to: CGPoint(x: r.midX, y: r.minY))
			p.addQuadCurve(
				to: CGPoint(x: r.minX + r.width * 0.28, y: r.maxY),
				control: CGPoint(x: r.minX, y: r.midY)
			)
			p.addLine(to: CGPoint(x: r.minX + r.width * 0.72, y: r.maxY))
			p.addQuadCurve(
				to: CGPoint(x: r.midX, y: r.minY),
				control: CGPoint(x: r.maxX, y: r.midY)
			)
			p.closeSubpath()
			return p
		}
	}

#endif

// MARK: - Previews

#if DEBUG
	@available(watchOS 12, *)
	#Preview("Marker — dot") {
		let v = MapKitView(
			cacheDirectory: "openseamapcache", urlTemplate: "https://tiles.openseamap.org/seamark/{z}/{x}/{y}.png")
		v.setRegion(
			MKCoordinateRegion(
				center: CLLocationCoordinate2D(latitude: 43.6956, longitude: 7.2906),
				span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)))
		return v.marking([
			MapMarker(coordinate: Coordinate(latitude: 43.6956, longitude: 7.2906), style: .dot(.blue))
		])
	}

	@available(watchOS 12, *)
	#Preview("Marker — heading + track") {
		let v = MapKitView(
			cacheDirectory: "openseamapcache", urlTemplate: "https://tiles.openseamap.org/seamark/{z}/{x}/{y}.png")
		v.setRegion(
			MKCoordinateRegion(
				center: CLLocationCoordinate2D(latitude: 43.6956, longitude: 7.2906),
				span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)))
		let track = (0..<12).map { i in
			Coordinate(latitude: 43.690 + Double(i) * 0.0009, longitude: 7.285 + Double(i) * 0.0007)
		}
		return
			v
			.tracking([MapTrack(coordinates: track, style: .default)])
			.marking([
				MapMarker(
					coordinate: track.last!,
					direction: 40,
					style: .heading(dot: .blue, indicator: .white)
				)
			])
			.centering(on: track.last!)
	}
#endif
