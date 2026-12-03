// The Mac app's updater: Sparkle, which reads the list of releases (the appcast) that
// Tools/release.sh publishes and offers to install a newer one. Not part of the iPhone and iPad app.
import SwiftUI
import Sparkle

@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    @Published private(set) var canCheck = false
    private let controller: SPUStandardUpdaterController?

    /// Only a release build knows where the appcast is: Tools/release.sh has Tools/bundle.sh write
    /// SUFeedURL into Info.plist. `swift run` and a plain Tools/bundle.sh build have no updater, so
    /// a build made here is never offered the released app in its place.
    var isAvailable: Bool { controller != nil }

    private init() {
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else {
            controller = nil
            return
        }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        controller.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
    }

    func check() { controller?.checkForUpdates(nil) }
}

/// "Check for Updates…" in the Bannerama menu.
struct CheckForUpdatesCommand: View {
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        if updater.isAvailable {
            Button("Check for Updates…") { updater.check() }
                .disabled(!updater.canCheck)
        }
    }
}
