#if !os(watchOS)
	import CoreGraphics
	import Foundation
	import Stheno
	import os

	/// Fetches a chart's tiles as the map comes to need them, and keeps the last
	/// ones in memory.
	final class RasterChartTiles: Sendable {

		/// How much of a tile a chart covers.
		enum Extent: Sendable {
			case whole, part, nothing
		}

		/// How much wider the tiles are that are fetched to stand in for others.
		private static let overviewStep = 2

		/// Some of the tiles of a zoom level.
		struct Area: Equatable, Sendable {
			let zoom: Int
			let columns: ClosedRange<Int>
			let rows: ClosedRange<Int>

			func contains(_ tile: TileIndex) -> Bool {
				tile.z == zoom && columns.contains(tile.x) && rows.contains(tile.y)
			}

			var tiles: [TileIndex] {
				columns.flatMap { x in rows.map { TileIndex(z: zoom, x: x, y: $0) } }
			}

			/// The tiles of a wider zoom level over the area and half as much again
			/// on every side.
			func overview(at wider: Int) -> Area {
				let last = (1 << zoom) - 1
				func widened(_ range: ClosedRange<Int>) -> ClosedRange<Int> {
					let margin = (range.count + 1) / 2
					let (from, to) = (max(0, range.lowerBound - margin), min(last, range.upperBound + margin))
					return (from >> (zoom - wider))...(to >> (zoom - wider))
				}
				return Area(zoom: wider, columns: widened(columns), rows: widened(rows))
			}
		}

		/// How many tiles are worked on at once.
		private static let greatestLoad = 6
		/// How many wider zoom levels may stand in for a tile.
		private static let furthestStandIn = 6
		/// How long a missing tile is taken to be: it may be a passing fault.
		private static let absenceLife: Duration = .seconds(60)
		/// How many bytes of pictures are kept.
		#if os(macOS)
			private static let capacity = 384 << 20
		#else
			private static let capacity = 128 << 20
		#endif

		let source: RasterChartSource
		private let arrived: @MainActor @Sendable (TileIndex) -> Void
		private let state = OSAllocatedUnfairLock(initialState: State())

		private struct Request {
			let order: Int
			let scale: Int
		}

		private struct State {
			var clock = 0
			var pictures: [TileIndex: (image: CGImage, lastUse: Int)] = [:]
			var size = 0
			var extents: [TileIndex: (extent: Extent, date: ContinuousClock.Instant)] = [:]
			var waiting: [TileIndex: Request] = [:]
			var underWay: Set<TileIndex> = []
			var listeners: [TileIndex: [UUID: CheckedContinuation<Void, Never>]] = [:]
			/// What the map shows, whose tiles come first.
			var view: Area?
			/// The wider tiles around it.
			var overview: Area?
			/// The zoom level the map last drew at.
			var level: Int?

			mutating func tick() -> Int {
				clock += 1
				return clock
			}

			mutating func picture(_ tile: TileIndex) -> CGImage? {
				guard let image = pictures[tile]?.image else { return nil }
				let now = tick()
				pictures[tile]?.lastUse = now
				return image
			}

			func extent(_ tile: TileIndex) -> Extent? {
				guard let known = extents[tile] else { return nil }
				if known.extent == .nothing, known.date.duration(to: .now) > absenceLife { return nil }
				return known.extent
			}

			mutating func keep(_ image: CGImage?, _ extent: Extent, for tile: TileIndex) {
				if extents.count > 20_000 { extents = [:] }
				extents[tile] = (extent, .now)
				if let old = pictures.removeValue(forKey: tile) { size -= old.image.byteCount }
				guard let image else { return }
				pictures[tile] = (image, tick())
				size += image.byteCount
				guard size > capacity else { return }
				for (tile, picture) in pictures.sorted(by: { $0.value.lastUse < $1.value.lastUse }) {
					guard size > capacity * 3 / 4 else { return }
					pictures[tile] = nil
					size -= picture.image.byteCount
				}
			}

			private func isUrgent(_ tile: TileIndex) -> Bool {
				view?.contains(tile) ?? false || overview?.contains(tile) ?? false
			}

			/// Takes the next tile to fetch: one in view before any other, then the
			/// last asked for.
			mutating func next() -> (tile: TileIndex, scale: Int)? {
				guard underWay.count < greatestLoad else { return nil }
				func isLess(_ a: (TileIndex, Request), _ b: (TileIndex, Request)) -> Bool {
					let (first, second) = (isUrgent(a.0), isUrgent(b.0))
					return first == second ? a.1.order < b.1.order : second
				}
				guard let best = waiting.max(by: { isLess(($0.key, $0.value), ($1.key, $1.value)) })
				else { return nil }
				waiting[best.key] = nil
				underWay.insert(best.key)
				return (best.key, best.value.scale)
			}
		}

		/// - Parameters:
		///   - source: The chart.
		///   - arrived: Called for each tile once it has been fetched, or is known
		///     to be missing.
		init(source: RasterChartSource, arrived: @escaping @MainActor @Sendable (TileIndex) -> Void) {
			(self.source, self.arrived) = (source, arrived)
		}

		// MARK: Drawing

		/// The pictures to draw for a tile, first to last, each with the tile it
		/// is of. The tile itself is asked for if it is not there.
		func pictures(for tile: TileIndex, scale: Int) -> [(image: CGImage, tile: TileIndex)] {
			state.withLock { $0.level = tile.z }
			guard tile.z >= source.minimumZoom else { return [] }
			let wanted = tile.ancestor(at: source.maximumZoom)
			let found = state.withLock { state -> [(CGImage, TileIndex)] in
				if let own = state.picture(wanted) { return [(own, wanted)] }
				if state.extent(wanted) == .nothing { return [] }
				// Only what will be seen: the map waits for these to be drawn.
				var (closer, isComplete) = ([(CGImage, TileIndex)](), true)
				for child in wanted.children {
					if let image = state.picture(child) {
						closer.append((image, child))
					} else {
						let parts = child.children.compactMap { tile in state.picture(tile).map { ($0, tile) } }
						closer += parts
						isComplete = isComplete && parts.count == 4
					}
				}
				if isComplete { return closer }
				for zoom in stride(from: wanted.z - 1, through: max(0, wanted.z - Self.furthestStandIn), by: -1) {
					let wider = wanted.ancestor(at: zoom)
					if let image = state.picture(wider) { return [(image, wider)] + closer }
				}
				return closer
			}
			request(wanted, scale: scale)
			return found
		}

		/// The zoom level the map last drew at, or `nil` before it has.
		var level: Int? { state.withLock { $0.level } }

		/// Says what the map shows, and asks for what is missing there.
		func look(at view: Area, scale: Int) {
			let isNew = state.withLock { state in
				defer { state.view = view }
				return state.view != view
			}
			// A map seen aslant shows its horizon, which need not be hurried.
			guard isNew, view.zoom >= source.minimumZoom, view.tiles.count < 200 else { return }
			for tile in view.tiles { request(tile.ancestor(at: source.maximumZoom), scale: scale) }
			// The few wider ones are asked for last, and so come first: the chart is
			// then seen at once, if blurred, wherever the map goes next.
			let wider = min(view.zoom, source.maximumZoom) - Self.overviewStep
			guard wider >= source.minimumZoom else { return }
			let overview = view.overview(at: wider)
			state.withLock { $0.overview = overview }
			for tile in overview.tiles { request(tile, scale: scale) }
		}

		/// Asks for a tile, unless it is there, on its way, or known to be missing.
		func request(_ tile: TileIndex, scale: Int) {
			state.withLock { state in
				guard state.pictures[tile] == nil, !state.underWay.contains(tile),
					state.extent(tile) != .nothing
				else { return }
				state.waiting[tile] = Request(order: state.tick(), scale: scale)
				// The map has long gone elsewhere: it will ask again.
				if state.waiting.count > 400, let oldest = state.waiting.min(by: { $0.value.order < $1.value.order }) {
					state.waiting[oldest.key] = nil
				}
			}
			proceed()
		}

		private func proceed() {
			while let (tile, scale) = state.withLock({ $0.next() }) {
				Task.detached(priority: .userInitiated) { [self] in
					let image = await source.image(tile, scale)
					let extent = image.map { $0.isOpaque ? Extent.whole : .part } ?? .nothing
					let listeners = state.withLock { state in
						state.underWay.remove(tile)
						state.keep(image, extent, for: tile)
						return state.listeners.removeValue(forKey: tile) ?? [:]
					}
					for listener in listeners.values { listener.resume() }
					proceed()
					await arrived(tile)
				}
			}
		}

		// MARK: Cover

		/// How much of a tile the chart is known to cover. A tile not fetched yet
		/// is taken to be covered if the nearest wider one known is.
		func knownExtent(of tile: TileIndex) -> Extent? {
			guard tile.z >= source.minimumZoom else { return .nothing }
			let wanted = tile.ancestor(at: source.maximumZoom)
			return state.withLock { state in
				if let own = state.extent(wanted) { return own }
				for zoom in stride(from: wanted.z - 1, through: max(0, wanted.z - Self.furthestStandIn), by: -1) {
					if let wider = state.extent(wanted.ancestor(at: zoom)) { return wider == .whole ? .whole : nil }
				}
				return nil
			}
		}

		/// The picture of a tile, fetched if need be.
		func picture(of tile: TileIndex, scale: Int) async -> CGImage? {
			guard tile.z >= source.minimumZoom, tile.z <= source.maximumZoom else { return nil }
			if let image = state.withLock({ $0.picture(tile) }) { return image }
			await fetch(tile, scale: scale, patience: .seconds(20))
			return state.withLock { $0.picture(tile) }
		}

		/// Whether the chart covers all of a tile. It is fetched if that is not
		/// known, and taken not to be covered if that takes too long.
		func covers(_ tile: TileIndex, scale: Int, patience: Duration = .seconds(2)) async -> Bool {
			if let known = knownExtent(of: tile) { return known == .whole }
			await fetch(tile.ancestor(at: source.maximumZoom), scale: scale, patience: patience)
			return knownExtent(of: tile) == .whole
		}

		/// Waits for a tile to be fetched, but not for ever.
		private func fetch(_ wanted: TileIndex, scale: Int, patience: Duration) async {
			let id = UUID()
			let impatience = Task {
				try? await Task.sleep(for: patience)
				state.withLock { $0.listeners[wanted]?.removeValue(forKey: id) }?.resume()
			}
			defer { impatience.cancel() }
			await withCheckedContinuation { continuation in
				let isKnown = state.withLock { state in
					if state.pictures[wanted] != nil || state.extent(wanted) == .nothing { return true }
					state.listeners[wanted, default: [:]][id] = continuation
					return false
				}
				if isKnown { continuation.resume() } else { request(wanted, scale: scale) }
			}
		}
	}

	extension TileIndex {
		/// The tile of a wider zoom level this one lies in, or itself.
		func ancestor(at zoom: Int) -> TileIndex {
			zoom >= z ? self : TileIndex(z: zoom, x: x >> (z - zoom), y: y >> (z - zoom))
		}

		/// The four tiles of the next zoom level that make up this one.
		var children: [TileIndex] {
			[(0, 0), (1, 0), (0, 1), (1, 1)].map { TileIndex(z: z + 1, x: 2 * x + $0.0, y: 2 * y + $0.1) }
		}
	}

	extension CGImage {
		fileprivate var byteCount: Int { bytesPerRow * height }

		/// Whether nothing shows through the picture. A hairline between two areas,
		/// as smoothing leaves, does not count.
		var isOpaque: Bool {
			switch alphaInfo {
			case .none, .noneSkipFirst, .noneSkipLast: return true
			default: break
			}
			let side = 64
			var alphas = [UInt8](repeating: 0, count: side * side)
			return alphas.withUnsafeMutableBytes { bytes in
				guard
					let context = CGContext(
						data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
						space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
				else { return false }
				context.interpolationQuality = .medium
				context.draw(self, in: CGRect(x: 0, y: 0, width: side, height: side))
				return bytes.allSatisfy { $0 > 240 }
			}
		}
	}
#endif
