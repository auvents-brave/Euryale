#if !os(watchOS)
	public import CoreGraphics
	public import Foundation
	internal import ImageIO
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
	/// Where the chart covers the map, neither the base map nor the other tiles
	/// are fetched or shown. While a tile is on its way, those of the other zoom
	/// levels stand in for it. Tiles are kept in memory only. See
	/// ``MapKitView/rasterChart(_:level:)``.
	public struct RasterChartSource: Sendable, Equatable {

		/// Tells one chart from another: a change has the map ask for its tiles again.
		public let identifier: String
		/// The widest zoom level at which the chart is drawn.
		public let minimumZoom: Int
		/// The closest zoom level at which the chart is drawn.
		public let maximumZoom: Int
		let image: @Sendable (TileIndex, Int) async -> CGImage?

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
			self = .drawn(identifier: identifier, minimumZoom: minimumZoom, maximumZoom: maximumZoom) {
				await tile($0, $1).flatMap(Self.decode)
			}
		}

		private init(
			identifier: String, minimumZoom: Int, maximumZoom: Int,
			image: @escaping @Sendable (TileIndex, Int) async -> CGImage?
		) {
			self.identifier = identifier
			self.minimumZoom = minimumZoom
			self.maximumZoom = maximumZoom
			self.image = image
		}

		/// Creates a source of tiles drawn on the device, which need not be made
		/// into files.
		/// - Parameters:
		///   - identifier: Tells the chart from another, as in
		///     ``init(identifier:minimumZoom:maximumZoom:tile:)``.
		///   - minimumZoom: The widest zoom level at which the chart is drawn.
		///   - maximumZoom: The closest zoom level at which the chart is drawn.
		///   - image: Returns a tile's picture, or `nil` where there is no chart.
		///     It is given the tile and how many pixels the display has to a point.
		/// - Returns: The source.
		public static func drawn(
			identifier: String, minimumZoom: Int = 0, maximumZoom: Int = 20,
			image: @escaping @Sendable (TileIndex, Int) async -> CGImage?
		) -> RasterChartSource {
			RasterChartSource(
				identifier: identifier, minimumZoom: minimumZoom, maximumZoom: maximumZoom, image: image)
		}

		/// Reads an image file at once, rather than when the map comes to draw it.
		private static func decode(_ data: Data) -> CGImage? {
			CGImageSourceCreateWithData(data as CFData, nil).flatMap {
				CGImageSourceCreateImageAtIndex(
					$0, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
			}
		}

		/// Compares the identifiers and the zoom levels.
		public static func == (first: RasterChartSource, second: RasterChartSource) -> Bool {
			first.identifier == second.identifier && first.minimumZoom == second.minimumZoom
				&& first.maximumZoom == second.maximumZoom
		}
	}
#endif
