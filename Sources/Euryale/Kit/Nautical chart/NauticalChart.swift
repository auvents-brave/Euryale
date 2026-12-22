#if !os(watchOS)
	public import Stheno

	/// What a nautical chart is drawn from, and how it is drawn.
	///
	/// A chart is a list of ``Element``s, first to last. They say what is there
	/// and not what it looks like: a colour is named by its use, a symbol by its
	/// meaning, and a ``Scheme`` gives both their looks. Working out which
	/// elements a chart calls for is left to whoever decodes it.
	///
	/// Sizes are in millimetres on the display.
	public enum NauticalChart {

		/// What a colour is used for.
		public enum Ink: String, Sendable, Hashable, CaseIterable {
			case noData, intertidal
			case veryShallowWater, mediumShallowWater, mediumDeepWater, deepWater
			case land, builtUp, coastline
			case safetyContour, depthContour, safeSounding, dangerousSounding
			case conspicuousGray, faintGray, faintMagenta, magenta, black
			case isolatedDanger
			case lightRed, lightGreen, lightYellow
		}

		/// A pattern laid over an area.
		public enum Pattern: String, Sendable, Hashable, CaseIterable {
			case shallowWater, dredged, incompletelySurveyed, unsurveyed, foul
		}

		/// How a line is broken up.
		public enum Dash: String, Sendable, Hashable, CaseIterable {
			case solid, dashed, dotted
		}

		/// How a line is drawn.
		public struct Stroke: Sendable, Hashable {
			/// What its colour is for.
			public var ink: Ink
			/// Its width, in millimetres.
			public var width: Double
			/// How it is broken up.
			public var dash: Dash

			/// Creates a stroke.
			/// - Parameters:
			///   - ink: What its colour is for.
			///   - width: Its width, in millimetres.
			///   - dash: How it is broken up.
			public init(ink: Ink, width: Double, dash: Dash = .solid) {
				self.ink = ink
				self.width = width
				self.dash = dash
			}
		}

		/// A colour a mark is painted in, numbered as S-57's `COLOUR` is.
		public enum MarkColor: Int, Sendable, Hashable, CaseIterable {
			case white = 1
			case black, red, green, blue, yellow, gray, brown, amber, violet, orange, magenta, pink
		}

		/// How several colours share a mark, numbered as S-57's `COLPAT` is.
		public enum MarkPattern: Int, Sendable, Hashable, CaseIterable {
			case horizontalStripes = 1
			case verticalStripes, diagonalStripes, squares, stripes, border
		}

		/// How a mark is painted.
		public struct Paint: Sendable, Hashable {
			/// Its colours, from the top or from the left. Empty for a mark whose
			/// colours are not known, drawn grey.
			public var colors: [MarkColor]
			/// How they share the mark.
			public var pattern: MarkPattern

			/// Creates a coat of paint.
			/// - Parameters:
			///   - colors: The colours, from the top or from the left.
			///   - pattern: How they share the mark.
			public init(_ colors: [MarkColor], pattern: MarkPattern = .horizontalStripes) {
				self.colors = colors
				self.pattern = pattern
			}
		}

		/// The shape of a buoy, numbered as S-57's `BOYSHP` is, and from 100 for
		/// what else floats.
		public enum BuoyShape: Int, Sendable, Hashable, CaseIterable {
			case unknown = 0
			case conical, can, spherical, pillar, spar, barrel, superBuoy, ice
			case lightFloat = 100
			case lightVessel, mooring
		}

		/// The shape of a beacon, numbered as S-57's `BCNSHP` is.
		public enum BeaconShape: Int, Sendable, Hashable, CaseIterable {
			case unknown = 0
			case stake, withy, tower, lattice, pile, cairn, buoyant
		}

		/// The shape of a topmark or a daymark, numbered as S-57's `TOPSHP` is.
		public enum TopmarkShape: Int, Sendable, Hashable, CaseIterable {
			case other = 0
			case coneUp, coneDown, sphere, twoSpheres, cylinder, board, diagonalCross
			case uprightCross, cubeOnPoint, conesPointToPoint, conesBaseToBase, rhombus
			case twoConesUp, twoConesDown, besomUp, besomDown, flag, sphereOverRhombus
			case square, horizontalRectangle, verticalRectangle, trapeziumUp, trapeziumDown
			case triangleUp, triangleDown, circle, twoUprightCrosses, letterT
			case triangleOverCircle, uprightCrossOverCircle, rhombusOverCircle
			case circleOverTriangle
		}

		/// What is drawn at a point.
		public enum Symbol: Sendable, Hashable {
			/// Land too small to have an outline.
			case islet
			/// A danger in the midst of safe water, to stand out from all else.
			case isolatedDanger
			/// The ring around the depth over a danger.
			case dangerRing(isDangerous: Bool)
			case rock(isAlwaysSubmerged: Bool)
			case nonDangerousWreck, dangerousWreck, visibleWreck
			case submergedObstruction, uncoveringObstruction, visibleObstruction
			case foulGround, floatingHazard, groundTackle
			/// Laid over another symbol, to say its position is not sure.
			case uncertainPosition
			case buoy(BuoyShape, Paint)
			case beacon(BeaconShape, Paint)
			/// The mark at the top of a buoy or a beacon.
			case topmark(TopmarkShape, Paint, isAfloat: Bool)
			case daymark(TopmarkShape, Paint)
			/// The flare of a light, raised where it would hide another.
			case light(Ink, isRaised: Bool)
			case floodlight, stripLight, fogSignal, radarBeacon
			case platform, pile, dolphin, bollard
		}

		/// A depth written on the chart.
		public struct Sounding: Sendable, Hashable {
			/// Whole metres, without a sign.
			public var metres: Int
			/// Tenths of a metre, written smaller and lower, or `nil`.
			public var tenths: Int?
			/// Whether it is a height that dries, and is underlined.
			public var isDrying: Bool
			/// Whether it is no more than the mariner needs, and stands out.
			public var isDangerous: Bool
			/// Whether it is in doubt.
			public var isDoubtful: Bool

			/// Creates a sounding.
			/// - Parameters:
			///   - metres: Whole metres, without a sign.
			///   - tenths: Tenths of a metre, or `nil` for none.
			///   - isDrying: Whether it is a height that dries.
			///   - isDangerous: Whether it stands out.
			///   - isDoubtful: Whether it is in doubt.
			public init(
				metres: Int, tenths: Int? = nil, isDrying: Bool = false, isDangerous: Bool = false,
				isDoubtful: Bool = false
			) {
				self.metres = metres
				self.tenths = tenths
				self.isDrying = isDrying
				self.isDangerous = isDangerous
				self.isDoubtful = isDoubtful
			}
		}

		/// A sector of a light, drawn around it.
		public struct LightSector: Sendable, Hashable {
			/// Where it starts, clockwise in degrees from true north, as seen from
			/// the light.
			public var start: Double
			/// Where it ends, always more than ``start``.
			public var end: Double
			/// The colour of the light.
			public var ink: Ink
			/// How far out the arc is, in millimetres.
			public var radius: Double
			/// Whether the light is faint or hidden there.
			public var isObscured: Bool
			/// How long its two limits are, in millimetres, or `nil` for none.
			public var limitLength: Double?

			/// Creates a sector.
			/// - Parameters:
			///   - start: Where it starts, in degrees true from the light.
			///   - end: Where it ends, always more than `start`.
			///   - ink: The colour of the light.
			///   - radius: How far out the arc is, in millimetres.
			///   - isObscured: Whether the light is faint or hidden there.
			///   - limitLength: How long its limits are, or `nil` for none.
			public init(
				start: Double, end: Double, ink: Ink, radius: Double, isObscured: Bool = false,
				limitLength: Double? = nil
			) {
				self.start = start
				self.end = end
				self.ink = ink
				self.radius = radius
				self.isObscured = isObscured
				self.limitLength = limitLength
			}
		}

		/// Where a text goes.
		public enum LabelPlacement: Sendable, Hashable {
			/// Below and to the left, for a name.
			case name
			/// To the right, on a line of its own, for what a light shows.
			case light(line: Int)
		}

		/// One thing to draw.
		public enum Element: Sendable, Hashable {
			/// Fill an area. The first ring is its outline, the others its holes.
			case fill([[Coordinate]], Ink)
			/// Lay a pattern over an area, given as for ``fill(_:_:)``.
			case pattern([[Coordinate]], Pattern)
			/// Draw a line.
			case line([Coordinate], Stroke)
			/// Set a symbol.
			case symbol(Coordinate, Symbol)
			/// Write a depth.
			case sounding(Coordinate, Sounding)
			/// Draw a sector of a light, or the circle around it.
			case lightSector(Coordinate, LightSector)
			/// Write a text beside a position.
			case text(Coordinate, String, LabelPlacement)
		}
	}
#endif
