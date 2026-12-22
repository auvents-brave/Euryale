#if !os(watchOS)
	internal import CoreGraphics
	internal import Foundation

	/// The symbols, drawn in millimetres around the position, downwards. Their
	/// designs are Euryale's own, after what paper charts have long used.
	extension NauticalChart.Pen {

		private typealias Ink = NauticalChart.Ink

		/// How high every buoy and beacon stands, so that a topmark sits on any.
		private static let markHeight = 4.4
		private static let outline = 0.28

		func draw(_ symbol: NauticalChart.Symbol) {
			context.setLineCap(.round)
			context.setLineDash(phase: 0, lengths: [])
			context.setLineWidth(0.36)
			context.setStrokeColor(scheme.color(.black))
			switch symbol {
			case .islet:
				paint(disc(0.9), fill: .land, stroke: .coastline)
			case .isolatedDanger:
				drawIsolatedDanger()
			case .dangerRing(let isDangerous):
				ring(2.5, fill: isDangerous ? .veryShallowWater : nil)
			case .rock(let isAlwaysSubmerged):
				let arms = isAlwaysSubmerged ? [0.0, 90] : [30.0, 90, 150]
				context.setLineWidth(0.42)
				segments(
					arms.flatMap { degrees -> [(Double, Double)] in
						let (x, y) = (cos(degrees * .pi / 180) * 1.4, sin(degrees * .pi / 180) * 1.4)
						return [(-x, -y), (x, y)]
					})
			case .nonDangerousWreck:
				wreck()
			case .dangerousWreck:
				ring(2.9, height: 1.8, fill: .veryShallowWater)
				wreck()
			case .visibleWreck:
				paint(polygon([(-2.4, -0.4), (2.6, -1.5), (1.6, 0.6), (-1.6, 0.6)]), fill: .builtUp, stroke: .black)
				segments([(0.2, -0.9), (-0.4, -3), (-2.8, 0.6), (2.8, 0.6)])
			case .submergedObstruction:
				ring(1.9, fill: .veryShallowWater)
				paint(disc(0.4), fill: .black)
			case .uncoveringObstruction:
				ring(1.9, fill: .intertidal)
				paint(disc(0.4), fill: .black)
			case .visibleObstruction:
				paint(disc(1.7), fill: .builtUp, stroke: .black)
				paint(disc(0.4), fill: .black)
			case .foulGround:
				segments([
					(-0.9, -1.4), (-0.9, 1.4), (0.9, -1.4), (0.9, 1.4), (-1.7, -0.6), (1.7, -0.6),
					(-1.7, 0.6), (1.7, 0.6),
				])
			case .floatingHazard:
				ring(1.9, fill: .veryShallowWater)
				context.move(to: CGPoint(x: -1.2, y: 0))
				context.addQuadCurve(to: .zero, control: CGPoint(x: -0.6, y: -1))
				context.addQuadCurve(to: CGPoint(x: 1.2, y: 0), control: CGPoint(x: 0.6, y: 1))
				context.strokePath()
			case .groundTackle:
				drawAnchor()
			case .uncertainPosition:
				write("?", markFont, .magenta, x: 1.7, y: -1)
			case .buoy(let shape, let paint):
				drawBuoy(shape, paint)
			case .beacon(let shape, let paint):
				drawBeacon(shape, paint)
			case .topmark(let shape, let paint, let isAfloat):
				context.saveGState()
				// What floats leans, and what stands on the bottom does not.
				if isAfloat { context.rotate(by: Self.lean) }
				context.translateBy(x: 0, y: -Self.markHeight - 0.3)
				draw(shape, paint)
				context.restoreGState()
			case .daymark(let shape, let paint):
				segments([(0, 0), (0, -2)])
				context.saveGState()
				context.translateBy(x: 0, y: -2)
				context.scaleBy(x: 1.3, y: 1.3)
				draw(shape, paint)
				context.restoreGState()
			case .light(let ink, let isRaised):
				drawFlare(ink, isRaised: isRaised)
			case .floodlight:
				paint(disc(0.6), fill: .lightYellow, stroke: .black)
				segments([(0.9, -0.5), (2.4, -1.4), (1.1, 0), (2.8, 0), (0.9, 0.5), (2.4, 1.4)])
			case .stripLight:
				paint(rectangle(-2, -0.4, 4, 0.8), fill: .lightYellow, stroke: .black)
			case .fogSignal:
				context.setStrokeColor(scheme.color(.magenta))
				for radius in [2.0, 3, 4] {
					context.addArc(
						center: .zero, radius: radius, startAngle: .pi * 0.62, endAngle: .pi * 0.88,
						clockwise: false)
					context.strokePath()
				}
			case .radarBeacon:
				context.setStrokeColor(scheme.color(.magenta))
				context.setLineDash(phase: 0, lengths: [1.6, 1])
				context.addPath(disc(3.6))
				context.strokePath()
			case .platform:
				paint(rectangle(-1.4, -1.4, 2.8, 2.8), fill: .builtUp, stroke: .black)
				paint(disc(0.4), fill: .black)
			case .pile:
				paint(disc(0.6), fill: .builtUp, stroke: .black)
			case .dolphin:
				paint(
					polygon([(-1, -0.6), (0, -1.2), (1, -0.6), (1, 0.6), (0, 1.2), (-1, 0.6)]),
					fill: .builtUp, stroke: .black)
			case .bollard:
				paint(disc(0.6), fill: .black)
			}
		}

		// MARK: Dangers

		private func drawIsolatedDanger() {
			let diamond = polygon([(0, -2.7), (2.7, 0), (0, 2.7), (-2.7, 0)])
			// An edge of its own keeps it apart from whatever lies under it.
			context.setLineWidth(1)
			paint(diamond, fill: .isolatedDanger, stroke: .deepWater)
			context.setLineWidth(0.3)
			paint(diamond, fill: .isolatedDanger, stroke: .isolatedDanger)
			context.setStrokeColor(scheme.color(ofMark: .white))
			context.setLineWidth(0.6)
			segments([(-0.9, -0.9), (0.9, 0.9), (-0.9, 0.9), (0.9, -0.9)])
		}

		/// A hull and its three masts, seen from above.
		private func wreck() {
			segments([(-2.1, 0), (2.1, 0), (-1.1, -0.7), (-1.1, 0.7), (0, -1.1), (0, 1.1), (1.1, -0.7), (1.1, 0.7)])
		}

		private func drawAnchor() {
			context.setStrokeColor(scheme.color(.magenta))
			segments([(0, -1.6), (0, 1.8), (-0.8, -0.9), (0.8, -0.9)])
			context.addArc(
				center: CGPoint(x: 0, y: 0.2), radius: 1.6, startAngle: .pi * 0.1, endAngle: .pi * 0.9,
				clockwise: false)
			context.strokePath()
		}

		/// The dotted line around a danger.
		private func ring(_ radius: Double, height: Double? = nil, fill: Ink?) {
			let height = height ?? radius
			let path = CGPath(
				ellipseIn: CGRect(x: -radius, y: -height, width: 2 * radius, height: 2 * height),
				transform: nil)
			if let fill { paint(path, fill: fill) }
			context.saveGState()
			context.setLineWidth(0.42)
			context.setLineDash(phase: 0, lengths: [0.001, 0.82])
			context.addPath(path)
			context.strokePath()
			context.restoreGState()
		}

		// MARK: Lights

		private func drawFlare(_ ink: Ink, isRaised: Bool) {
			context.saveGState()
			context.rotate(by: isRaised ? .pi / 4 : .pi * 3 / 4)
			let flare = CGMutablePath()
			flare.move(to: CGPoint(x: 0, y: -0.7))
			flare.addCurve(
				to: CGPoint(x: 0, y: -6), control1: CGPoint(x: 1, y: -3), control2: CGPoint(x: 1.6, y: -6))
			flare.addCurve(
				to: CGPoint(x: 0, y: -0.7), control1: CGPoint(x: -1.6, y: -6),
				control2: CGPoint(x: -1, y: -3))
			flare.closeSubpath()
			context.setLineWidth(0.18)
			paint(flare, fill: ink, stroke: .black)
			context.restoreGState()
		}

		// MARK: Buoys and beacons

		private static let lean = 14 * Double.pi / 180

		private func drawBuoy(_ shape: NauticalChart.BuoyShape, _ coat: NauticalChart.Paint) {
			if shape == .unknown {
				fill(disc(1.5), with: coat)
				return
			}
			let top = -Self.markHeight
			let body: CGPath
			switch shape {
			case .unknown, .conical: body = polygon([(-1.8, 0), (0, top), (1.8, 0)])
			case .can: body = polygon([(-1.6, 0), (-1.3, top), (1.3, top), (1.6, 0)])
			case .spherical:
				body = CGPath(ellipseIn: CGRect(x: -2.1, y: top, width: 4.2, height: -top), transform: nil)
			case .pillar:
				body = polygon([
					(-1.9, 0), (-1.5, -1.2), (-0.5, -1.5), (-0.35, top), (0.35, top), (0.5, -1.5), (1.5, -1.2),
					(1.9, 0),
				])
			case .spar, .ice: body = rectangle(-0.45, top, 0.9, -top)
			case .barrel:
				body = CGPath(
					roundedRect: CGRect(x: -2.2, y: -2.4, width: 4.4, height: 2.4), cornerWidth: 0.9,
					cornerHeight: 0.9, transform: nil)
			case .superBuoy:
				body = polygon([
					(-2.8, 0), (-2.3, -1.5), (-0.4, -1.9), (-0.3, top), (0.3, top), (0.4, -1.9), (2.3, -1.5), (2.8, 0),
				])
			case .lightFloat, .lightVessel:
				let length = shape == .lightVessel ? 3.4 : 2.6
				body = polygon([
					(-length + 0.8, 0), (-length, -1.4), (-0.35, -1.4), (-0.35, top), (0.35, top), (0.35, -1.4),
					(length, -1.4), (length - 0.8, 0),
				])
			case .mooring: body = polygon([(-1.8, 0), (-1.4, -2), (1.4, -2), (1.8, 0)])
			}
			context.saveGState()
			let isShip = shape == .lightFloat || shape == .lightVessel
			if !isShip { context.rotate(by: Self.lean) }
			if shape == .barrel { segments([(0, -2), (0, top)]) }
			if shape == .mooring {
				context.addPath(CGPath(ellipseIn: CGRect(x: -0.6, y: -3.2, width: 1.2, height: 1.2), transform: nil))
				context.strokePath()
			}
			fill(body, with: coat)
			context.restoreGState()
			position()
		}

		private func drawBeacon(_ shape: NauticalChart.BeaconShape, _ coat: NauticalChart.Paint) {
			let top = -Self.markHeight
			switch shape {
			case .withy:
				segments([(0, 0), (0, top), (0, -2), (-0.9, -3.4), (0, -2.6), (0.9, -4)])
			case .cairn:
				let stones = CGMutablePath()
				for (x, y) in [(-1.0, -0.9), (1.0, -0.9), (0, -2.5)] {
					stones.addEllipse(in: CGRect(x: x - 1, y: y - 0.9, width: 2, height: 1.8))
				}
				fill(stones, with: coat)
			case .tower:
				fill(polygon([(-1.6, 0), (-1, top), (1, top), (1.6, 0)]), with: coat)
			case .lattice:
				fill(polygon([(-1.5, 0), (-0.6, top), (0.6, top), (1.5, 0)]), with: coat)
				segments([(-1.4, -0.4), (0.8, -2.9), (1.4, -0.4), (-0.8, -2.9)])
			case .unknown, .stake, .pile, .buoyant:
				let half = shape == .pile ? 0.75 : 0.45
				fill(rectangle(-half, top, 2 * half, -top), with: coat)
			}
			// What stands on the bottom has a foot, and what floats has none.
			if shape != .buoyant { segments([(-1.5, 0), (1.5, 0)]) }
			position()
		}

		/// The point a mark is at.
		private func position() {
			context.setLineWidth(Self.outline)
			paint(disc(0.45), fill: .deepWater, stroke: .black)
		}

		/// Draws a topmark or a daymark standing on the origin.
		private func draw(_ shape: NauticalChart.TopmarkShape, _ coat: NauticalChart.Paint) {
			func up(_ y: Double, _ height: Double = 1.7) -> CGPath {
				polygon([(-1, y), (0, y - height), (1, y)])
			}
			func down(_ y: Double, _ height: Double = 1.7) -> CGPath {
				polygon([(-1, y - height), (1, y - height), (0, y)])
			}
			func ball(_ y: Double, _ radius: Double = 0.9) -> CGPath {
				CGPath(
					ellipseIn: CGRect(x: -radius, y: y - 2 * radius, width: 2 * radius, height: 2 * radius),
					transform: nil)
			}
			func rhombus(_ y: Double) -> CGPath {
				polygon([(0, y), (1, y - 1.1), (0, y - 2.2), (-1, y - 1.1)])
			}
			/// Crosses and brooms are lines, in the first colour and an outline.
			func lines(_ ends: [(Double, Double)]) {
				for (width, color) in [
					(0.95, scheme.color(.black)),
					(0.5, coat.colors.first.map(scheme.color(ofMark:)) ?? scheme.color(.conspicuousGray)),
				] {
					context.setLineWidth(width)
					context.setStrokeColor(color)
					segments(ends)
				}
			}
			func plus(_ y: Double) -> [(Double, Double)] { [(0, y), (0, y - 2), (-1, y - 1), (1, y - 1)] }

			switch shape {
			case .coneUp, .triangleUp: fill([up(0)], with: coat)
			case .coneDown, .triangleDown: fill([down(0)], with: coat)
			case .sphere, .circle: fill([ball(0)], with: coat)
			case .twoSpheres: fill([ball(-2), ball(0)], with: coat)
			case .cylinder, .verticalRectangle: fill([rectangle(-0.7, -2, 1.4, 2)], with: coat)
			case .board, .horizontalRectangle: fill([rectangle(-1.2, -1.4, 2.4, 1.4)], with: coat)
			case .square, .other: fill([rectangle(-0.9, -1.8, 1.8, 1.8)], with: coat)
			case .cubeOnPoint, .rhombus: fill([rhombus(0)], with: coat)
			case .conesPointToPoint: fill([down(-1.7), up(0)], with: coat)
			case .conesBaseToBase: fill([up(-1.9), down(0)], with: coat)
			case .twoConesUp: fill([up(-1.9), up(0)], with: coat)
			case .twoConesDown: fill([down(-1.9), down(0)], with: coat)
			case .trapeziumUp: fill([polygon([(-1.2, 0), (-0.7, -1.6), (0.7, -1.6), (1.2, 0)])], with: coat)
			case .trapeziumDown: fill([polygon([(-0.7, 0), (-1.2, -1.6), (1.2, -1.6), (0.7, 0)])], with: coat)
			case .flag: fill([polygon([(0, 0), (0, -2.2), (2, -1.6), (0, -1)])], with: coat)
			case .sphereOverRhombus: fill([ball(-2.2), rhombus(0)], with: coat)
			case .triangleOverCircle: fill([up(-1.8), ball(0)], with: coat)
			case .rhombusOverCircle: fill([rhombus(-1.8), ball(0)], with: coat)
			case .circleOverTriangle: fill([ball(-1.7), up(0)], with: coat)
			case .uprightCrossOverCircle:
				fill([ball(0)], with: coat)
				lines(plus(-1.9))
			case .diagonalCross: lines([(-0.9, 0), (0.9, -1.8), (0.9, 0), (-0.9, -1.8)])
			case .uprightCross: lines(plus(0))
			case .twoUprightCrosses: lines(plus(-2.2) + plus(0))
			case .letterT: lines([(0, 0), (0, -1.9), (-1, -1.9), (1, -1.9)])
			case .besomUp: lines([(0, 0), (-0.9, -1.9), (0, 0), (0, -2.1), (0, 0), (0.9, -1.9)])
			case .besomDown: lines([(0, -2), (-0.9, 0), (0, -2), (0, 0.1), (0, -2), (0.9, 0)])
			}
		}

		// MARK: Paint

		private func fill(_ path: CGPath, with coat: NauticalChart.Paint) { fill([path], with: coat) }

		/// Fills parts that share a coat of paint, from the top of the first to
		/// the bottom of the last, and outlines them.
		private func fill(_ parts: [CGPath], with coat: NauticalChart.Paint) {
			let whole = CGMutablePath()
			for part in parts { whole.addPath(part) }
			let box = whole.boundingBoxOfPath
			let colors = coat.colors.isEmpty ? [scheme.color(.faintGray)] : coat.colors.map(scheme.color(ofMark:))
			context.saveGState()
			context.addPath(whole)
			context.clip()
			let count = Double(colors.count)
			for (index, color) in colors.enumerated() {
				context.setFillColor(color)
				let place = Double(index)
				switch coat.pattern {
				case .horizontalStripes, .stripes:
					let height = box.height / count
					context.fill(CGRect(x: box.minX, y: box.minY + place * height, width: box.width, height: height))
				case .verticalStripes:
					// Two colours alternate, as stripes too few would look like halves.
					let stripes = colors.count == 2 ? 4.0 : count
					let width = box.width / stripes
					for stripe in stride(from: place, to: stripes, by: count) {
						context.fill(
							CGRect(x: box.minX + stripe * width, y: box.minY, width: width, height: box.height))
					}
				case .diagonalStripes:
					let width = (box.width + box.height) / (2 * count)
					for stripe in stride(from: place, to: 2 * count, by: count) {
						let x = box.minX - box.height + stripe * width
						context.addPath(
							polygon([
								(x, box.maxY), (x + width, box.maxY), (x + width + box.height, box.minY),
								(x + box.height, box.minY),
							]))
						context.fillPath()
					}
				case .squares:
					let (width, height) = (box.width / 2, box.height / 4)
					for row in 0..<4 {
						for column in 0..<2 where (row + column) % colors.count == index {
							context.fill(
								CGRect(
									x: box.minX + Double(column) * width, y: box.minY + Double(row) * height,
									width: width, height: height))
						}
					}
				case .border:
					let inset = min(box.width, box.height) * 0.22 * place
					context.fill(box.insetBy(dx: inset, dy: inset))
				}
			}
			context.restoreGState()
			context.setLineWidth(Self.outline)
			context.setStrokeColor(scheme.color(.black))
			context.addPath(whole)
			context.strokePath()
		}

		private func paint(_ path: CGPath, fill: Ink, stroke: Ink? = nil) {
			context.setFillColor(scheme.color(fill))
			context.addPath(path)
			guard let stroke else {
				context.fillPath()
				return
			}
			context.setStrokeColor(scheme.color(stroke))
			context.drawPath(using: .fillStroke)
		}

		// MARK: Shapes

		private func disc(_ radius: Double) -> CGPath {
			CGPath(
				ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius),
				transform: nil)
		}

		private func rectangle(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGPath {
			CGPath(rect: CGRect(x: x, y: y, width: width, height: height), transform: nil)
		}

		private func polygon(_ corners: [(Double, Double)]) -> CGPath {
			let path = CGMutablePath()
			path.addLines(between: corners.map { CGPoint(x: $0.0, y: $0.1) })
			path.closeSubpath()
			return path
		}

		/// Strokes from the first point to the second, the third to the fourth,
		/// and so on.
		private func segments(_ ends: [(Double, Double)]) {
			context.strokeLineSegments(between: ends.map { CGPoint(x: $0.0, y: $0.1) })
		}
	}
#endif
