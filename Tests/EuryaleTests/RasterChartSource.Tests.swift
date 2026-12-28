#if !os(watchOS)
	import Foundation
	import MapKit
	import Stheno
	import Testing

	@testable import Euryale

	@Suite struct RasterChartSourceTests {

		private func source(_ identifier: String, tile: Data? = Data([1])) -> RasterChartSource {
			RasterChartSource(identifier: identifier, minimumZoom: 3, maximumZoom: 18) { index, scale in
				index == TileIndex(z: 10, x: 512, y: 340) && scale == 2 ? tile : nil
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
			state.applyRasterCharts([.aboveLabels: source("a")], on: state.map)
			let first = try #require(state.rasterChartOverlays[.aboveLabels])
			#expect(state.map.overlays(in: .aboveLabels).first === first)
			state.applyRasterCharts([.aboveLabels: source("a")], on: state.map)
			#expect(state.rasterChartOverlays[.aboveLabels] === first)
			state.applyRasterCharts([.aboveLabels: source("b")], on: state.map)
			#expect(state.rasterChartOverlays[.aboveLabels] !== first)
			#expect(state.map.overlays(in: .aboveLabels).first === state.rasterChartOverlays[.aboveLabels])
			#expect(state.map.overlays(in: .aboveLabels).last === track)
			state.applyRasterCharts([:], on: state.map)
			#expect(state.map.overlays(in: .aboveLabels).count == 1)
		}

		@MainActor
		@Test func `a chart under the labels stays over the other tiles`() throws {
			let state = MarkableMapState()
			state.addTileOverlaysIfNeeded(
				[(cacheDirectory: "test", urlTemplate: "https://example.com/{z}/{x}/{y}.png")], appGroup: nil,
				on: state.map)
			state.applyRasterCharts([.belowLabels: source("a")], on: state.map)
			let first = try #require(state.rasterChartOverlays[.belowLabels])
			state.applyRasterCharts([.belowLabels: source("a")], on: state.map)
			#expect(state.rasterChartOverlays[.belowLabels] === first)
			state.applyWMSUnderlay(
				WMSTileSource(cacheDirectory: "test", getMapBaseURL: "https://example.com/wms?"),
				appGroup: nil, on: state.map)
			#expect(state.map.overlays(in: .aboveRoads).last === first)
			#expect(state.map.overlays(in: .aboveRoads).count == 3)
			state.applyRasterCharts([.belowLabels: source("b"), .aboveLabels: source("c")], on: state.map)
			#expect(state.rasterChartOverlays[.belowLabels] !== first)
			#expect(state.map.overlays(in: .aboveRoads).last === state.rasterChartOverlays[.belowLabels])
			#expect(state.map.overlays(in: .aboveRoads).count == 3)
			#expect(state.map.overlays(in: .aboveLabels).count == 1)
			state.applyRasterCharts([.aboveLabels: source("c")], on: state.map)
			#expect(state.map.overlays(in: .aboveRoads).count == 2)
			#expect(state.map.overlays(in: .aboveLabels).count == 1)
		}

		@MainActor
		@Test func `the layers lie in the same order whichever comes first`() {
			let base = MapTileSource(cacheDirectory: "base", urlTemplate: "https://example.com/base/{z}/{x}/{y}.png")
			let underlay = WMSTileSource(cacheDirectory: "wms", getMapBaseURL: "https://example.com/wms?")
			for isBaseFirst in [true, false] {
				let state = MarkableMapState()
				state.addTileOverlaysIfNeeded(
					[(cacheDirectory: "test", urlTemplate: "https://example.com/{z}/{x}/{y}.png")], appGroup: nil,
					on: state.map)
				state.applyRasterCharts([.belowLabels: source("a")], on: state.map)
				if isBaseFirst { state.applyBaseTileSource(base, appGroup: nil, on: state.map) }
				state.applyWMSUnderlay(underlay, appGroup: nil, on: state.map)
				if !isBaseFirst { state.applyBaseTileSource(base, appGroup: nil, on: state.map) }
				let overlays = state.map.overlays(in: .aboveRoads)
				#expect(overlays.count == 4)
				#expect((overlays.first as? MKTileOverlay)?.canReplaceMapContent == true)
				#expect(overlays.dropFirst().first is WMSTileOverlay)
				#expect(overlays.last === state.rasterChartOverlays[.belowLabels])
				#expect(state.map.overlays(in: .aboveLabels).isEmpty)
			}
		}

		@MainActor
		@Test func `the modifier carries one chart for each level to the map`() {
			let view = MapKitView(cacheDirectory: "test", urlTemplate: "https://example.com/{z}/{x}/{y}.png")
				.rasterChart(source("a")).rasterChart(source("b"), level: .belowLabels)
			#expect(view.config.rasterCharts == [.aboveLabels: source("a"), .belowLabels: source("b")])
			#expect(view.rasterChart(nil).config.rasterCharts == [.belowLabels: source("b")])
		}
	}
#endif
