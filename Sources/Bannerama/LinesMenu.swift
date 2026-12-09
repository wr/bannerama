// The menu for a banner's two lines: how they share the height, and where the shorter one sits.
// Shared by the Mac app and the iPhone and iPad app.
import SwiftUI

/// A small drawing of a split: two bars, each as tall as its line. `px` is its height in pixels.
func renderSplit(_ split: LineSplit, px: Int) -> CGImage {
    let w = px * 5 / 4
    let ctx = makeContext(width: w, height: px)
    let gap = CGFloat(px) / 9, room = CGFloat(px) - gap
    let first = (room * split.share).rounded()
    ctx.setFillColor(gray: 0, alpha: 1)
    for bar in [CGRect(x: 0, y: 0, width: CGFloat(w), height: first),
                CGRect(x: 0, y: first + gap, width: CGFloat(w), height: room - first)] {
        let r = min(bar.height / 2, CGFloat(px) / 9)
        ctx.addPath(CGPath(roundedRect: bar, cornerWidth: r, cornerHeight: r, transform: nil))
    }
    ctx.fillPath()
    return ctx.makeImage()!
}

struct LinesMenu: View {
    @Binding var banner: Banner
    /// A split was chosen: the place to start the second line if there is none yet.
    var chose: () -> Void = {}

    @MainActor func icon(_ split: LineSplit) -> Image {
        cached("split \(split.rawValue)") { renderSplit(split, px: 28) }.renderingMode(.template)
    }

    var body: some View {
        Menu {
            Picker("Two Lines", selection: Binding(get: { banner.split }, set: { banner.split = $0; chose() })) {
                ForEach(LineSplit.allCases, id: \.self) { s in
                    Label { Text(s.name) } icon: { icon(s) }.tag(s)
                }
            }
            .pickerStyle(.inline)
            Picker("Shorter Line", selection: $banner.align) {
                Label("Left", systemImage: "text.alignleft").tag(LineAlign.left)
                Label("Center", systemImage: "text.aligncenter").tag(LineAlign.center)
                Label("Right", systemImage: "text.alignright").tag(LineAlign.right)
            }
            .pickerStyle(.inline)
        } label: {
            icon(banner.split)
                #if os(iOS)
                .frame(width: 44, height: 44).contentShape(Rectangle())
                #endif
        }
        #if os(iOS)
        .padding(.horizontal, -8).padding(.vertical, -6)         // a fingertip's room, in a 28 by 32 space
        #endif
        .help("Two lines: how they share the height. Press Return to start the second line.")
        .accessibilityLabel("Two Lines")
        .accessibilityValue(banner.split.name)
    }
}
