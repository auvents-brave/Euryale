#if !os(watchOS)
	public import Foundation
	internal import MapKit
	public import Stheno

	/// Where a raster chart lies. See ``MapKitView/rasterChart(_:level:)``.
	public enum RasterChartLevel: Sendable, Hashable, CaseIterable {
		/// Over the base map, the WMS underlay and the tile overlays, and under
		/// the map's place names.
		case belowLabels
		/// Over everything the map itself shows, place names included.
		case aboveLabels
	}

	/// A raster chart whose tiles the app supplies itself, for charts that a URL
	/// template cannot describe: encrypted, put together from several layers,
	/// read from a package, or drawn on the device.
	///
	/// Euryale keeps no copy of the tiles. See
	/// ``MapKitView/rasterChart(_:level:)``.
	public struct RasterChartSource: Sendable, Equatable {

		/// Tells one chart from another: a change has the map ask for its tiles again.
		public let identifier: String
		/// The widest zoom level at which the chart is drawn.
		public let minimumZoom: Int
		/// The closest zoom level at which the chart is drawn.
		public let maximumZoom: Int
		let tile: @Sendable (TileIndex, Int) async -> Data?

		/// Creates a source.
		/// - Parameters:
		///   - identifier: Tells the chart from another. Two sources with the same
		///     identifier and zoom levels are taken to draw the same thing.
		///   - minimumZoom: The widest zoom level at which the chart is drawn.
		///   - maximumZoom: The closest zoom level at which the chart is drawn.
		///   - tile: Returns a tile's image file, or `nil` where there is no
		///     chart. It is given the tile and how many pixels the display has to
		///     a point, for a chart that can be drawn at any size.
		public init(
			identifier: String, minimumZoom: Int = 0, maximumZoom: Int = 20,
			tile: @escaping @Sendable (TileIndex, Int) async -> Data?
		) {
			self.identifier = identifier
			self.minimumZoom = minimumZoom
			self.maximumZoom = maximumZoom
			self.tile = tile
		}

		/// Compares the identifiers and the zoom levels.
		public static func == (first: RasterChartSource, second: RasterChartSource) -> Bool {
			first.identifier == second.identifier && first.minimumZoom == second.minimumZoom
				&& first.maximumZoom == second.maximumZoom
		}
	}

	/// Hands the map the tiles of a ``RasterChartSource``.
	final class RasterChartOverlay: MKTileOverlay {

		let source: RasterChartSource

		init(source: RasterChartSource) {
			self.source = source
			super.init(urlTemplate: nil)
			minimumZ = source.minimumZoom
			maximumZ = source.maximumZoom
			canReplaceMapContent = false
		}

		override func loadTile(
			at path: MKTileOverlayPath, result: @Sendable @escaping (Data?, (any Error)?) -> Void
		) {
			let source = source
			let tile = TileIndex(z: path.z, x: path.x, y: path.y)
			let scale = max(1, Int(path.contentScaleFactor.rounded()))
			Task.detached(priority: .userInitiated) {
				let data = await source.tile(tile, scale)
				result(data, data == nil ? CocoaError(.fileReadUnknown) : nil)
			}
		}
	}
#endif
