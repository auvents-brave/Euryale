#if !os(watchOS)
	import Foundation
	import ImageIO
	import MapKit
	import Stheno
	import Testing
	import os

	@testable import Euryale

	@Suite struct RasterChartSourceTests {

		private func source(_ identifier: String) -> RasterChartSource {
			RasterChartSource(identifier: identifier, minimumZoom: 3, maximumZoom: 18) { _, _ in nil }
		}

		/// A picture painted over some of its width.
		private static func picture(filled: Double = 1) -> CGImage? {
			let context = CGContext(
				data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 0,
				space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
			context?.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
			context?.fill(CGRect(x: 0, y: 0, width: 32 * filled, height: 32))
			return context?.makeImage()
		}

		/// A chart that ends within the tile of column 5 at zoom level 4, and has
		/// nothing east of it.
		private static let chart = RasterChartSource.drawn(
			identifier: "chart", minimumZoom: 3, maximumZoom: 6
		) { tile, _ in
			let column = tile.ancestor(at: 4).x
			return tile.z < 4 || column > 5 ? nil : picture(filled: column == 5 ? 0.5 : 1)
		}

		private func tile(_ z: Int, _ x: Int, _ y: Int) -> TileIndex { TileIndex(z: z, x: x, y: y) }

		@Test func `a source reads the image files it is given`() async throws {
			let file = NSMutableData()
			let writer = try #require(CGImageDestinationCreateWithData(file, "public.png" as CFString, 1, nil))
			CGImageDestinationAddImage(writer, try #require(Self.picture()), nil)
			#expect(CGImageDestinationFinalize(writer))
			let data = file as Data
			let source = RasterChartSource(identifier: "a") { tile, scale in
				tile.x == 1 && scale == 2 ? data : Data([1])
			}
			#expect(await source.image(tile(3, 1, 1), 2)?.width == 32)
			#expect(await source.image(tile(3, 2, 1), 2) == nil)
		}

		@Test func `what a chart covers is told from its tiles`() async throws {
			#expect(try #require(Self.picture()).isOpaque)
			#expect(try !#require(Self.picture(filled: 0.9)).isOpaque)
			let tiles = RasterChartTiles(source: Self.chart) { _ in }
			#expect(tiles.knownExtent(of: tile(4, 4, 2)) == nil)
			#expect(tiles.knownExtent(of: tile(2, 1, 1)) == .nothing)
			#expect(await tiles.covers(tile(4, 4, 2), scale: 2))
			#expect(await !tiles.covers(tile(4, 5, 2), scale: 2))
			#expect(await !tiles.covers(tile(4, 6, 2), scale: 2))
			#expect(tiles.knownExtent(of: tile(4, 5, 2)) == .part)
			// A closer tile is taken to be covered with the wider one, not to be bare with it.
			#expect(tiles.knownExtent(of: tile(5, 8, 4)) == .whole)
			#expect(tiles.knownExtent(of: tile(5, 11, 4)) == nil)
			// Beyond the closest level, the last one is enlarged.
			#expect(await !tiles.covers(tile(9, 11 * 16, 64), scale: 2))
			#expect(tiles.knownExtent(of: tile(6, 22, 8)) == .part)
		}

		@Test func `a tile that takes too long is not waited for`() async {
			let slow = RasterChartSource.drawn(identifier: "slow") { _, _ in
				try? await Task.sleep(for: .seconds(20))
				return nil
			}
			let tiles = RasterChartTiles(source: slow) { _ in }
			#expect(await !tiles.covers(tile(4, 4, 2), scale: 2, patience: .milliseconds(20)))
		}

		@Test func `tiles of other zoom levels stand in for one on its way`() async {
			let tiles = RasterChartTiles(source: Self.chart) { _ in }
			_ = await tiles.covers(tile(4, 4, 2), scale: 2)
			#expect(tiles.pictures(for: tile(5, 8, 4), scale: 2).map(\.tile) == [tile(4, 4, 2)])
			let closer = RasterChartTiles(source: Self.chart) { _ in }
			_ = await closer.covers(tile(5, 8, 4), scale: 2)
			#expect(closer.pictures(for: tile(4, 4, 2), scale: 2).map(\.tile) == [tile(5, 8, 4)])
			#expect(await closer.covers(tile(4, 4, 2), scale: 2))
			// Nothing stands in for a tile that is there, or that is known to be missing.
			_ = await closer.covers(tile(4, 6, 2), scale: 2)
			#expect(closer.pictures(for: tile(4, 6, 2), scale: 2).isEmpty)
			let closest = RasterChartTiles(source: Self.chart) { _ in }
			_ = await closest.covers(tile(6, 16, 8), scale: 2)
			#expect(closest.pictures(for: tile(8, 64, 32), scale: 2).map(\.tile) == [tile(6, 16, 8)])
		}

		@Test func `only what will be seen stands in for a tile`() async {
			let tiles = RasterChartTiles(source: Self.chart) { _ in }
			_ = await tiles.covers(tile(4, 4, 2), scale: 2)
			await fetch(tile(5, 8, 4).children.dropLast(), of: tiles)
			#expect(
				tiles.pictures(for: tile(5, 8, 4), scale: 2).map(\.tile)
					== [tile(4, 4, 2)] + tile(5, 8, 4).children.dropLast())
			let closer = RasterChartTiles(source: Self.chart) { _ in }
			await fetch([tile(4, 4, 2)] + tile(5, 8, 4).children, of: closer)
			#expect(closer.pictures(for: tile(5, 8, 4), scale: 2).map(\.tile) == tile(5, 8, 4).children)
		}

		/// Has some tiles fetched, and waits until they are there.
		private func fetch(_ wanted: [TileIndex], of tiles: RasterChartTiles) async {
			for tile in wanted { tiles.request(tile, scale: 2) }
			for tile in wanted {
				while tiles.pictures(for: tile, scale: 2).first?.tile != tile {
					try? await Task.sleep(for: .milliseconds(5))
				}
			}
		}

		@Test func `the wider tiles around the view are fetched first`() async {
			let order = OSAllocatedUnfairLock(initialState: [TileIndex]())
			let source = RasterChartSource.drawn(identifier: "order", minimumZoom: 3) { tile, _ in
				order.withLock { $0.append(tile) }
				try? await Task.sleep(for: .milliseconds(200))
				return nil
			}
			let tiles = RasterChartTiles(source: source) { _ in }
			let view = RasterChartTiles.Area(zoom: 10, columns: 100...103, rows: 200...203)
			#expect(view.overview(at: 8) == RasterChartTiles.Area(zoom: 8, columns: 24...26, rows: 49...51))
			#expect(
				RasterChartTiles.Area(zoom: 4, columns: 0...1, rows: 15...15).overview(at: 2)
					== RasterChartTiles.Area(zoom: 2, columns: 0...0, rows: 3...3))
			tiles.look(at: view, scale: 2)
			try? await Task.sleep(for: .milliseconds(500))
			let fetched = order.withLock { $0 }
			// The first are under way before the wider ones are asked for.
			#expect(fetched.dropFirst(6).prefix(6).allSatisfy { $0.z == 8 })
		}

		@Test func `the tiles in a part of the map are found at the level it draws at`() {
			let one = tile(10, 512, 340)
			let area = RasterChartTiles.Area(one.mapRect, zoomScale: MKZoomScale(exp2(-10.0)))
			#expect(area.tiles == [one])
			let wider = RasterChartTiles.Area(one.mapRect.insetBy(dx: -1, dy: -1), zoom: 10)
			#expect(wider.columns == 511...513 && wider.rows == 339...341)
			#expect(RasterChartTiles.Area(.world, zoom: 1).tiles.count == 4)
		}

		@Test func `the detail over a chart is its tiles as they are`() async {
			let detail = RasterChartDetail(RasterChartTiles(source: Self.chart) { _ in })
			#expect(detail.minimumZ == 3 && detail.maximumZ == 6)
			func load(x: Int) async -> CGImage? {
				let data = await withCheckedContinuation { continuation in
					detail.loadTile(at: MKTileOverlayPath(x: x, y: 2, z: 4, contentScaleFactor: 3)) { data, _ in
						continuation.resume(returning: data)
					}
				}
				return data.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }
					.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
			}
			#expect(await load(x: 4)?.width == 32)
			// Nothing there: a clear picture, as MapKit would ask again for a missing one.
			#expect(await load(x: 6)?.width == 1)
		}

		@Test func `the tiles under a chart are not fetched`() async {
			let cover = RasterChartCover()
			let overlay = CachedTileOverlay(
				directory: "test-\(UUID())", urlTemplate: "file:///nowhere/{z}/{x}/{y}.png", cover: cover)
			func load(x: Int) async -> Data? {
				await withCheckedContinuation { continuation in
					overlay.loadTile(at: MKTileOverlayPath(x: x, y: 2, z: 4, contentScaleFactor: 2)) { data, _ in
						continuation.resume(returning: data)
					}
				}
			}
			#expect(await load(x: 4) == nil)
			cover.charts = [RasterChartTiles(source: Self.chart) { _ in }]
			#expect(await load(x: 4).map(CachedTileOverlay.looksLikeImage) == true)
			#expect(await load(x: 5) == nil)
			#expect(cover.hides(RasterChartTiles.Area(zoom: 4, columns: 4...4, rows: 2...2)) == true)
			#expect(cover.hides(RasterChartTiles.Area(zoom: 4, columns: 4...5, rows: 2...2)) == false)
			#expect(cover.hides(RasterChartTiles.Area(zoom: 4, columns: 3...4, rows: 2...2)) == nil)
			#expect(!cover.hasWronglyHidden(tile(4, 4, 2)))
			#expect(cover.forgetHidden() && !cover.forgetHidden())
		}

		@MainActor
		@Test func `Apple's map is hidden only under a chart, and only if it is the base map`() {
			let state = MarkableMapState()
			state.applyRasterCharts([.belowLabels: source("a")], on: state.map)
			#expect(state.curtain != nil)
			#expect(state.map.overlays(in: .aboveRoads).first === state.curtain)
			let base = MapTileSource(cacheDirectory: "base", urlTemplate: "https://example.com/{z}/{x}/{y}.png")
			state.applyBaseTileSource(base, appGroup: nil, on: state.map)
			#expect(state.curtain == nil)
			state.applyBaseTileSource(nil, appGroup: nil, on: state.map)
			state.applyRasterCharts([:], on: state.map)
			#expect(state.curtain == nil && state.map.overlays.isEmpty)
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
			// One of them is the curtain over Apple's map.
			#expect(state.map.overlays(in: .aboveRoads).last === first.detail)
			#expect(state.map.overlays(in: .aboveRoads).dropLast().last === first)
			#expect(state.map.overlays(in: .aboveRoads).count == 5)
			state.applyRasterCharts([.belowLabels: source("b"), .aboveLabels: source("c")], on: state.map)
			#expect(state.rasterChartOverlays[.belowLabels] !== first)
			#expect(state.map.overlays(in: .aboveRoads).last === state.rasterChartOverlays[.belowLabels]?.detail)
			#expect(state.map.overlays(in: .aboveRoads).count == 5)
			#expect(state.map.overlays(in: .aboveLabels).count == 2)
			state.applyRasterCharts([.aboveLabels: source("c")], on: state.map)
			#expect(state.map.overlays(in: .aboveRoads).count == 3)
			#expect(state.map.overlays(in: .aboveLabels).count == 2)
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
				#expect(overlays.count == 5)
				#expect((overlays.first as? MKTileOverlay)?.canReplaceMapContent == true)
				#expect(overlays.dropFirst().first is WMSTileOverlay)
				#expect(overlays.last === state.rasterChartOverlays[.belowLabels]?.detail)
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
