#if !os(watchOS)
	public import CoreGraphics
	internal import CoreText
	internal import Foundation
	public import Stheno

	extension NauticalChart {

		/// What a tile has to know of the chart: the rectangle to look in, and the
		/// scale it is drawn at.
		public struct Window: Sendable, Hashable {
			/// The southern limit, in degrees.
			public let south: Double
			/// The western limit, in degrees. Greater than ``east`` in a window
			/// that crosses the antimeridian.
			public let west: Double
			/// The northern limit, in degrees.
			public let north: Double
			/// The eastern limit, in degrees.
			public let east: Double
			/// The scale of the display, as the number after `1:`.
			public let scale: Int

			/// The window for a tile, wide enough for what reaches in from its
			/// neighbours: a symbol, a name or a light's sectors.
			/// - Parameter tile: The tile.
			public init(around tile: TileIndex) {
				let count = exp2(Double(tile.z))
				let margin = 1.0
				func longitude(_ x: Double) -> Double { x / count * 360 - 180 }
				func latitude(_ y: Double) -> Double {
					let clamped = min(max(y / count, 0), 1)
					return atan(sinh(.pi * (1 - 2 * clamped))) * 180 / .pi
				}
				func wrapped(_ longitude: Double) -> Double {
					longitude < -180 ? longitude + 360 : longitude > 180 ? longitude - 360 : longitude
				}
				let (x, y) = (Double(tile.x), Double(tile.y))
				north = latitude(y - margin)
				south = latitude(y + 1 + margin)
				if count <= 1 + 2 * margin {
					(west, east) = (-180, 180)
				} else {
					west = wrapped(longitude(x - margin))
					east = wrapped(longitude(x + 1 + margin))
				}
				let middle = latitude(y + 0.5) * .pi / 180
				let metresAcross = 2 * .pi * 6_378_137 * cos(middle) / count
				let displayed = NauticalChart.tileSize / NauticalChart.pointsPerMillimetre / 1000
				scale = Int((metresAcross / displayed).rounded())
			}
		}

		/// The side of a tile, in points.
		static let tileSize = 256.0
		/// How large a millimetre is drawn, in points. Between a phone and a
		/// desktop display.
		static let pointsPerMillimetre = 4.0

		/// Draws a tile of a chart. What the elements leave uncovered is left
		/// transparent.
		///
		/// - Parameters:
		///   - tile: The tile.
		///   - elements: What to draw, first to last, for the ``Window`` around
		///     the tile.
		///   - scheme: The light the chart is read in.
		///   - scale: Pixels to a point.
		/// - Returns: The picture, or `nil` if there was no memory for it.
		public static func image(
			of tile: TileIndex, elements: [Element], scheme: Scheme = .day, scale: Int = 2
		) -> CGImage? {
			let pixels = Int(tileSize) * scale
			guard let space = CGColorSpace(name: CGColorSpace.sRGB),
				let context = CGContext(
					data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
					space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
			else { return nil }
			// Points, with the origin at the top left.
			context.translateBy(x: 0, y: Double(pixels))
			context.scaleBy(x: Double(scale), y: -Double(scale))
			context.setLineJoin(.round)
			let pen = Pen(context: context, scheme: scheme)
			let grid = Grid(tile: tile)
			for element in elements { pen.draw(element, on: grid) }
			return context.makeImage()
		}
	}

	extension NauticalChart {

		/// Places positions on a tile, in points from its top left corner.
		struct Grid {
			let tile: TileIndex
			private let worldSize: Double

			init(tile: TileIndex) {
				self.tile = tile
				worldSize = exp2(Double(tile.z)) * NauticalChart.tileSize
			}

			/// The points of one shape, kept whole: where the world wraps round,
			/// they are all moved to the side the tile is on.
			func points(_ positions: [Coordinate]) -> [CGPoint] {
				let points = positions.map(unwrapped)
				guard let first = points.first else { return [] }
				let (least, greatest) = points.reduce((first.x, first.x)) {
					(min($0.0, $1.x), max($0.1, $1.x))
				}
				let away = (least + greatest) / 2 - NauticalChart.tileSize / 2
				let turns = (away / worldSize).rounded()
				return turns == 0 ? points : points.map { CGPoint(x: $0.x - turns * worldSize, y: $0.y) }
			}

			func point(_ position: Coordinate) -> CGPoint { points([position])[0] }

			private func unwrapped(_ position: Coordinate) -> CGPoint {
				// Web Mercator ends short of the poles.
				let latitude = min(max(position.latitude, -85.051_128_78), 85.051_128_78) * .pi / 180
				let x = (position.longitude + 180) / 360
				let y = (1 - asinh(tan(latitude)) / .pi) / 2
				return CGPoint(
					x: x * worldSize - Double(tile.x) * NauticalChart.tileSize,
					y: y * worldSize - Double(tile.y) * NauticalChart.tileSize)
			}
		}

		/// Draws elements in a context.
		struct Pen {
			let context: CGContext
			let scheme: Scheme
			/// The tile, and what little of a neighbour a line's width covers.
			private static let bounds = CGRect(
				x: 0, y: 0, width: NauticalChart.tileSize, height: NauticalChart.tileSize)

			init(context: CGContext, scheme: Scheme) {
				self.context = context
				self.scheme = scheme
			}

			func draw(_ element: Element, on grid: Grid) {
				switch element {
				case .fill(let rings, let ink):
					let path = path(rings, on: grid)
					guard path.boundingBoxOfPath.intersects(Self.bounds) else { return }
					context.addPath(path)
					context.setFillColor(scheme.color(ink))
					// A hairline of the same colour closes the seam that smoothing
					// would leave between two areas that share an edge.
					context.setStrokeColor(scheme.color(ink))
					context.setLineWidth(1)
					context.setLineDash(phase: 0, lengths: [])
					context.drawPath(using: .eoFillStroke)
				case .pattern(let rings, let pattern):
					let path = path(rings, on: grid)
					let area = path.boundingBoxOfPath.intersection(Self.bounds)
					guard !area.isEmpty else { return }
					context.saveGState()
					context.addPath(path)
					context.clip(using: .evenOdd)
					draw(pattern, over: area)
					context.restoreGState()
				case .line(let positions, let stroke):
					let points = grid.points(positions)
					guard points.count > 1 else { return }
					set(stroke)
					context.addLines(between: points)
					context.strokePath()
				case .symbol(let position, let symbol):
					at(grid.point(position)) { draw(symbol) }
				case .sounding(let position, let sounding):
					at(grid.point(position)) { draw(sounding) }
				case .lightSector(let position, let sector):
					at(grid.point(position)) { draw(sector) }
				case .text(let position, let text, let placement):
					at(grid.point(position)) { draw(text, placement) }
				}
			}

			/// Draws around a point, in millimetres.
			private func at(_ point: CGPoint, _ draw: () -> Void) {
				// Nothing reaches further than a tile.
				guard
					Self.bounds.insetBy(dx: -NauticalChart.tileSize, dy: -NauticalChart.tileSize)
						.contains(point)
				else { return }
				context.saveGState()
				context.translateBy(x: point.x, y: point.y)
				context.scaleBy(
					x: NauticalChart.pointsPerMillimetre, y: NauticalChart.pointsPerMillimetre)
				draw()
				context.restoreGState()
			}

			private func path(_ rings: [[Coordinate]], on grid: Grid) -> CGPath {
				let path = CGMutablePath()
				// Placed together, so that a hole goes where its outline does.
				let points = grid.points(rings.flatMap(\.self))
				var start = 0
				for ring in rings where !ring.isEmpty {
					path.addLines(between: Array(points[start..<start + ring.count]))
					path.closeSubpath()
					start += ring.count
				}
				return path
			}

			/// Sets up a line drawn in points.
			private func set(_ stroke: Stroke) {
				let width = stroke.width * NauticalChart.pointsPerMillimetre
				context.setStrokeColor(scheme.color(stroke.ink))
				context.setLineWidth(width)
				switch stroke.dash {
				case .solid:
					context.setLineCap(.round)
					context.setLineDash(phase: 0, lengths: [])
				case .dashed:
					context.setLineCap(.butt)
					context.setLineDash(phase: 0, lengths: [7 + width, 4 + width])
				case .dotted:
					context.setLineCap(.round)
					context.setLineDash(phase: 0, lengths: [0.01, width * 1.9])
				}
			}

			/// Lays a pattern on a grid that carries on from tile to tile.
			private func draw(_ pattern: Pattern, over area: CGRect) {
				let step = pattern == .dredged ? 8.0 : 16.0
				let ink: Ink =
					switch pattern {
					case .dredged, .shallowWater: .faintGray
					case .incompletelySurveyed, .unsurveyed: .conspicuousGray
					case .foul: .black
					}
				context.setFillColor(scheme.color(ink))
				context.setStrokeColor(scheme.color(ink))
				context.setLineWidth(0.8)
				context.setLineDash(phase: 0, lengths: [])
				let rows = Int(area.minY / step)...Int(area.maxY / step)
				let columns = Int(area.minX / step)...Int(area.maxX / step)
				for row in rows {
					for column in columns {
						let x = (Double(column) + 0.5) * step
						let y = (Double(row) + 0.5) * step
						// Every other row is shifted, so as not to look like ruled paper.
						let isShifted = !row.isMultiple(of: 2)
						switch pattern {
						case .dredged:
							context.fillEllipse(in: CGRect(x: x - 0.6, y: y - 0.6, width: 1.2, height: 1.2))
						case .shallowWater:
							guard column.isMultiple(of: 2) != isShifted else { continue }
							context.move(to: CGPoint(x: x - 4, y: y))
							context.addLine(to: CGPoint(x: x + 4, y: y))
						case .incompletelySurveyed:
							guard column.isMultiple(of: 2) != isShifted else { continue }
							context.move(to: CGPoint(x: x - 4, y: y + 4))
							context.addLine(to: CGPoint(x: x + 4, y: y - 4))
						case .unsurveyed:
							context.move(to: CGPoint(x: x - 8, y: y + 8))
							context.addLine(to: CGPoint(x: x + 8, y: y - 8))
						case .foul:
							guard column.isMultiple(of: 2) != isShifted else { continue }
							context.move(to: CGPoint(x: x - 2.5, y: y - 2.5))
							context.addLine(to: CGPoint(x: x + 2.5, y: y + 2.5))
							context.move(to: CGPoint(x: x + 2.5, y: y - 2.5))
							context.addLine(to: CGPoint(x: x - 2.5, y: y + 2.5))
						}
					}
				}
				context.strokePath()
			}

			// MARK: Text

			// Fonts may not be shared between threads, so every tile has its own.

			private let soundingFont = CTFontCreateWithName("Helvetica" as CFString, 2.4, nil)
			private let tenthsFont = CTFontCreateWithName("Helvetica" as CFString, 1.75, nil)
			private let boldFont = CTFontCreateWithName("Helvetica-Bold" as CFString, 2.4, nil)
			private let boldTenthsFont = CTFontCreateWithName(
				"Helvetica-Bold" as CFString, 1.75, nil)
			private let labelFont = CTFontCreateWithName("Helvetica" as CFString, 2.6, nil)
			let markFont = CTFontCreateWithName("Helvetica-Bold" as CFString, 2.2, nil)

			private func typeset(_ text: String, _ font: CTFont, _ ink: Ink) -> (line: CTLine, width: Double) {
				let attributes: [NSAttributedString.Key: Any] = [
					NSAttributedString.Key(kCTFontAttributeName as String): font,
					NSAttributedString.Key(kCTForegroundColorAttributeName as String): scheme.color(ink),
				]
				let line = CTLineCreateWithAttributedString(
					NSAttributedString(string: text, attributes: attributes))
				return (line, CTLineGetTypographicBounds(line, nil, nil, nil))
			}

			private func write(_ line: CTLine, x: Double, y: Double) {
				// The context runs downwards, and letters must not.
				context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
				context.textPosition = CGPoint(x: x, y: y)
				CTLineDraw(line, context)
			}

			func write(_ text: String, _ font: CTFont, _ ink: Ink, x: Double, y: Double) {
				write(typeset(text, font, ink).line, x: x, y: y)
			}

			private func draw(_ sounding: Sounding) {
				let ink: Ink = sounding.isDangerous ? .dangerousSounding : .safeSounding
				let metres = typeset(
					"\(sounding.metres)", sounding.isDangerous ? boldFont : soundingFont, ink)
				let start = -metres.width / 2
				write(metres.line, x: start, y: 0.85)
				var end = start + metres.width
				if let tenths = sounding.tenths {
					let small = typeset(
						"\(tenths)", sounding.isDangerous ? boldTenthsFont : tenthsFont, ink)
					write(small.line, x: end, y: 1.55)
					end += small.width
				}
				if sounding.isDrying {
					context.setStrokeColor(scheme.color(ink))
					context.setLineWidth(0.22)
					context.setLineDash(phase: 0, lengths: [])
					context.strokeLineSegments(between: [
						CGPoint(x: start, y: 1.25), CGPoint(x: start + metres.width, y: 1.25),
					])
				}
				if sounding.isDoubtful { write("?", tenthsFont, ink, x: end, y: -0.3) }
			}

			private func draw(_ text: String, _ placement: LabelPlacement) {
				let line = typeset(text, labelFont, .black)
				let (x, y): (Double, Double) =
					switch placement {
					case .name: (-line.width - 2.2, 3.4)
					case .light(let number): (5.2, 0.9 + Double(number) * 3.1)
					}
				// A halo, to be read over soundings and lines. It is drawn as the
				// outline of the letters, in the colour of the water.
				context.saveGState()
				context.setTextDrawingMode(.stroke)
				context.setLineWidth(0.7)
				context.setLineDash(phase: 0, lengths: [])
				let halo = CTLineCreateWithAttributedString(
					NSAttributedString(
						string: text,
						attributes: [
							NSAttributedString.Key(kCTFontAttributeName as String): labelFont,
							NSAttributedString.Key(
								kCTForegroundColorFromContextAttributeName as String): true,
						]))
				context.setStrokeColor(scheme.color(.deepWater))
				write(halo, x: x, y: y)
				context.restoreGState()
				write(line.line, x: x, y: y)
			}

			// MARK: Lights

			private func draw(_ sector: LightSector) {
				func point(_ bearing: Double, _ distance: Double) -> CGPoint {
					let angle = bearing * .pi / 180
					return CGPoint(x: sin(angle) * distance, y: -cos(angle) * distance)
				}
				context.setLineCap(.butt)
				if let length = sector.limitLength {
					context.setStrokeColor(scheme.color(.black))
					context.setLineWidth(0.25)
					context.setLineDash(phase: 0, lengths: [1.6, 1])
					context.strokeLineSegments(between: [
						.zero, point(sector.start, length), .zero, point(sector.end, length),
					])
				}
				let steps = max(2, Int((sector.end - sector.start) / 2))
				let arc = (0...steps).map { step in
					point(
						sector.start + (sector.end - sector.start) * Double(step) / Double(steps),
						sector.radius)
				}
				if sector.isObscured {
					context.setStrokeColor(scheme.color(.black))
					context.setLineWidth(0.25)
					context.setLineDash(phase: 0, lengths: [1.6, 1])
					context.addLines(between: arc)
					context.strokePath()
					return
				}
				context.setLineDash(phase: 0, lengths: [])
				for (ink, width) in [(Ink.black, 1.0), (sector.ink, 0.6)] {
					context.setStrokeColor(scheme.color(ink))
					context.setLineWidth(width)
					context.addLines(between: arc)
					context.strokePath()
				}
			}
		}
	}
#endif
