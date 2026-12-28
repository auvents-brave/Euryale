#if !os(watchOS)
	import CoreGraphics
	import Foundation
	import MapKit
	import Stheno
	import Testing

	@testable import Euryale

	@Suite("Nautical chart")
	struct NauticalChartTests {

		private typealias Components = NauticalChart.Scheme.Components

		/// A tile at the equator, just east of Greenwich, about 0.35° across.
		private let tile = TileIndex(z: 10, x: 512, y: 512)

		/// The position a fraction of the way across and down the tile.
		private func position(_ x: Double, _ y: Double, in tile: TileIndex? = nil) -> Coordinate {
			let tile = tile ?? self.tile
			let count = exp2(Double(tile.z))
			let latitude = atan(sinh(.pi * (1 - 2 * (Double(tile.y) + y) / count))) * 180 / .pi
			return Coordinate(
				latitude: latitude, longitude: (Double(tile.x) + x) / count * 360 - 180)
		}

		private func ring(_ west: Double, _ north: Double, _ east: Double, _ south: Double) -> [Coordinate] {
			[
				position(west, north), position(east, north), position(east, south), position(west, south),
				position(west, north),
			]
		}

		/// The pixels of a tile at one pixel to a point, from the top left.
		private struct Pixels: Equatable {
			let bytes: [UInt8]

			init(_ image: CGImage) throws {
				let side = image.width
				var bytes = [UInt8](repeating: 0, count: side * side * 4)
				let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
				try bytes.withUnsafeMutableBytes { buffer in
					let context = try #require(
						CGContext(
							data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
							bytesPerRow: side * 4, space: space,
							bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
					context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
				}
				self.bytes = bytes
			}

			subscript(x: Int, y: Int) -> [UInt8] { Array(bytes[(y * 256 + x) * 4..<(y * 256 + x) * 4 + 4]) }

			/// The points that anything was drawn on.
			var drawn: [(x: Int, y: Int)] {
				(0..<256 * 256).filter { bytes[$0 * 4 + 3] > 0 }.map { ($0 % 256, $0 / 256) }
			}
		}

		private func draw(
			_ elements: [NauticalChart.Element], on tile: TileIndex? = nil,
			scheme: NauticalChart.Scheme = .day
		) throws -> Pixels {
			try Pixels(
				#require(
					NauticalChart.image(of: tile ?? self.tile, elements: elements, scheme: scheme, scale: 1)))
		}

		private func isClose(_ pixel: [UInt8], _ color: Components) -> Bool {
			pixel[3] == 255
				&& zip(pixel, [color.red, color.green, color.blue]).allSatisfy {
					abs(Double($0) - $1 * 255) <= 2
				}
		}

		// MARK: - Areas and lines

		@Test func `an area is filled, and its holes and surroundings left clear`() throws {
			let area = [ring(0.25, 0.25, 0.75, 0.75), ring(0.4, 0.4, 0.6, 0.6)]
			let pixels = try draw([.fill(area, .land)])
			let land = NauticalChart.Scheme.day.components(.land)
			#expect(isClose(pixels[80, 80], land))
			#expect(pixels[128, 128] == [0, 0, 0, 0])
			#expect(pixels[20, 128] == [0, 0, 0, 0])
			// North is up.
			let north = try draw([.fill([ring(0, 0, 1, 0.5)], .land)])
			#expect(isClose(north[128, 40], land))
			#expect(north[128, 200] == [0, 0, 0, 0])
		}

		@Test func `areas that share an edge show no seam`() throws {
			// A slanted edge, which falls between pixels all along.
			let (top, bottom) = (position(0.41, -0.1), position(0.63, 1.1))
			let west = [position(-0.1, -0.1), top, bottom, position(-0.1, 1.1), position(-0.1, -0.1)]
			let east = [top, position(1.1, -0.1), position(1.1, 1.1), bottom, top]
			let pixels = try draw([.fill([west], .deepWater), .fill([east], .deepWater)])
			// Within what the eye can tell: smoothing alone would leave 191.
			let opacities = (0..<256 * 256).map { pixels.bytes[$0 * 4 + 3] }
			#expect(try #require(opacities.min()) >= 248)
		}

		@Test func `a line carries on into the next tile`() throws {
			let line = NauticalChart.Element.line(
				[position(-0.5, 0.2), position(2.5, 0.8)], .init(ink: .safetyContour, width: 0.64))
			let first = try draw([line])
			let second = try draw([line], on: TileIndex(z: 10, x: 513, y: 512))
			func middle(_ pixels: Pixels, _ column: Int) -> Double {
				let rows = pixels.drawn.filter { $0.x == column }.map { Double($0.y) }
				return rows.reduce(0, +) / Double(max(rows.count, 1))
			}
			#expect(abs(middle(first, 255) - middle(second, 0)) <= 1)
			#expect(middle(first, 255) > 100)
		}

		@Test func `an area across the antimeridian is drawn on both sides`() throws {
			// Given past 180°, as a chart that crosses it may be.
			let area = [
				[(1.0, 179.0), (1, 181), (-1, 181), (-1, 179), (1, 179)].map {
					Coordinate(latitude: $0.0, longitude: $0.1)
				}
			]
			for x in [0, 1023] {
				let pixels = try draw([.fill(area, .land)], on: TileIndex(z: 10, x: x, y: 512))
				#expect(pixels.drawn.count == 256 * 256)
			}
			#expect(try draw([.fill(area, .land)]).drawn.isEmpty)
		}

		@Test func `every pattern stays in its area and carries on across tiles`() throws {
			for pattern in NauticalChart.Pattern.allCases {
				let pixels = try draw([.pattern([ring(0.25, 0.25, 0.75, 0.75)], pattern)])
				#expect(!pixels.drawn.isEmpty)
				#expect(pixels.drawn.allSatisfy { (63...192).contains($0.x) && (63...192).contains($0.y) })
				let everywhere = [NauticalChart.Element.pattern([ring(-3, -3, 4, 4)], pattern)]
				#expect(try draw(everywhere) == draw(everywhere, on: TileIndex(z: 10, x: 513, y: 511)))
			}
		}

		// MARK: - Symbols

		private static let symbols: [NauticalChart.Symbol] = {
			let paint = NauticalChart.Paint([.red, .white])
			var symbols: [NauticalChart.Symbol] = [
				.islet, .isolatedDanger, .dangerRing(isDangerous: true), .dangerRing(isDangerous: false),
				.rock(isAlwaysSubmerged: true), .rock(isAlwaysSubmerged: false), .nonDangerousWreck,
				.dangerousWreck, .visibleWreck, .submergedObstruction, .uncoveringObstruction,
				.visibleObstruction, .foulGround, .floatingHazard, .groundTackle, .uncertainPosition,
				.light(.lightRed, isRaised: false), .light(.lightRed, isRaised: true),
				.light(.lightGreen, isRaised: false), .floodlight, .stripLight, .fogSignal, .radarBeacon,
				.platform, .pile, .dolphin, .bollard,
			]
			symbols += NauticalChart.BuoyShape.allCases.map { .buoy($0, paint) }
			symbols += NauticalChart.BeaconShape.allCases.map { .beacon($0, paint) }
			symbols += NauticalChart.TopmarkShape.allCases.map { .topmark($0, paint, isAfloat: false) }
			symbols += NauticalChart.MarkPattern.allCases.map {
				.daymark(.square, NauticalChart.Paint([.red, .white], pattern: $0))
			}
			return symbols
		}()

		@Test(arguments: NauticalChart.Scheme.allCases)
		func `every symbol shows, close to its position`(scheme: NauticalChart.Scheme) throws {
			for symbol in Self.symbols {
				let drawn = try draw([.symbol(position(0.5, 0.5), symbol)], scheme: scheme).drawn
				#expect(drawn.count > 10, "\(symbol)")
				#expect(drawn.allSatisfy { hypot(Double($0.x) - 128, Double($0.y) - 128) < 48 }, "\(symbol)")
			}
		}

		@Test func `no two dangers look alike`() throws {
			let dangers = Self.symbols.prefix(15)
			let pictures = try dangers.map { try draw([.symbol(position(0.5, 0.5), $0)]) }
			for (index, picture) in pictures.enumerated() {
				#expect(pictures.firstIndex(of: picture) == index, "\(dangers[index])")
			}
		}

		@Test func `a mark is painted from the top down`() throws {
			let north = try draw([.symbol(position(0.5, 0.5), .beacon(.tower, .init([.black, .yellow])))])
			let scheme = NauticalChart.Scheme.day
			#expect(isClose(north[128, 116], scheme.components(ofMark: .black)))
			#expect(isClose(north[128, 123], scheme.components(ofMark: .yellow)))
		}

		@Test func `a light's sector is drawn to its true bearing`() throws {
			// From east to south, so to the lower right.
			let sector = NauticalChart.LightSector(start: 90, end: 180, ink: .lightRed, radius: 20)
			let drawn = try draw([.lightSector(position(0.5, 0.5), sector)]).drawn
			#expect(!drawn.isEmpty)
			#expect(drawn.allSatisfy { $0.x >= 126 && $0.y >= 126 })
			#expect(drawn.allSatisfy { abs(hypot(Double($0.x) - 127.5, Double($0.y) - 127.5) - 80) < 4 })
		}

		// MARK: - Writing

		@Test func `depths and names are written, and the right way up`() throws {
			// A seven is wide at the top and narrow at the foot.
			let seven = try draw([.sounding(position(0.5, 0.5), .init(metres: 7))]).drawn
			let top = try #require(seven.map(\.y).min())
			let foot = try #require(seven.map(\.y).max())
			func width(_ row: Int) -> Int {
				let columns = seven.filter { $0.y == row }.map(\.x)
				return (columns.max() ?? 0) - (columns.min() ?? 0)
			}
			#expect(width(top + 1) > width(foot - 1))
			func count(_ sounding: NauticalChart.Sounding) throws -> Int {
				try draw([.sounding(position(0.5, 0.5), sounding)]).drawn.count
			}
			let plain = try count(.init(metres: 7))
			#expect(try count(.init(metres: 7, tenths: 3)) > plain)
			#expect(try count(.init(metres: 7, isDrying: true)) > plain)
			#expect(try count(.init(metres: 7, isDangerous: true)) > plain)
			#expect(try count(.init(metres: 7, isDoubtful: true)) > plain)
			let name = try draw([.text(position(0.5, 0.5), "By 26", .name)]).drawn
			#expect(name.allSatisfy { $0.x < 128 } && !name.isEmpty)
			let second = try draw([.text(position(0.5, 0.5), "Fl R 4s", .light(line: 1))]).drawn
			#expect(second.allSatisfy { $0.x > 128 && $0.y > 128 } && !second.isEmpty)
		}

		// MARK: - The palette

		private func luminance(_ color: Components) -> Double {
			func linear(_ value: Double) -> Double {
				value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
			}
			return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
		}

		private func contrast(_ first: Components, _ second: Components) -> Double {
			let (one, two) = (luminance(first), luminance(second))
			return (max(one, two) + 0.05) / (min(one, two) + 0.05)
		}

		private let grounds: [NauticalChart.Ink] = [
			.intertidal, .veryShallowWater, .mediumShallowWater, .mediumDeepWater, .deepWater,
		]

		@Test(arguments: NauticalChart.Scheme.allCases)
		func `what matters stands out from any water`(scheme: NauticalChart.Scheme) {
			for ground in grounds {
				for ink in [NauticalChart.Ink.dangerousSounding, .safetyContour, .black] {
					#expect(
						contrast(scheme.components(ink), scheme.components(ground)) >= 3,
						"\(ink) on \(ground)")
				}
			}
			// The safety contour parts these two.
			let (shallow, deep) = (
				scheme.components(.mediumShallowWater), scheme.components(.mediumDeepWater)
			)
			#expect(contrast(shallow, deep) > 1.05)
		}

		@Test func `the night chart is dark`() {
			for ink in grounds + [.land, .noData, .builtUp] {
				#expect(luminance(NauticalChart.Scheme.night.components(ink)) < 0.03, "\(ink)")
			}
			for ink in NauticalChart.Ink.allCases {
				#expect(luminance(NauticalChart.Scheme.night.components(ink)) < 0.4, "\(ink)")
			}
		}

		// MARK: - Tiles

		@Test func `the window reaches a tile further on every side`() {
			let window = NauticalChart.Window(around: tile)
			let step = 360.0 / 1024
			#expect(abs(window.west + step) < 1e-9 && abs(window.east - 2 * step) < 1e-9)
			#expect(abs(window.north - step) < 1e-4 && abs(window.south + 2 * step) < 1e-4)
			// 152.9 m to a point there, and 0.25 mm to a point on the display.
			#expect(abs(window.scale - 611_496) < 5)
			// Half as much at 60° north.
			let north = NauticalChart.Window(around: TileIndex(z: 10, x: 512, y: 297))
			#expect(abs(Double(north.scale) / 611_496 - 0.5) < 0.01)
			let world = NauticalChart.Window(around: TileIndex(z: 0, x: 0, y: 0))
			#expect((world.west, world.east) == (-180, 180))
			let edge = NauticalChart.Window(around: TileIndex(z: 10, x: 0, y: 512))
			#expect(edge.west > edge.east)
		}

		private func source(_ identifier: String, scheme: NauticalChart.Scheme = .day) -> NauticalChart.Source {
			NauticalChart.Source(identifier: identifier, scheme: scheme, minimumZoom: 8, maximumZoom: 17) {
				[
					.fill(
						[
							[($0.north, $0.west), ($0.north, $0.east), ($0.south, $0.east), ($0.south, $0.west)].map {
								Coordinate(latitude: $0.0, longitude: $0.1)
							}
						], .land)
				]
			}
		}

		@Test func `a source is known by its identifier and its looks`() {
			#expect(source("a") == source("a"))
			#expect(source("a") != source("b"))
			#expect(source("a") != source("a", scheme: .night))
		}

		@Test func `the map is given a picture of the size it asks for`() async throws {
			let overlay = NauticalChartOverlay(source: source("a"))
			#expect((overlay.minimumZ, overlay.maximumZ) == (8, 17))
			let path = MKTileOverlayPath(x: 512, y: 512, z: 10, contentScaleFactor: 2)
			let data = try await withCheckedThrowingContinuation {
				(continuation: CheckedContinuation<Data?, any Error>) in
				overlay.loadTile(at: path) { data, error in
					if let error { continuation.resume(throwing: error) } else { continuation.resume(returning: data) }
				}
			}
			let bytes = try #require(data)
			#expect(CachedTileOverlay.looksLikeImage(bytes))
			let provider = try #require(CGDataProvider(data: bytes as CFData))
			let image = try #require(
				CGImage(
					pngDataProviderSource: provider, decode: nil, shouldInterpolate: false,
					intent: .defaultIntent))
			#expect((image.width, image.height) == (512, 512))
		}

		@MainActor
		@Test func `the chart is replaced only when it changes, and stays over the other tiles`() throws {
			let state = MarkableMapState()
			state.addTileOverlaysIfNeeded(
				[(cacheDirectory: "test", urlTemplate: "https://example.com/{z}/{x}/{y}.png")], appGroup: nil,
				on: state.map)
			state.applyNauticalChart(source("a"), on: state.map)
			let first = try #require(state.nauticalChartOverlay)
			state.applyNauticalChart(source("a"), on: state.map)
			#expect(state.nauticalChartOverlay === first)
			state.applyWMSUnderlay(
				WMSTileSource(cacheDirectory: "test", getMapBaseURL: "https://example.com/wms?"),
				appGroup: nil, on: state.map)
			#expect(state.map.overlays(in: .aboveRoads).last === first)
			#expect(state.map.overlays(in: .aboveRoads).count == 3)
			state.applyNauticalChart(source("b"), on: state.map)
			#expect(state.nauticalChartOverlay !== first)
			#expect(state.map.overlays(in: .aboveRoads).last === state.nauticalChartOverlay)
			#expect(state.map.overlays(in: .aboveRoads).count == 3)
			state.applyNauticalChart(nil, on: state.map)
			#expect(state.map.overlays(in: .aboveRoads).count == 2)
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
				state.applyNauticalChart(source("a"), on: state.map)
				if isBaseFirst { state.applyBaseTileSource(base, appGroup: nil, on: state.map) }
				state.applyWMSUnderlay(underlay, appGroup: nil, on: state.map)
				if !isBaseFirst { state.applyBaseTileSource(base, appGroup: nil, on: state.map) }
				let overlays = state.map.overlays(in: .aboveRoads)
				#expect(overlays.count == 4)
				#expect((overlays.first as? MKTileOverlay)?.canReplaceMapContent == true)
				#expect(overlays.dropFirst().first is WMSTileOverlay)
				#expect(overlays.last === state.nauticalChartOverlay)
				#expect(state.map.overlays(in: .aboveLabels).isEmpty)
			}
		}
	}
#endif
