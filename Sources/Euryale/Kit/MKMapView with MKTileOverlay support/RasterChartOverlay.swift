#if !os(watchOS)
	import ImageIO
	import MapKit
	import Stheno
	import UniformTypeIdentifiers
	import os

	/// A ``RasterChartSource`` on the map.
	final class RasterChartOverlay: NSObject, MKOverlay {
		let source: RasterChartSource
		let tiles: RasterChartTiles
		/// Goes over the chart on the map.
		let detail: RasterChartDetail
		let coordinate = CLLocationCoordinate2D(latitude: 0, longitude: 0)
		let boundingMapRect = MKMapRect.world

		init(
			source: RasterChartSource,
			arrived: @escaping @MainActor @Sendable (TileIndex) -> Void = { _ in }
		) {
			self.source = source
			tiles = RasterChartTiles(source: source, arrived: arrived)
			detail = RasterChartDetail(tiles)
		}
	}

	/// Draws a chart's tiles, with those of other zoom levels standing in for the
	/// ones on their way: MapKit's own renderer would let the base map through.
	final class RasterChartRenderer: MKOverlayRenderer {

		private let tiles: RasterChartTiles

		init(_ chart: RasterChartOverlay) {
			tiles = chart.tiles
			super.init(overlay: chart)
		}

		override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
			let area = RasterChartTiles.Area(mapRect, zoomScale: zoomScale)
			let scale = max(1, Int(contentScaleFactor.rounded()))
			for tile in area.tiles {
				let pictures = tiles.pictures(for: tile, scale: scale)
				guard !pictures.isEmpty else { continue }
				context.saveGState()
				context.setShouldAntialias(false)
				context.clip(to: rect(for: tile.mapRect))
				for picture in pictures {
					context.interpolationQuality = picture.tile == tile ? .default : .low
					let place = rect(for: picture.tile.mapRect)
					context.saveGState()
					context.translateBy(x: place.minX, y: place.maxY)
					context.scaleBy(x: 1, y: -1)
					context.draw(picture.image, in: CGRect(origin: .zero, size: place.size))
					context.restoreGState()
				}
				context.restoreGState()
			}
		}
	}

	/// A chart's tiles as they are, over what ``RasterChartRenderer`` draws of them:
	/// MapKit has that drawn too coarsely for a fine screen.
	final class RasterChartDetail: MKTileOverlay {
		private let tiles: RasterChartTiles

		init(_ tiles: RasterChartTiles) {
			self.tiles = tiles
			super.init(urlTemplate: nil)
			(minimumZ, maximumZ) = (tiles.source.minimumZoom, tiles.source.maximumZoom)
		}

		override func loadTile(
			at path: MKTileOverlayPath, result: @Sendable @escaping (Data?, (any Error)?) -> Void
		) {
			let tile = TileIndex(z: path.z, x: path.x, y: path.y)
			let scale = max(1, Int(path.contentScaleFactor.rounded()))
			Task.detached(priority: .userInitiated) { [tiles] in
				let image = await tiles.picture(of: tile, scale: scale)
				result(image?.file ?? CachedTileOverlay.transparentTile, nil)
			}
		}
	}

	extension CGImage {
		/// The picture in a file, of the kind quickest to write.
		fileprivate var file: Data? {
			let data = NSMutableData()
			guard let writer = CGImageDestinationCreateWithData(data, UTType.tiff.identifier as CFString, 1, nil)
			else { return nil }
			CGImageDestinationAddImage(writer, self, nil)
			return CGImageDestinationFinalize(writer) ? data as Data : nil
		}
	}

	/// Takes the place of Apple's base map, which is neither fetched nor shown as
	/// long as it is on the map.
	final class BaseMapCurtain: MKTileOverlay {
		init() {
			super.init(urlTemplate: nil)
			canReplaceMapContent = true
		}

		override func loadTile(
			at path: MKTileOverlayPath, result: @Sendable @escaping (Data?, (any Error)?) -> Void
		) {
			result(CachedTileOverlay.transparentTile, nil)
		}
	}

	/// The charts on the map, for what lies under them to know where it is hidden.
	final class RasterChartCover: Sendable {

		private struct State {
			var charts: [RasterChartTiles] = []
			var hidden: Set<TileIndex> = []
		}

		private let state = OSAllocatedUnfairLock(initialState: State())

		/// The charts, whichever comes first.
		var charts: [RasterChartTiles] {
			get { state.withLock { $0.charts } }
			set { state.withLock { $0.charts = newValue } }
		}

		var isInUse: Bool { !charts.isEmpty }

		/// Whether a chart covers all of a tile, once that is known.
		func hides(_ tile: TileIndex, scale: Int) async -> Bool {
			for chart in charts where await chart.covers(tile, scale: scale) {
				state.withLock { _ = $0.hidden.insert(tile) }
				return true
			}
			return false
		}

		/// Whether the charts cover all of an area, or `nil` while that is not known.
		func hides(_ area: RasterChartTiles.Area) -> Bool? {
			let charts = charts
			var isKnown = true
			for tile in area.tiles {
				let extents = charts.map { $0.knownExtent(of: tile) }
				if extents.contains(.whole) { continue }
				if !extents.contains(nil) { return false }
				isKnown = false
			}
			return isKnown ? true : nil
		}

		/// Whether a tile was left out that turns out not to be covered.
		func hasWronglyHidden(_ tile: TileIndex) -> Bool {
			let isHidden = state.withLock { $0.hidden.contains(tile) }
			return isHidden && !charts.contains { $0.knownExtent(of: tile) == .whole }
		}

		/// Forgets which tiles were left out, as they are to be fetched again.
		/// - Returns: Whether there were any.
		func forgetHidden() -> Bool {
			state.withLock { state in
				defer { state.hidden = [] }
				return !state.hidden.isEmpty
			}
		}
	}

	extension RasterChartTiles.Area {
		/// The tiles in a part of the map, at the zoom level the map draws at.
		init(_ mapRect: MKMapRect, zoomScale: MKZoomScale) {
			// A tile is 256 points across.
			let zoom = log2(Double(zoomScale) * MKMapSize.world.width / 256)
			self.init(mapRect, zoom: min(max(Int(zoom.rounded()), 0), 30))
		}

		/// The tiles of a zoom level in a part of the map.
		init(_ mapRect: MKMapRect, zoom: Int) {
			let side = MKMapSize.world.width / exp2(Double(zoom))
			let last = (1 << zoom) - 1
			// A hair inside, so as not to take the next tiles for an edge in common.
			func range(_ from: Double, _ to: Double) -> ClosedRange<Int> {
				let first = min(max(Int(((from / side) + 1e-6).rounded(.down)), 0), last)
				return first...max(first, min(Int(((to / side) - 1e-6).rounded(.down)), last))
			}
			self.init(
				zoom: zoom, columns: range(mapRect.minX, mapRect.maxX), rows: range(mapRect.minY, mapRect.maxY))
		}
	}

	extension TileIndex {
		/// Where the tile lies on the map.
		var mapRect: MKMapRect {
			let side = MKMapSize.world.width / exp2(Double(z))
			return MKMapRect(x: Double(x) * side, y: Double(y) * side, width: side, height: side)
		}
	}
#endif
