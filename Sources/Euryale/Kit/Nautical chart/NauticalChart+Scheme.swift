#if !os(watchOS)
	internal import CoreGraphics

	extension NauticalChart {

		/// The light the chart is read in.
		public enum Scheme: String, Sendable, Hashable, CaseIterable {
			/// Bright, for daylight.
			case day
			/// Dimmed, for twilight.
			case dusk
			/// Light on dark and very dim, to spare the eyes at night.
			case night
		}
	}

	extension NauticalChart.Scheme {

		/// Red, green and blue, from 0 to 1.
		typealias Components = (red: Double, green: Double, blue: Double)

		/// The colour for a use. The palette is Euryale's own.
		func components(_ ink: NauticalChart.Ink) -> Components {
			let (day, dusk, night) = Self.palette(ink)
			let value =
				switch self {
				case .day: day
				case .dusk: dusk
				case .night: night
				}
			return (
				Double(value >> 16 & 0xFF) / 255, Double(value >> 8 & 0xFF) / 255,
				Double(value & 0xFF) / 255
			)
		}

		/// The colour of a mark, as the scheme's light has it.
		func components(ofMark color: NauticalChart.MarkColor) -> Components {
			let value: Components =
				switch color {
				case .white: (0.98, 0.98, 0.98)
				case .black: (0.08, 0.08, 0.08)
				case .red: (0.86, 0.16, 0.16)
				case .green: (0.10, 0.62, 0.30)
				case .blue: (0.13, 0.36, 0.80)
				case .yellow, .amber: (0.98, 0.80, 0.10)
				case .gray: (0.55, 0.57, 0.60)
				case .brown: (0.50, 0.33, 0.18)
				case .violet: (0.50, 0.25, 0.72)
				case .orange: (0.96, 0.52, 0.10)
				case .magenta: (0.80, 0.15, 0.62)
				case .pink: (0.96, 0.62, 0.70)
				}
			let dimming =
				switch self {
				case .day: 1.0
				case .dusk: 0.72
				case .night: 0.42
				}
			return (value.red * dimming, value.green * dimming, value.blue * dimming)
		}

		func color(_ ink: NauticalChart.Ink) -> CGColor { Self.color(components(ink)) }
		func color(ofMark mark: NauticalChart.MarkColor) -> CGColor {
			Self.color(components(ofMark: mark))
		}

		private static func color(_ value: Components) -> CGColor {
			CGColor(srgbRed: value.red, green: value.green, blue: value.blue, alpha: 1)
		}

		private static func palette(_ ink: NauticalChart.Ink) -> (day: Int, dusk: Int, night: Int) {
			switch ink {
			case .noData: (0xAAB2B8, 0x6B7278, 0x1B1E21)
			case .intertidal: (0x9CC7A2, 0x567A5E, 0x16251B)
			case .veryShallowWater: (0x7DBAE6, 0x3B6F96, 0x12293C)
			case .mediumShallowWater: (0xA6D2F0, 0x2F5674, 0x0D1E2C)
			case .mediumDeepWater: (0xCFE7F7, 0x223E54, 0x08131C)
			case .deepWater: (0xF1F8FC, 0x182B3A, 0x03070B)
			case .land: (0xEADCB2, 0x7D7354, 0x26221A)
			case .builtUp: (0xC9A873, 0x92794F, 0x332A1C)
			case .coastline: (0x46525A, 0xB9C2C6, 0x59626A)
			case .safetyContour: (0x1C2A44, 0xE3ECF2, 0x7E8C99)
			case .depthContour: (0x7F95A5, 0x7793A6, 0x2E4252)
			case .safeSounding: (0x71828E, 0x8FA6B5, 0x44596A)
			case .dangerousSounding: (0x0A0F14, 0xF4F7F9, 0x93A0AB)
			case .conspicuousGray: (0x57646C, 0xA3ADB3, 0x4A5259)
			case .faintGray: (0x93A0A8, 0x76848C, 0x323A41)
			case .faintMagenta: (0xCF86BE, 0xA3688F, 0x4C2B45)
			case .magenta: (0xBC2E9C, 0xCB5CB1, 0x74306A)
			case .black: (0x0F1418, 0xEEF2F4, 0x8B969E)
			case .isolatedDanger: (0xC2178F, 0xE050B8, 0x97307F)
			case .lightRed: (0xDE2F2F, 0xC83A3A, 0x7A2323)
			case .lightGreen: (0x1FA653, 0x2F9A58, 0x1B5A34)
			case .lightYellow: (0xF0B414, 0xCF9F24, 0x7A6018)
			}
		}
	}
#endif
