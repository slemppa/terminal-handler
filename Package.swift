// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TerminalHandler",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "THCore"),
        // Mak8r-brändin tokenit ja fontit (kopio mak8r-brand-paketista).
        .target(name: "Mak8rBrand"),
        .executableTarget(name: "th-hook", dependencies: ["THCore"]),
        .executableTarget(
            name: "TerminalHandler",
            dependencies: ["THCore", "Mak8rBrand"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "THCoreTests", dependencies: ["THCore"]),
    ]
)
