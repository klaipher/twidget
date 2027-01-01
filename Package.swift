// swift-tools-version:6.2

import Foundation
import PackageDescription

let hardenedCFlags: [String] = ["-ftrivial-auto-var-init=zero", "-fstack-protector-strong", "-ftyped-memory-operations"]
let hardenedCxxFlags: [String] = hardenedCFlags + ["-ftyped-cxx-new-delete", "-ftyped-cxx-delete"]
let hardenedCSettings: [CSetting] = [.unsafeFlags(hardenedCFlags)]
// Xcode defines the macro itself in Debug; undefining it first keeps ours from being a redefinition.
func libcxxHardening(_ mode: String, _ condition: BuildSettingCondition? = nil) -> CXXSetting {
    .unsafeFlags(["-U_LIBCPP_HARDENING_MODE", "-D_LIBCPP_HARDENING_MODE=_LIBCPP_HARDENING_MODE_" + mode], condition)
}
// TwidgetLitehtml and LiteHTML parse other people's markup: libc++'s extensive checks.
let hardenedCxxSettings: [CXXSetting] = [libcxxHardening("EXTENSIVE"), .unsafeFlags(hardenedCxxFlags)]

let widgetSandboxSource = ProcessInfo.processInfo.environment["TWIDGET_WIDGET_SANDBOX"] ?? "../widget-sandbox"
let widgetSandboxBranch = ProcessInfo.processInfo.environment["TWIDGET_WIDGET_SANDBOX_BRANCH"] ?? "main"
let widgetSandbox: Package.Dependency
let widgetSandboxName: String
if widgetSandboxSource.contains("://") || widgetSandboxSource.hasPrefix("git@") {
    widgetSandbox = .package(url: widgetSandboxSource, branch: widgetSandboxBranch)
    let name = (widgetSandboxSource as NSString).lastPathComponent
    widgetSandboxName = (name.hasSuffix(".git") ? String(name.dropLast(4)) : name).lowercased()
} else {
    widgetSandboxName = "WidgetSandbox"
    widgetSandbox = .package(name: widgetSandboxName, path: widgetSandboxSource)
}
let widgetProtocol: Target.Dependency = .product(name: "WidgetSandboxProtocol", package: widgetSandboxName)
let usesHTML5Parser = ProcessInfo.processInfo.environment["TWIDGET_HTML_PARSER"] != "gumbo"
let litehtmlDependencies: [Target.Dependency] = usesHTML5Parser ? ["LiteHTMLParser"] : []
let litehtmlExclude: [String] = usesHTML5Parser ? ["LICENSE", "src/gumbo"] : ["LICENSE", "src/gumbo/LICENSE"]
let litehtmlSources: [String] = usesHTML5Parser ? ["src", "html5/compat"] : ["src"]
let optimizesDebug = !#filePath.contains("/checkouts/") && ProcessInfo.processInfo.environment["TWIDGET_DEBUG_UNOPTIMIZED"] == nil


let package = Package(
    name: "twidget",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "LiteHTML", targets: ["LiteHTML"]),
        .library(name: "TwidgetAssets", targets: ["TwidgetAssets"]),
        .library(name: "TwidgetIcons", targets: ["TwidgetIcons"]),
        .library(name: "HTMLScript", targets: ["HTMLScript"]),
        .library(name: "HTMLSandbox", targets: ["HTMLSandbox"]),
        .library(name: "HTML3D", targets: ["HTML3D"]),
        .library(name: "Twidget3D", targets: ["Twidget3D"]),
        .library(name: "Twidget3DSandbox", targets: ["Twidget3DSandbox"]),
        .library(name: "TwidgetRenderer", targets: ["TwidgetRenderer"]),
    ],
    dependencies: [widgetSandbox],
    targets: [
        .target(
            name: "TwidgetAssets",
            path: "apple/Sources/TwidgetAssets",
            exclude: ["icons", "icons.json", "twa_icon_data.inc"],
            sources: ["twa_icons.cpp"],
            publicHeadersPath: "include"),
        .target(
            name: "TwidgetIcons",
            dependencies: ["TwidgetAssets"],
            path: "apple/Sources/TwidgetIcons"),
        // The litehtml fork both renderers share. Its headers are C++ and reach LiteHTML through header search
        // paths: a public headers folder would make SwiftPM wrap them in a Clang module, so it names none.
        .target(
            name: "TwidgetLitehtml",
            dependencies: litehtmlDependencies,
            path: "litehtml",
            exclude: litehtmlExclude,
            sources: litehtmlSources,
            publicHeadersPath: "no-public-headers",
            cSettings: [
                .headerSearchPath("include"),
                .headerSearchPath("include/litehtml"),
                .headerSearchPath("src"),
                .headerSearchPath("gumbo-include"),
            ],
            cxxSettings: [
                .headerSearchPath("include"),
                .headerSearchPath("include/litehtml"),
                .headerSearchPath("src"),
                .headerSearchPath("gumbo-include"),
            ],
            linkerSettings: [.linkedFramework("CoreFoundation")]),
        .target(
            name: "LiteHTML",
            dependencies: ["TwidgetAssets", "TwidgetLitehtml"],
            path: "apple/Sources/LiteHTML",
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("../../../litehtml/include"),
                .headerSearchPath("../../../litehtml/include/litehtml"),
                .headerSearchPath("../../../litehtml/src"),
                .headerSearchPath("../../../litehtml/gumbo-include"),
                .headerSearchPath("core"),
            ],
            cxxSettings: [
                .headerSearchPath("../../../litehtml/include"),
                .headerSearchPath("../../../litehtml/include/litehtml"),
                .headerSearchPath("../../../litehtml/src"),
                .headerSearchPath("../../../litehtml/gumbo-include"),
                .headerSearchPath("core"),
            ],
            linkerSettings: [
                .linkedFramework("Cocoa"),
                .linkedFramework("CoreText"),
                .linkedFramework("ImageIO"),
                .linkedFramework("Metal"),
                .linkedFramework("IOSurface"),
                .linkedFramework("CoreImage"),
                .linkedLibrary("z"),
            ]),
        .target(
            name: "HTMLSandbox",
            path: "apple/Sources/HTMLSandbox"),
        .target(
            name: "TwidgetFrameClock",
            path: "apple/Sources/TwidgetFrameClock",
            linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("QuartzCore")]),
        .target(
            name: "HTMLScript",
            dependencies: ["HTMLSandbox", "TwidgetFrameClock"],
            path: "apple/Sources/HTMLScript",
            linkerSettings: [.linkedFramework("JavaScriptCore"), .linkedFramework("QuartzCore")]),
        .target(
            name: "Twidget3D",
            path: "apple/Sources/Twidget3D",
            resources: [.copy("Resources/three.js"), .copy("Resources/twidget3d.js")],
            linkerSettings: [.linkedFramework("Metal"), .linkedFramework("QuartzCore")]),
        .target(
            name: "HTML3D",
            dependencies: ["HTMLScript", "Twidget3D"],
            path: "apple/Sources/HTML3D",
            linkerSettings: [.linkedFramework("JavaScriptCore")]),
        .target(
            name: "Twidget3DSandbox",
            dependencies: ["Twidget3D", .product(name: "WidgetSandbox", package: widgetSandboxName), widgetProtocol],
            path: "apple/Sources/Twidget3DSandbox"),
        .target(
            name: "TwidgetRenderer",
            dependencies: ["LiteHTML", "TwidgetFrameClock", widgetProtocol, .product(name: "WidgetSandbox", package: widgetSandboxName)],
            path: "apple/Sources/TwidgetRenderer"),
        .testTarget(
            name: "TwidgetRendererTests",
            dependencies: ["TwidgetRenderer", widgetProtocol, .product(name: "WidgetSandbox", package: widgetSandboxName), "HTMLScript", "HTMLSandbox", "LiteHTML", "TwidgetFrameClock"],
            path: "apple/Tests/TwidgetRendererTests"),
        .testTarget(
            name: "Twidget3DSandboxTests",
            dependencies: ["Twidget3DSandbox", "Twidget3D", "TwidgetRenderer", .product(name: "WidgetSandbox", package: widgetSandboxName), .product(name: "WidgetSandboxQuickJS", package: widgetSandboxName), widgetProtocol],
            path: "apple/Tests/Twidget3DSandboxTests"),
        .testTarget(
            name: "TwidgetIconsTests",
            dependencies: ["TwidgetIcons"],
            path: "apple/Tests/TwidgetIconsTests"),
        .testTarget(
            name: "Twidget3DTests",
            dependencies: ["Twidget3D"],
            path: "apple/Tests/Twidget3DTests"),
        .testTarget(
            name: "LiteHTMLTests",
            dependencies: ["LiteHTML", "TwidgetAssets"],
            path: "apple/Tests/LiteHTMLTests",
            cxxSettings: [
                .headerSearchPath("../../../litehtml/include"),
                .headerSearchPath("../../../litehtml/include/litehtml"),
                .headerSearchPath("../../Sources/LiteHTML/core"),
                .headerSearchPath("../../Sources/LiteHTML/include"),
            ],
            linkerSettings: [.linkedFramework("XCTest"), .linkedFramework("QuartzCore")]),
    ],
    cxxLanguageStandard: .gnucxx17
)

// html5ever (Rust, litehtml/html5) in place of gumbo unless TWIDGET_HTML_PARSER=gumbo; its xcframework
// is built by litehtml/html5/build-xcframework.sh, not committed.
if usesHTML5Parser {
    package.targets.append(.binaryTarget(name: "LiteHTMLParser", path: "litehtml/html5/LiteHTMLParser.xcframework"))
}

for target in package.targets where target.name == "TwidgetLitehtml" || target.name == "LiteHTML" {
    target.cSettings = (target.cSettings ?? []) + hardenedCSettings
    target.cxxSettings = (target.cxxSettings ?? []) + hardenedCxxSettings
}

// The Swift targets build as Swift 6 with strict memory safety as an error; the tests stay on Swift 5.
for target in package.targets where target.type == .regular && ["HTMLSandbox", "TwidgetFrameClock", "HTMLScript", "TwidgetIcons", "Twidget3D", "HTML3D", "Twidget3DSandbox", "TwidgetRenderer"].contains(target.name) {
    target.swiftSettings = (target.swiftSettings ?? []) + [
        .swiftLanguageMode(.v6),
        .strictMemorySafety(),
        .treatWarning("StrictMemorySafety", as: .error),
    ]
}
package.swiftLanguageModes = [.v5]

// The language features Swift 7 turns on by default, and the warnings that are errors, tests included.
for target in package.targets where ["HTMLSandbox", "TwidgetFrameClock", "HTMLScript", "TwidgetIcons", "Twidget3D", "HTML3D", "Twidget3DSandbox", "TwidgetRenderer"].contains(target.name) || target.type == .test {
    var settings = target.swiftSettings ?? []
    settings += [
        "ExistentialAny", "InternalImportsByDefault", "MemberImportVisibility", "NonisolatedNonsendingByDefault",
        "InferIsolatedConformances", "ImmutableWeakCaptures",
    ].map { .enableUpcomingFeature($0) }
    // A new use of one of these is an error. A deprecated call that stays says why at its declaration (@diagnose).
    settings += [
        "DeprecatedDeclaration", "ExistentialAny", "ImplicitStrongCapture", "NoUsage", "SendableClosureCaptures",
        "UnnecessaryEffectMarker", "VariableNeverMutated",
    ].map { .treatWarning($0, as: .error) }
    target.swiftSettings = settings
}

// C, C++ and Objective-C: a deprecated call is an error; one that stays says why, in a pragma around it.
for target in package.targets where ["TwidgetAssets", "TwidgetLitehtml", "LiteHTML", "LiteHTMLTests"].contains(target.name) {
    target.cSettings = (target.cSettings ?? []) + [.unsafeFlags(["-Werror=deprecated-declarations"])]
    target.cxxSettings = (target.cxxSettings ?? []) + [.unsafeFlags(["-Werror=deprecated-declarations"])]
}

if optimizesDebug {
    for target in package.targets where target.type == .regular {
        target.cSettings = (target.cSettings ?? []) + [.unsafeFlags(["-O3"])]
        target.cxxSettings = (target.cxxSettings ?? []) + [.unsafeFlags(["-O3"]), libcxxHardening(["TwidgetLitehtml", "LiteHTML"].contains(target.name) ? "EXTENSIVE" : "FAST", .when(configuration: .debug))]
        target.swiftSettings = (target.swiftSettings ?? []) + [.unsafeFlags(["-O"], .when(configuration: .debug))]
    }
}
