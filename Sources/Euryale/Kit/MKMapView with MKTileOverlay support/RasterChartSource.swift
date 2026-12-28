public import Foundation
public import Stheno

#if !os(watchOS)
	internal import MapKit

	/// A raster chart whose tiles the app supplies itself, for charts that a URL
	/// template cannot describe: encrypted, put together from several layers, or
	/// read from a package.
	///
	/// Euryale keeps no copy of the tiles. See ``MapKitView/rasterChart(_:)``.
	public struct RasterChartSource: Sendable, Equatable {

		/// Tells one chart from another: a change has the map ask for its tiles again.
		public let identifier: String
		/// The widest zoom level at which the chart is drawn.
		public let minimumZoom: Int
		/// The closest zoom level at which the chart is drawn.
		public let maximumZoom: Int
		let tile: @Sendable (TileIndex) async -> Data?

		/// Creates a source.
		/// - Parameters:
		///   - identifier: Tells the chart from another. Two sources with the same
		///     identifier and zoom levels are taken to draw the same thing.
		///   - minimumZoom: The widest zoom level at which the chart is drawn.
		///   - maximumZoom: The closest zoom level at which the chart is drawn.
		///   - tile: Returns a tile's image file, or `nil` where there is no chart.
		public init(
			identifier: String, minimumZoom: Int = 0, maximumZoom: Int = 20,
			tile: @escaping @Sendable (TileIndex) async -> Data?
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
			Task.detached(priority: .userInitiated) {
				let data = await source.tile(tile)
				result(data, data == nil ? CocoaError(.fileReadUnknown) : nil)
			}
		}
	}
#endif
