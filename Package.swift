// swift-tools-version: 6.1

import Foundation
import PackageDescription

var swiftSettings: [SwiftSetting] = [
	.enableUpcomingFeature("InternalImportsByDefault"),
	.enableUpcomingFeature("ExistentialAny"),
	// The `#Playground` examples are for development. Without this they ship
	// in the archive, and with them `libPlaygrounds.dylib` — whose visionOS
	// slice Apple floors at the current SDK, so the linker warns on any lower
	// deployment target.
	.define("NO_PLAYGROUND_EXAMPLES", .when(configuration: .release)),
]
if ProcessInfo.processInfo.environment["RUNNER"] == "VSCode" {
	swiftSettings.append(.define("VSCode"))
} else if ProcessInfo.processInfo.environment["XCODE_VERSION_ACTUAL"] != nil {
	swiftSettings.append(.define("Xcode"))
}

#if canImport(XcodeProject)
	let isXcode = true
#else
	let isXcode = false
#endif

var prods: [Product] = [
	.library(
		name: "Euryale",
		targets: ["Euryale"]
	)
]

var deps: [Package.Dependency] = [
	.package(
		// Aligned with Stheno, which requires swift-log 1.13.0+.
		url: "https://github.com/apple/swift-log",
		from: "1.13.0"
	),
	.package(
		// Upper bound excludes 1.19.0+ : those releases ship a Swift
		// Testing attachment path that calls `Attachment.record(image, …)`
		// where `image` is a `UIImage`/`NSImage`, which does not conform to
		// `AttachableAsImage` under Swift 6.3.  Compilation fails with
		// "Static method 'record(_:named:as:sourceLocation:)' requires that
		// 'UIImage' conform to 'AttachableAsImage'".  Re-evaluate once a
		// fixed 1.19.x or 1.20.x is released upstream.
		url: "https://github.com/pointfreeco/swift-snapshot-testing",
		"1.18.0"..<"1.19.0"
	),
	.package(
		// 0.10.5 or later: SwiftUI changed how it stores accessibility
		// modifiers in OS 27, and only that release reads them back. On 0.10.3
		// every `find(viewWithAccessibilityIdentifier:)` silently found
		// nothing, failing the whole identifier suite against sound code.
		// Pinned to a fork, and to one commit of it rather than its branch:
		// 0.10.5 declares GlassEffect without making it unavailable on
		// visionOS, so the module does not compile for xrOS and the visionOS
		// tests are cancelled before they run. The fix is nalexn/ViewInspector
		// #448, open since October. Go back to the upstream release the day it
		// lands — a pinned commit cannot be rewritten under us, but a fork
		// belonging to someone else can still disappear.
		url: "https://github.com/nikolay-dementiev/ViewInspector",
		revision: "a1a713046f3855c1bfe3b3eede2f1660cfd65e4c"
	),
	.package(
		// Markdown rendering for the in-app help browser (HelpKit).
		url: "https://github.com/gonzalezreal/swift-markdown-ui",
		from: "2.4.0"
	),
]

let packageDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let siblingsRoot = packageDirectory.deletingLastPathComponent()
let localSthenoPath = siblingsRoot.appendingPathComponent("Stheno").path
// Use the sibling working copy only during local development — never when Euryale
// is itself a checked-out dependency (its parent directory is SwiftPM's
// `checkouts/`). In that case a sibling `Stheno` checkout would otherwise be
// referenced by path and clash with a URL-based `Stheno` declared by the
// consuming package ("conflicting identity for stheno").
if siblingsRoot.lastPathComponent != "checkouts",
	FileManager.default.fileExists(atPath: localSthenoPath)
{
	// Local development: use the sibling working copy of Stheno.
	deps.append(.package(path: localSthenoPath))
} else {
	// CI / fresh clone: resolve from GitHub.
	deps.append(
		.package(
			url: "https://github.com/auvents-brave/Stheno",
			branch: "main",
		)
	)
}

var targs: [Target] = [
	.target(
		name: "Euryale",
		dependencies: [
			.product(name: "Logging", package: "swift-log"),
			.product(name: "Stheno", package: "stheno"),
			// Markdown rendering for the in-app help browser (HelpKit folder).
			// Platform-conditional, matching HelpBrowser's own gate: keeps
			// MarkdownUI's dependency tree (swift-cmark declares a watchOS 8
			// floor, below Xcode's supported minimum) out of the watch build.
			.product(
				name: "MarkdownUI",
				package: "swift-markdown-ui",
				condition: .when(platforms: [.iOS, .macOS, .visionOS, .macCatalyst])
			),
		],
		path: "Sources/Euryale",
		resources: [
			.process("Resources")
		],
		swiftSettings: swiftSettings
	)
]

targs.append(
	.testTarget(
		name: "EuryaleTests",
		dependencies: [
			"Euryale",
			.product(name: "SnapshotTesting", package: "swift-snapshot-testing"),
			.product(name: "ViewInspector", package: "ViewInspector"),
		],
		resources: [.process("Resources")],
		swiftSettings: swiftSettings
	)
)

let package = Package(
	name: "Euryale",
	defaultLocalization: "en",
	platforms: [
		.macOS(.v14),
		.macCatalyst(.v17),
		.iOS(.v17),
		.tvOS(.v17),
		.watchOS(.v11),
		.visionOS(.v1),
	],

	products: prods,

	dependencies: deps,

	targets: targs,

	swiftLanguageModes: [.v6],
)
