public import SwiftUI

// Only the iOS 27.1 SDK declares the reserved-region API. The tvOS, visionOS
// and macCatalyst SDKs are still at 27.0, and the CI runners' Xcode (26.5) is
// older again, so neither `@available` nor a platform check is enough — the
// symbol has to be absent from the source. Swift 6.4 means Xcode 27, the same
// line `ContentBuilderShim` draws; Xcode 27.0 is the one gap, since it is
// 6.4 with a 27.0 SDK, so build this with 27.1. None of the excluded
// platforms runs on a folding screen, so they take the no-op below.
#if compiler(>=6.4) && os(iOS) && !targetEnvironment(macCatalyst)
	import UIKit
#endif

// MARK: - ReservedRegionLayout

/// Where floating content may sit once the regions the system reserves are
/// taken out of the usable area — on a folding iPhone the hinge, elsewhere a
/// camera housing.
///
/// Pure geometry, kept apart from the UIKit query so the rule can be exercised
/// on any platform, including those that have no reserved regions at all.
public enum ReservedRegionLayout {

	/// The smallest translation that moves `content` clear of every region.
	///
	/// Each region offers four ways out — past one of its edges — and the
	/// nearest one that clears *all* of them without leaving `container` wins,
	/// so a capsule between two bands slides past both rather than from one
	/// into the other. Content that cannot clear them at all stays where the
	/// layout put it: a cramped position beats one off the screen.
	///
	/// - Parameters:
	///   - content: The content's frame, before any avoidance.
	///   - regions: The reserved rectangles, margins included.
	///   - container: The area the content must stay inside, usually the window.
	/// - Returns: The translation to apply, zero when nothing is in the way.
	public static func offset(
		for content: CGRect,
		clearing regions: [CGRect],
		within container: CGRect
	) -> CGSize {
		guard regions.contains(where: { $0.intersects(content) }) else { return .zero }
		let room = container.insetBy(dx: -0.5, dy: -0.5)  // rounding tolerance
		return
			regions
			.flatMap { escapes(from: $0, for: content) }
			.filter { move in
				let moved = content.offsetBy(dx: move.width, dy: move.height)
				return room.contains(moved) && !regions.contains { $0.intersects(moved) }
			}
			.min { magnitude($0) < magnitude($1) } ?? .zero
	}

	/// The four translations that put `content` past one region's edges.
	private static func escapes(from region: CGRect, for content: CGRect) -> [CGSize] {
		[
			CGSize(width: region.minX - content.maxX, height: 0),
			CGSize(width: region.maxX - content.minX, height: 0),
			CGSize(width: 0, height: region.minY - content.maxY),
			CGSize(width: 0, height: region.maxY - content.minY),
		]
	}

	private static func magnitude(_ size: CGSize) -> CGFloat { abs(size.width) + abs(size.height) }
}

// MARK: - ReservedDivision

/// A region the system asks a view to divide at, rather than merely avoid —
/// the crease of a folding phone, which runs the whole height or width of the
/// screen and cannot be stepped around.
///
/// Expressed in the coordinates of the view that reported it, so a host can
/// place its own divider on it without knowing anything about the window.
public struct ReservedDivision: Equatable, Sendable {

	/// Whether the division runs top to bottom, so the view divides left from
	/// right. `false` for one running left to right, dividing top from bottom.
	public let isVertical: Bool

	/// The centre of the division along the axis it cuts, in the reporting
	/// view's own coordinates.
	public let midpoint: CGFloat

	/// How thick the division is, margins included. Content should clear it
	/// rather than sit under it.
	public let thickness: CGFloat

	/// Creates a division.
	/// - Parameters:
	///   - isVertical: Whether it runs top to bottom.
	///   - midpoint: Its centre, in the view's coordinates.
	///   - thickness: Its thickness, margins included.
	public init(isVertical: Bool, midpoint: CGFloat, thickness: CGFloat) {
		self.isVertical = isVertical
		self.midpoint = midpoint
		self.thickness = thickness
	}
}

extension ReservedRegionLayout {

	/// The division a view of `size` should split at, if one crosses it.
	///
	/// Pure geometry, so the rule can be exercised on any platform. A region
	/// counts only when its centre falls inside the view with room on both
	/// sides: one grazing an edge divides nothing, and splitting there would
	/// leave an empty half.
	///
	/// - Parameters:
	///   - size: The view's size.
	///   - regions: The division regions, in the view's own coordinates.
	/// - Returns: The division to split at, or `nil` when none crosses.
	public static func division(crossing size: CGSize, among regions: [CGRect]) -> ReservedDivision? {
		regions
			.lazy
			.compactMap { region -> ReservedDivision? in
				let vertical = region.height >= region.width
				let midpoint = vertical ? region.midX : region.midY
				let thickness = vertical ? region.width : region.height
				let span = vertical ? size.width : size.height
				// Room for both halves outside the division itself.
				let margin = thickness / 2
				guard midpoint > margin, midpoint < span - margin else { return nil }
				return ReservedDivision(
					isVertical: vertical, midpoint: midpoint, thickness: thickness)
			}
			.first
	}
}

// MARK: - View.clearingReservedRegions

extension View {

	/// Moves this content aside when the system reserves the part of the screen
	/// it would otherwise cover.
	///
	/// Meant for content the app floats over its own canvas — a map's control
	/// capsule, a read-out pill — which no safe area describes. Content placed
	/// in a navigation, tab or window toolbar needs none of this: the system
	/// lays those out itself.
	///
	/// A no-op before iOS 27.1, and on the platforms and toolchains whose SDK
	/// does not yet declare the API.
	public func clearingReservedRegions() -> some View {
		#if compiler(>=6.4) && os(iOS) && !targetEnvironment(macCatalyst)
			modifier(ClearingReservedRegions())
		#else
			self
		#endif
	}

	/// Reports the division the system asks this view to split at — a folding
	/// phone's crease — in the view's own coordinates.
	///
	/// Unlike ``clearingReservedRegions()``, which slides floating content out
	/// of the way, this is for a layout that means to *use* the division: a
	/// view showing two things side by side puts the join on the crease, so the
	/// hardware boundary and the design's boundary are the same line.
	///
	/// Calls back with `nil` where there is no division, and never calls back
	/// at all before iOS 27.1 or on a platform whose SDK lacks the API — a host
	/// should therefore fall back to its own arrangement, not wait for this.
	///
	/// - Parameter handler: Receives the division whenever it changes.
	public func onReservedDivision(
		_ handler: @escaping (ReservedDivision?) -> Void
	) -> some View {
		#if compiler(>=6.4) && os(iOS) && !targetEnvironment(macCatalyst)
			background { ReservedDivisionReader(report: handler) }
		#else
			self
		#endif
	}
}

#if compiler(>=6.4) && os(iOS) && !targetEnvironment(macCatalyst)

	/// What the window currently reserves, in its own coordinates.
	private struct ReservedRegionReport: Equatable {
		var window: CGRect = .zero
		var regions: [CGRect] = []
	}

	private struct ClearingReservedRegions: ViewModifier {

		/// The slot the layout gave this content, which the offset never moves —
		/// the wrapper below is measured, not the content inside it, so the
		/// measurement cannot chase its own correction.
		@State private var slot: CGRect = .zero
		@State private var report = ReservedRegionReport()

		func body(content: Content) -> some View {
			ZStack {
				content.offset(clearance)
			}
			.background {
				GeometryReader { proxy in
					Color.clear
						.onChange(of: proxy.frame(in: .global), initial: true) { _, frame in
							slot = frame
						}
						.background { reader }
				}
			}
		}

		private var clearance: CGSize {
			ReservedRegionLayout.offset(for: slot, clearing: report.regions, within: report.window)
		}

		@ViewBuilder private var reader: some View {
			if #available(iOS 27.1, *) {
				ReservedRegionReader { report = $0 }
			}
		}
	}

	/// Reports the window's active occlusion regions, in window coordinates —
	/// the window rather than this view, so the regions are measured against the
	/// whole display however small the content is.
	@available(iOS 27.1, *)
	private struct ReservedRegionReader: UIViewRepresentable {

		let report: (ReservedRegionReport) -> Void

		func makeUIView(context: Context) -> ReportingView {
			let view = ReportingView()
			view.report = report
			return view
		}

		func updateUIView(_ view: ReportingView, context: Context) { view.report = report }

		final class ReportingView: UIView {

			var report: ((ReservedRegionReport) -> Void)?
			private var last = ReservedRegionReport()

			override func layoutSubviews() {
				super.layoutSubviews()
				send()
			}

			override func didMoveToWindow() {
				super.didMoveToWindow()
				send()
			}

			private func send() {
				guard let window else { return }
				let found = ReservedRegionReport(
					window: window.bounds,
					regions: window.reservedRegions(kind: .occlusion).map(\.frame)
				)
				guard found != last else { return }
				last = found
				// Out of the layout pass: the report drives SwiftUI state.
				let report = report
				Task { @MainActor in report?(found) }
			}
		}
	}

	// MARK: - ReservedDivisionReader

	/// Reports the divisions crossing this view, in **its own** coordinates.
	///
	/// The window is asked, not this view: `reservedRegions(kind:)` answers in
	/// the receiver's coordinate space, and a descendant asked about itself
	/// does not report a division that cuts the whole display. The window's
	/// answer is converted here, so the host reads coordinates it can lay out
	/// in directly.
	@available(iOS 27.1, *)
	private struct DivisionReader: UIViewRepresentable {

		let report: (ReservedDivision?) -> Void

		func makeUIView(context: Context) -> ReportingView {
			let view = ReportingView()
			view.report = report
			return view
		}

		func updateUIView(_ view: ReportingView, context: Context) { view.report = report }

		final class ReportingView: UIView {

			var report: ((ReservedDivision?) -> Void)?
			private var last: ReservedDivision??

			override func layoutSubviews() {
				super.layoutSubviews()
				send()
			}

			override func didMoveToWindow() {
				super.didMoveToWindow()
				send()
			}

			private func send() {
				guard let window else { return }
				// Ask the WINDOW, as the occlusion reader does: a division cuts
				// the whole display, and a descendant asked about itself does
				// not report it. Then bring the answer back into our own space,
				// which is what the host lays out in.
				let regions = window.reservedRegions(kind: .division)
					.map { convert($0.frame, from: window) }
				let found = ReservedRegionLayout.division(crossing: bounds.size, among: regions)
				guard last != found else { return }
				last = found
				// Out of the layout pass: the report drives SwiftUI state.
				let report = report
				Task { @MainActor in report?(found) }
			}
		}
	}

	/// Wraps ``DivisionReader`` so hosts need no availability check: before
	/// 27.1 this draws nothing and reports nothing.
	private struct ReservedDivisionReader: View {

		let report: (ReservedDivision?) -> Void

		var body: some View {
			if #available(iOS 27.1, *) {
				DivisionReader(report: report)
			}
		}
	}

#endif
