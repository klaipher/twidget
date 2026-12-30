// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "LiteHTMLLab",
    platforms: [.macOS("26.0")],
    dependencies: [
        .package(name: "twidget", path: "../.."),
    ],
    targets: [
        .executableTarget(
            name: "LiteHTMLLab",
            dependencies: [.product(name: "LiteHTML", package: "twidget"), .product(name: "HTMLScript", package: "twidget"), .product(name: "HTML3D", package: "twidget")],
            path: "Sources/LiteHTMLLab",
            swiftSettings: [.unsafeFlags(["-Ounchecked"])]),
        .executableTarget(
            name: "PresentLab",
            path: "Sources/PresentLab",
            swiftSettings: [.unsafeFlags(["-Ounchecked"])],
            linkerSettings: [.linkedFramework("Metal"), .linkedFramework("QuartzCore")]),
        .executableTarget(
            name: "WebKitLab",
            path: "Sources/WebKitLab",
            swiftSettings: [.unsafeFlags(["-Ounchecked"])],
            linkerSettings: [.linkedFramework("WebKit")]),
    ]
)

// The language features Swift 7 turns on by default, and the warnings that are errors.
for target in package.targets {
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
package.swiftLanguageModes = [.v5]
