#if !os(watchOS)
	internal import CoreGraphics
	internal import Foundation
	internal import ImageIO
	internal import MapKit
	internal import Stheno

	extension NauticalChart {

		/// Where a map gets the chart it draws.
		public struct Source: Sendable, Equatable {

			/// Tells one chart from another. It has to change whenever the chart
			/// does, or the choices it is drawn by, such as the safety contour:
			/// tiles already on the map are only drawn again then.
			public let identifier: String
			/// The light the chart is read in.
			public let scheme: Scheme
			/// The furthest zoom out at which the chart is drawn.
			public let minimumZoom: Int
			/// The furthest zoom in at which it is. Beyond it the map enlarges the
			/// tiles it has.
			public let maximumZoom: Int
			/// What to draw in a window, first to last.
			let elements: @Sendable (Window) -> [Element]

			/// Creates a source.
			/// - Parameters:
			///   - identifier: Tells this chart, drawn this way, from any other.
			///   - scheme: The light the chart is read in.
			///   - minimumZoom: The furthest zoom out at which it is drawn. A
			///     detailed chart is unreadable from too far.
			///   - maximumZoom: The furthest zoom in at which it is drawn.
			///   - elements: What to draw in a window, first to last. It is called
			///     from several threads at once.
			public init(
				identifier: String, scheme: Scheme = .day, minimumZoom: Int = 9, maximumZoom: Int = 19,
				elements: @escaping @Sendable (Window) -> [Element]
			) {
				self.identifier = identifier
				self.scheme = scheme
				self.minimumZoom = minimumZoom
				self.maximumZoom = maximumZoom
				self.elements = elements
			}

			/// Two sources are the same if they are told to be, and are drawn alike.
			public static func == (first: Source, second: Source) -> Bool {
				first.identifier == second.identifier && first.scheme == second.scheme
					&& first.minimumZoom == second.minimumZoom && first.maximumZoom == second.maximumZoom
			}

			/// A tile of the chart as a PNG, or `nil` if it could not be drawn.
			func tile(_ tile: TileIndex, scale: Int) -> Data? {
				guard
					let image = NauticalChart.image(
						of: tile, elements: elements(Window(around: tile)), scheme: scheme, scale: scale)
				else { return nil }
				let data = NSMutableData()
				guard
					let destination = CGImageDestinationCreateWithData(
						data, "public.png" as CFString, 1, nil)
				else { return nil }
				CGImageDestinationAddImage(destination, image, nil)
				return CGImageDestinationFinalize(destination) ? data as Data : nil
			}
		}
	}

	/// The tiles of a ``NauticalChart/Source``, drawn when the map asks.
	///
	/// They are not kept on disk: drawing one takes a few milliseconds, and a
	/// stored tile could outlive a correction to the chart.
	final class NauticalChartOverlay: MKTileOverlay {

		let source: NauticalChart.Source

		init(source: NauticalChart.Source) {
			self.source = source
			super.init(urlTemplate: nil)
			minimumZ = source.minimumZoom
			maximumZ = source.maximumZoom
			// The base map shows where the chart has nothing.
			canReplaceMapContent = false
		}

		override func loadTile(
			at path: MKTileOverlayPath, result: @Sendable @escaping (Data?, (any Error)?) -> Void
		) {
			let source = source
			let tile = TileIndex(z: path.z, x: path.x, y: path.y)
			let scale = max(1, Int(path.contentScaleFactor.rounded()))
			DispatchQueue.global(qos: .userInitiated).async {
				let data = source.tile(tile, scale: scale)
				result(data, data == nil ? CocoaError(.fileReadUnknown) : nil)
			}
		}
	}
#endif
