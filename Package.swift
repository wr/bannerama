// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Bannerama",
    platforms: [.macOS("26.0")],
    dependencies: [
        // Sparkle: the Mac app's updater. It also brings sign_update, which Tools/release.sh uses.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .executableTarget(
            name: "Bannerama",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            swiftSettings: [.swiftLanguageMode(.v5)],
            // so the app finds Sparkle.framework where Tools/bundle.sh puts it, in Contents/Frameworks
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "BanneramaTests", dependencies: ["Bannerama"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
