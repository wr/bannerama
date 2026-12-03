// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Bannerama",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(name: "Bannerama", swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
