// swift-tools-version: 6.0
import Foundation
import PackageDescription

// BANNERAMA_APPSTORE=1 builds the app for the Mac App Store: without Sparkle, because the store
// updates the app itself and does not allow an app to carry its own updater. Tools/bundle.sh
// sets it. The code sees it as the APPSTORE flag.
let appStore = ProcessInfo.processInfo.environment["BANNERAMA_APPSTORE"] == "1"

let package = Package(
    name: "Bannerama",
    platforms: [.macOS("26.0")],
    dependencies: [
        // Sparkle: the Mac app's updater. It also brings sign_update, which Tools/release.sh uses.
        // It stays listed in an App Store build, so that Package.resolved does not change, but
        // the app is not linked with it.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .executableTarget(
            name: "Bannerama",
            dependencies: appStore ? [] : [.product(name: "Sparkle", package: "Sparkle")],
            swiftSettings: [.swiftLanguageMode(.v5)] + (appStore ? [.define("APPSTORE")] : []),
            // so the app finds Sparkle.framework where Tools/bundle.sh puts it, in Contents/Frameworks
            linkerSettings: appStore ? [] : [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "BanneramaTests", dependencies: ["Bannerama"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
