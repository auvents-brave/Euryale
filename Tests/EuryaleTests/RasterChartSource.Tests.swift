#if !os(watchOS)
	import Foundation
	import MapKit
	import Stheno
	import Testing

	@testable import Euryale

	@Suite struct RasterChartSourceTests {

		private func source(_ identifier: String, tile: Data? = Data([1])) -> RasterChartSource {
			RasterChartSource(identifier: identifier, minimumZoom: 3, maximumZoom: 18) { index in
				index == TileIndex(z: 10, x: 512, y: 340) ? tile : nil
			}
		}

		@MainActor
		private func load(_ overlay: RasterChartOverlay, x: Int) async -> (data: Data?, failed: Bool) {
			await withCheckedContinuation { continuation in
				overlay.loadTile(at: MKTileOverlayPath(x: x, y: 340, z: 10, contentScaleFactor: 2)) {
					continuation.resume(returning: ($0, $1 != nil))
				}
			}
		}

		@MainActor
		@Test func `the map is handed the tile the app supplies`() async {
			let overlay = RasterChartOverlay(source: source("a"))
			#expect((overlay.minimumZ, overlay.maximumZ) == (3, 18))
			#expect(!overlay.canReplaceMapContent)
			let held = await load(overlay, x: 512)
			#expect(held.data == Data([1]) && !held.failed)
			let missing = await load(overlay, x: 513)
			#expect(missing.data == nil && missing.failed)
		}

		@MainActor
		@Test func `the chart is replaced only when it changes, and lies under the tracks`() throws {
			let state = MarkableMapState()
			let track = MKPolyline(coordinates: [CLLocationCoordinate2D(latitude: 1, longitude: 1)], count: 1)
			state.map.addOverlay(track, level: .aboveLabels)
			state.applyRasterChart(source("a"), on: state.map)
			let first = try #require(state.rasterChartOverlay)
			#expect(state.map.overlays(in: .aboveLabels).first === first)
			state.applyRasterChart(source("a"), on: state.map)
			#expect(state.rasterChartOverlay === first)
			state.applyRasterChart(source("b"), on: state.map)
			#expect(state.rasterChartOverlay !== first)
			#expect(state.map.overlays(in: .aboveLabels).first === state.rasterChartOverlay)
			#expect(state.map.overlays(in: .aboveLabels).last === track)
			state.applyRasterChart(nil, on: state.map)
			#expect(state.map.overlays(in: .aboveLabels).count == 1)
		}

		@MainActor
		@Test func `the modifier carries the chart to the map`() {
			let view = MapKitView(cacheDirectory: "test", urlTemplate: "https://example.com/{z}/{x}/{y}.png")
			#expect(view.rasterChart(source("a")).config.rasterChart == source("a"))
			#expect(view.rasterChart(source("a")).rasterChart(nil).config.rasterChart == nil)
		}
	}
#endif
