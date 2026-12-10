import Foundation
import MapKit
import Stheno
import SwiftUI
import Testing

@testable import Euryale

/// The arrow-field overlay: the identity that keeps a live chart from
/// rebuilding it on every frame, and the rectangle it claims to cover.
@Suite("Map vector field")
struct MapVectorFieldTests {

	/// A small field over the western Channel.
	private func field(
		_ arrows: [(Double, Double, Double, Double)], reference: Double = 3
	) -> MapVectorField {
		MapVectorField(
			arrows: arrows.map {
				MapVectorArrow(
					coordinate: Coordinate(latitude: $0.0, longitude: $0.1),
					direction: $0.2, magnitude: $0.3)
			},
			style: MapVectorFieldStyle(color: .teal, reference: reference))
	}

	@Test func `two fields built the same way are equal`() {
		// The chart redraws many times a second from live data; the coordinator
		// only replaces the overlay when the field actually differs, so this
		// equality is what keeps a tidal overlay from thrashing the map.
		let one = field([(48.5, -5.0, 90, 1.2), (48.6, -5.0, 95, 1.4)])
		let same = field([(48.5, -5.0, 90, 1.2), (48.6, -5.0, 95, 1.4)])
		#expect(one == same)

		#expect(one != field([(48.5, -5.0, 91, 1.2), (48.6, -5.0, 95, 1.4)]), "a turned arrow")
		#expect(one != field([(48.5, -5.0, 90, 1.3), (48.6, -5.0, 95, 1.4)]), "a stronger arrow")
		#expect(one != field([(48.5, -5.0, 90, 1.2)]), "one arrow fewer")
		#expect(
			one != field([(48.5, -5.0, 90, 1.2), (48.6, -5.0, 95, 1.4)], reference: 4),
			"the same arrows drawn to a different scale are a different picture")
	}

	#if !os(watchOS)

		@Test func `the overlay covers every arrow it carries`() {
			let built = field([
				(48.0, -6.0, 0, 1), (50.0, -2.0, 180, 2), (49.0, -4.0, 90, 1.5),
			])
			let overlay = VectorFieldOverlay(field: built)
			for arrow in built.arrows {
				let point = MKMapPoint(
					CLLocationCoordinate2D(
						latitude: arrow.coordinate.latitude, longitude: arrow.coordinate.longitude))
				#expect(
					overlay.boundingMapRect.contains(point),
					"\(arrow.coordinate.latitude), \(arrow.coordinate.longitude) fell outside")
			}
			// Padded beyond the bare hull, so a shaft drawn from the outermost
			// node is not clipped at the edge of the field.
			let hull = MKMapRect(
				origin: MKMapPoint(CLLocationCoordinate2D(latitude: 50, longitude: -6)),
				size: MKMapSize(width: 0, height: 0))
			#expect(overlay.boundingMapRect.width > hull.width)
		}

		@Test func `an empty field still yields a usable overlay`() {
			// Never drawn — the coordinator drops an empty field — but it must
			// not produce a null rectangle that MapKit would choke on.
			let overlay = VectorFieldOverlay(
				field: MapVectorField(
					arrows: [], style: MapVectorFieldStyle(color: .teal, reference: 3)))
			#expect(!overlay.boundingMapRect.isNull)
			#expect(overlay.arrows.isEmpty)
		}

		/// Renders one arrow into a bitmap and returns where the ink landed,
		/// relative to the anchor, in screen terms (positive `up` is up).
		private func ink(direction: Double) throws -> (up: Double, right: Double) {
			let side = 200
			let anchor = Coordinate(latitude: 49, longitude: -4)
			let overlay = VectorFieldOverlay(
				field: field([(anchor.latitude, anchor.longitude, direction, 3)]))
			let renderer = VectorFieldRenderer(field: overlay)
			let context = try #require(
				CGContext(
					data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
					space: CGColorSpaceCreateDeviceRGB(),
					bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))

			// Put the anchor at the centre of the bitmap, then draw.
			let point = renderer.point(
				for: MKMapPoint(
					CLLocationCoordinate2D(latitude: anchor.latitude, longitude: anchor.longitude)))
			context.translateBy(x: Double(side / 2) - point.x, y: Double(side / 2) - point.y)
			renderer.draw(overlay.boundingMapRect, zoomScale: 1, in: context)

			// The centroid of every inked pixel, in bitmap coordinates (which
			// run y upwards, unlike the map's).
			let data = try #require(context.data)
			let pixels = data.bindMemory(to: UInt8.self, capacity: side * side * 4)
			var weight = 0.0
			var sumX = 0.0
			var sumY = 0.0
			for y in 0..<side {
				for x in 0..<side {
					let alpha = Double(pixels[(y * side + x) * 4 + 3])
					guard alpha > 0 else { continue }
					weight += alpha
					sumX += Double(x) * alpha
					sumY += Double(y) * alpha
				}
			}
			try #require(weight > 0, "nothing was drawn")
			let centre = Double(side / 2)
			return (up: sumY / weight - centre, right: sumX / weight - centre)
		}

		@Test func `an arrow points the way its direction says`() throws {
			// Map points run y *southwards*, so a north-setting arrow has to be
			// drawn with a negative dy. Getting that backwards would reverse
			// every stream on the chart while looking perfectly plausible.
			//
			// The ink is weighted towards the head, because the two barbs are
			// there: that is what tells north from south at all.
			let north = try ink(direction: 0)
			#expect(north.up > 2, "a northward arrow must weigh towards the top")
			#expect(abs(north.right) < 1)

			let south = try ink(direction: 180)
			#expect(south.up < -2, "a southward arrow must weigh towards the bottom")

			let east = try ink(direction: 90)
			#expect(east.right > 2, "an eastward arrow must weigh to the right")
			#expect(abs(east.up) < 1)

			let west = try ink(direction: 270)
			#expect(west.right < -2, "a westward arrow must weigh to the left")
		}

		@Test func `the overlay centres on the arrows it was given`() {
			let overlay = VectorFieldOverlay(
				field: field([(48.0, -6.0, 0, 1), (50.0, -2.0, 180, 2)]))
			// Between the two corners, give or take the Mercator stretch.
			#expect(abs(overlay.coordinate.latitude - 49.0) < 0.1)
			#expect(abs(overlay.coordinate.longitude - (-4.0)) < 0.1)
		}

	#endif
}
