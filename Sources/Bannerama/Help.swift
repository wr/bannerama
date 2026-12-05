// Help > Bannerama Help, on the Mac and in the iPad's menu bar: the help page on the web, in place
// of the system's "Help isn't available for Bannerama." The page is site/help/index.html.
import SwiftUI

let helpPage = URL(string: "https://bannerama.wells.ee/help/")!

struct HelpCommand: View {
    @Environment(\.openURL) private var openURL
    var body: some View {
        Button("Bannerama Help") { openURL(helpPage) }
            .keyboardShortcut("?", modifiers: .command)
    }
}
