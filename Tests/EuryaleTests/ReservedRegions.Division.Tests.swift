import Foundation
import Testing

@testable import Euryale

/// Choosing the crease a view should divide at, from what the system reports.
@Suite("Reserved division")
struct ReservedDivisionTests {

	private let view = CGSize(width: 1_000, height: 900)

	@Test func `a vertical band through the middle divides left from right`() {
		let crease = ReservedRegionLayout.division(
			crossing: view, among: [CGRect(x: 494, y: 0, width: 12, height: 900)])
		#expect(crease?.isVertical == true)
		#expect(crease?.midpoint == 500)
		#expect(crease?.thickness == 12)
	}

	@Test func `a horizontal band divides top from bottom`() {
		// Taller than wide decides the axis, so a band lying across the screen
		// reports itself as the horizontal one it is.
		let crease = ReservedRegionLayout.division(
			crossing: view, among: [CGRect(x: 0, y: 440, width: 1_000, height: 20)])
		#expect(crease?.isVertical == false)
		#expect(crease?.midpoint == 450)
		#expect(crease?.thickness == 20)
	}

	@Test func `a band at the edge divides nothing`() {
		// Splitting there would leave an empty half, so it is no division at
		// all — the host falls back to its own arrangement.
		for x in [-6.0, 0.0, 994.0, 1_200.0] as [CGFloat] {
			let region = CGRect(x: x, y: 0, width: 12, height: 900)
			#expect(
				ReservedRegionLayout.division(crossing: view, among: [region]) == nil,
				"a band at x \(x) was taken for a division")
		}
	}

	@Test func `no regions, no division`() {
		#expect(ReservedRegionLayout.division(crossing: view, among: []) == nil)
	}

	@Test func `the first usable band wins over an unusable one`() {
		let edge = CGRect(x: 0, y: 0, width: 12, height: 900)
		let real = CGRect(x: 594, y: 0, width: 12, height: 900)
		let crease = ReservedRegionLayout.division(crossing: view, among: [edge, real])
		#expect(crease?.midpoint == 600)
	}
}
