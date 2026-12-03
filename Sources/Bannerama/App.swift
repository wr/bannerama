// Proof of concept: type a line straight onto fanfold paper, click an end for a picture, print it
// from the panel in the window.
import SwiftUI
import AppKit

let env = ProcessInfo.processInfo.environment

@main
struct BanneramaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        WindowGroup {
            ContentView().frame(minWidth: 980, minHeight: 560)
        }
        .defaultSize(width: 1280, height: 620)
        .windowToolbarStyle(.unified)
        .commands { CommandGroup(replacing: .newItem) { } }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular)          // run from `swift run`, with no app bundle
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.windows.first { $0.isVisible }?.makeKeyAndOrderFront(nil)
        }
        if let path = env["BANNERAMA_FONTS"] {       // every font on one sheet, to check they read
            writeFontSheet(to: URL(fileURLWithPath: path), text: env["BANNERAMA_TEXT"] ?? "Happy Birthday!")
            exit(0)
        }
        if let path = env["BANNERAMA_FILLS"] {       // every pattern fill in a few fonts
            let banners = Art.tileNames.flatMap { t in ["Georgia-Bold", "Helvetica-Bold", "Monaco"].map {
                Banner(text: "Happy Birthday!", font: $0, fill: .tile(t), trim: .none, left: nil, right: nil) } }
            writeSheet(banners.map { ($0.fill.name, Layout($0)) }, to: URL(fileURLWithPath: path))
            exit(0)
        }
        if env["BANNERAMA_PRINTCHECK"] != nil {      // which printer and paper Print would choose
            print("queues=\(longPagePrinters(points: 5544)) names=\(NSPrinter.printerNames)")
            for name in NSPrinter.printerNames { print("\(name): \(printPlan(for: name, layout: Layout(Banner())))") }
            exit(0)
        }
        if let path = env["BANNERAMA_PDF"] {         // for checking the print pages without a panel
            printBanner(Banner(mono: env["BANNERAMA_MONO"] != nil), printer: env["BANNERAMA_PRINTER"], savingTo: URL(fileURLWithPath: path))
            if env["BANNERAMA_PRINTER"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { exit(0) } }
        }
        if env["BANNERAMA_DEBUG"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                for w in NSApp.windows where w.isVisible { print("WINDOW \(w.windowNumber)"); fflush(stdout) }
            }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

// MARK: pictures of things, cached

@MainActor var sampleCache: [String: NSImage] = [:]
@MainActor func cached(_ key: String, _ make: () -> CGImage) -> NSImage {
    if let i = sampleCache[key] { return i }
    let cg = make()
    let i = NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
    sampleCache[key] = i
    return i
}

struct Tile: View {
    let image: NSImage?
    let label: String
    let selected: Bool
    var size: CGFloat = 44
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Group {
                if let image { Image(nsImage: image).resizable().interpolation(.none) }
                else { Image(systemName: "nosign").font(.system(size: size * 0.4)).foregroundStyle(.secondary) }
            }
            .frame(width: size, height: size)
            .background(Color(cgColor: Ink.paper))
            .clipShape(RoundedRectangle(cornerRadius: min(9, size * 0.24), style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: min(9, size * 0.24), style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.14), lineWidth: selected ? 2.5 : 1))
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: the window

struct ContentView: View {
    @State private var banner = { var b = Banner(mono: env["BANNERAMA_MONO"] != nil); if let t = env["BANNERAMA_TEXT"] { b.text = t }; return b }()
    @State private var paper: NSImage?
    @State private var layout = Layout(Banner())
    @State private var shape = PaperShape.fanfold(Layout(Banner()))   // the paper in the chosen printer
    @State private var facts = (paper: "", size: "")
    @State private var scale: CGFloat = 0               // points to the inch; 0 until the window is measured
    @State private var origin = CGPoint.zero            // where the banner's top-left corner sits in the canvas
    @State private var viewSize = CGSize.zero
    @State private var scrolling = env["BANNERAMA_SCROLL"] != nil
    @State private var caret = (env["BANNERAMA_TEXT"] ?? Banner().text).count   // typing goes in before this character
    @State private var anchor: Int? = env["BANNERAMA_SELECT"].flatMap { Int($0) }   // the other end of the selection, if any
    @State private var typing = false                   // the paper has the keyboard
    @State private var printerName: String? = env["BANNERAMA_PRINTER"]             // the printer chosen in the print panel
    @State private var showPrint = env["BANNERAMA_PRINTPANEL"] != nil
    @State private var copies = 1
    @State private var autoMono = false                 // black and white was switched on by a printer with no colour

    var body: some View {
        ZStack {
            if scrolling, let paper {
                Marquee(image: paper) { scrolling = false }
                    .transition(.opacity)
            } else {
                PaperView(image: paper, layout: layout, paper: shape, text: banner.text, left: $banner.left, right: $banner.right,
                          scale: scale, origin: origin, viewSize: $viewSize, caret: $caret, anchor: $anchor, typing: $typing,
                          fit: { fit() }, zoom: zoom, pan: pan, insert: insert, command: command)
                    .overlay(alignment: .bottom) { bar.padding(.bottom, 18) }
                    .overlay(alignment: .topTrailing) {
                        if showPrint {
                            PrintPanel(banner: banner, layout: layout, printer: $printerName, copies: $copies) {
                                withAnimation(.snappy(duration: 0.25)) { showPrint = false }
                            }
                            .padding(16)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
            }
        }
        .navigationTitle(banner.text.isEmpty ? "New Banner" : banner.text)
        .navigationSubtitle(subtitle)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)   // the desk runs up behind the toolbar
        .toolbar(removing: .title)                                   // the name and paper sit on glass instead, below
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Menu {
                    ForEach(Banner.readyMade.indices, id: \.self) { i in
                        Button(Banner.readyMade[i].text) {
                            anchor = nil; caret = Banner.readyMade[i].text.count
                            var b = Banner.readyMade[i]; b.mono = banner.mono
                            banner = b
                            fit(Layout(b))
                        }
                    }
                } label: { Label("Ready-Made Banners", systemImage: "square.grid.2x2") }
                .help("Start from a ready-made banner")
            }
            ToolbarItem(placement: .navigation) {
                // on glass like the buttons, so it reads on any desk
                VStack(alignment: .leading, spacing: 0) {
                    Text(banner.text.isEmpty ? "New Banner" : banner.text).font(.headline).lineLimit(1)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: 420, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            ToolbarSpacer(.flexible)
            ToolbarItemGroup(placement: .primaryAction) {
                Button { let b = banner.surprised(); banner = b; withAnimation(.easeOut(duration: 0.2)) { fit(Layout(b)) } } label: { Label("Surprise Me", systemImage: "wand.and.sparkles") }
                    .labelStyle(.titleAndIcon)
                    .help("A new look for the same words")
                    .keyboardShortcut("t")
                Button { withAnimation { scrolling.toggle() } } label: {
                    Label(scrolling ? "Stop" : "Scrolling Preview", systemImage: scrolling ? "stop.fill" : "play.fill")
                }
                .help("Run the banner past like a marquee")
                .keyboardShortcut("r")
            }
            ToolbarSpacer(.fixed)
            ToolbarItem(placement: .primaryAction) {
                // the printer decides the paper, so it is chosen here, in plain sight
                Picker("Printer", selection: $printerName) {
                    if printerName == nil { Text("No Printer").tag(String?.none) }
                    ForEach(NSPrinter.printerNames, id: \.self) { n in PrinterLabel(name: n).tag(String?.some(n)) }
                }
                .pickerStyle(.menu)
                .labelStyle(.titleAndIcon)
                .help("The printer, which decides the paper the banner is shown on")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { withAnimation(.snappy(duration: 0.25)) { scrolling = false; showPrint.toggle() } } label: {
                    Label("Print", systemImage: "printer.fill")
                }
                .labelStyle(.titleAndIcon)
                .buttonStyle(.glassProminent)
                .keyboardShortcut("p")
                .help("Choose a printer and print the banner")
            }
        }
        .onChange(of: banner, initial: true) { refresh() }
        .onChange(of: printerName) {
            // a printer with no colour switches the banner to black and white, and a colour one
            // switches it back if that is how it got there
            if !printsColor(printerName) {
                if !banner.mono { banner.mono = true; autoMono = true }
            } else if autoMono {
                banner.mono = false; autoMono = false
            }
            refresh()
            withAnimation(.easeOut(duration: 0.2)) { fit() }
        }
        .onChange(of: caret) { showCaret() }
        .onChange(of: layout.length) { showCaret() }
        .onAppear { findPrinter() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in findPrinter() }
    }

    var subtitle: String { "\(facts.paper) · \(facts.size)" }

    /// Lays the banner out again and redraws it on the chosen printer's paper.
    func refresh() {
        let L = Layout(banner)
        let plan = printPlan(for: printerName, layout: L)
        layout = L
        shape = paperShape(plan, L)
        let d = describe(plan, L)
        facts = (d.paper, d.size)
        caret = min(caret, banner.text.count)
        let cg = renderPaper(L, on: shape, ppi: 64)      // 8 pixels to a cell, so cell edges land on pixels
        paper = NSImage(cgImage: cg, size: NSSize(width: cg.width / 2, height: cg.height / 2))
    }

    /// Until one is chosen: the printer on this Mac that takes the banner as one long page, if any.
    func findPrinter() {
        if let p = printerName, NSPrinter.printerNames.contains(p) { return }
        let points = Fanfold.paperLength(for: layout.length) * 72
        printerName = longPagePrinters(points: points).lazy.compactMap { printer(forQueue: $0)?.name }.first
            ?? NSPrinter.printerNames.first { $0 == NSPrintInfo.shared.printer.name } ?? NSPrinter.printerNames.first
    }

    // MARK: typing on the paper

    // The paper lies on a canvas: it can be zoomed and pushed about freely. `origin` is where the
    // banner's own corner sits, so typing never moves the letters; the paper grows around them.

    /// Room kept clear at the bottom of the canvas for the bar.
    let barClear: CGFloat = 64
    let zoomRange: ClosedRange<CGFloat> = 1.5...400

    /// Shows the whole paper, centred between the toolbar and the bar.
    func fit(_ L: Layout? = nil) {
        guard viewSize.width > 0 else { return }
        let L = L ?? layout
        let p = paperShape(printPlan(for: printerName, layout: L), L)
        let h = viewSize.height - barClear
        let s = min(zoomRange.upperBound, max(zoomRange.lowerBound, min((viewSize.width - 64) / p.length, h * 0.72 / p.width)))
        scale = s
        origin = CGPoint(x: (viewSize.width - p.length * s) / 2 + p.start * s, y: (h - p.width * s) / 2 + p.top * s)
    }

    /// Zooms about a point on the paper, given in inches from the paper's corner: it stays put.
    func zoom(by m: CGFloat, at q: CGPoint) {
        let new = min(zoomRange.upperBound, max(zoomRange.lowerBound, scale * m))
        guard new != scale, scale > 0 else { return }
        origin.x += (q.x - shape.start) * (scale - new)
        origin.y += (q.y - shape.top) * (scale - new)
        scale = new
        keepInReach()
    }

    func pan(_ dx: CGFloat, _ dy: CGFloat) {
        origin.x += dx; origin.y += dy
        keepInReach()
    }

    /// The paper can go most of the way off any edge, but never out of reach.
    func keepInReach() {
        let keep: CGFloat = 90
        let x0 = origin.x - shape.start * scale, y0 = origin.y - shape.top * scale
        let w = shape.length * scale, h = shape.width * scale
        origin.x += min(0, viewSize.width - keep - x0) + max(0, keep - (x0 + w))
        origin.y += min(0, viewSize.height - barClear - keep - y0) + max(0, keep - (y0 + h))
    }

    /// The point on the paper at the middle of the canvas, in inches.
    var middle: CGPoint {
        guard scale > 0 else { return .zero }
        return CGPoint(x: (viewSize.width / 2 - origin.x) / scale + shape.start,
                       y: ((viewSize.height - barClear) / 2 - origin.y) / scale + shape.top)
    }

    /// Slides the paper along if the typing caret has left the canvas.
    func showCaret() {
        guard scale > 0, viewSize.width > 0, !layout.carets.isEmpty else { return }
        let c = layout.carets[max(0, min(caret, layout.carets.count - 1))]
        let x = origin.x + c * layout.cell * scale, edge: CGFloat = 70
        if x > viewSize.width - edge { origin.x -= x - (viewSize.width - edge) }
        else if x < edge { origin.x += edge - x }
    }

    var selection: Range<Int>? {
        guard let a = anchor, a != caret else { return nil }
        return min(a, caret)..<max(a, caret)
    }

    func insert(_ s: String) {
        var chars = Array(banner.text)
        var at = min(caret, chars.count)
        if let sel = selection { chars.removeSubrange(sel); at = sel.lowerBound }
        let add = Array(s.filter { !$0.isNewline && $0 != "\t" }.prefix(max(0, 60 - chars.count)))
        if add.isEmpty && selection == nil { NSSound.beep(); return }
        anchor = nil
        chars.insert(contentsOf: add, at: at)
        caret = at + add.count
        banner.text = String(chars)
    }

    func command(_ sel: Selector) {
        var chars = Array(banner.text)
        let n = chars.count
        var name = NSStringFromSelector(sel)
        let extend = name.hasSuffix("AndModifySelection:")
        if extend { name = name.replacingOccurrences(of: "AndModifySelection:", with: ":") }
        func wordStart(_ from: Int) -> Int {
            var i = from
            while i > 0, chars[i - 1] == " " { i -= 1 }
            while i > 0, chars[i - 1] != " " { i -= 1 }
            return i
        }
        func wordEnd(_ from: Int) -> Int {
            var i = from
            while i < n, chars[i] == " " { i += 1 }
            while i < n, chars[i] != " " { i += 1 }
            return i
        }
        func move(to i: Int) {
            if extend { if anchor == nil { anchor = caret } } else { anchor = nil }
            caret = max(0, min(n, i))
        }
        func delete(_ r: Range<Int>) {
            guard !r.isEmpty else { return }
            chars.removeSubrange(r); anchor = nil; caret = r.lowerBound; banner.text = String(chars)
        }
        switch name {
        case "moveLeft:", "moveBackward:":
            if let s = selection, !extend { move(to: s.lowerBound) } else { move(to: caret - 1) }
        case "moveRight:", "moveForward:":
            if let s = selection, !extend { move(to: s.upperBound) } else { move(to: caret + 1) }
        case "moveWordLeft:", "moveWordBackward:": move(to: wordStart(caret))
        case "moveWordRight:", "moveWordForward:": move(to: wordEnd(caret))
        case "moveToBeginningOfLine:", "moveToLeftEndOfLine:", "moveUp:", "moveToBeginningOfDocument:",
             "moveToBeginningOfParagraph:", "scrollToBeginningOfDocument:", "moveParagraphBackward:":
            move(to: 0)
        case "moveToEndOfLine:", "moveToRightEndOfLine:", "moveDown:", "moveToEndOfDocument:",
             "moveToEndOfParagraph:", "scrollToEndOfDocument:", "moveParagraphForward:":
            move(to: n)
        case "deleteBackward:": delete(selection ?? max(0, caret - 1)..<caret)
        case "deleteForward:": delete(selection ?? caret..<min(n, caret + 1))
        case "deleteWordBackward:": delete(selection ?? wordStart(caret)..<caret)
        case "deleteWordForward:": delete(selection ?? caret..<wordEnd(caret))
        case "deleteToBeginningOfLine:": delete(selection ?? 0..<caret)
        case "deleteToEndOfLine:": delete(selection ?? caret..<n)
        case "selectAll:": anchor = 0; caret = n
        case "copy:", "cut:":
            guard let s = selection else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(String(chars[s]), forType: .string)
            if name == "cut:" { delete(s) }
        default: break
        }
    }

    // MARK: the bar under the paper

    var bar: some View {
        HStack(spacing: 12) {
            Picker("Font", selection: $banner.font) {
                ForEach(Banner.fontGroups, id: \.name) { group in
                    Section(group.name) {
                        ForEach(group.fonts, id: \.ps) { f in
                            Text(f.name).font(.custom(f.ps, size: 14)).tag(f.ps)
                        }
                    }
                }
            }
            .labelsHidden().fixedSize()
            .help("Font")
            Divider().frame(height: 20)
            HStack(spacing: 4) {
                ForEach(Fill.all, id: \.self) { f in
                    Tile(image: cached("fill \(banner.font) \(f.name) \(banner.mono)") { renderSample(letter: "A", font: banner.font, fill: f, mono: banner.mono, px: 88) },
                         label: f.name, selected: banner.fill == f, size: 24) { banner.fill = f }
                }
            }
            Picker("Ink", selection: Binding(get: { banner.mono }, set: { banner.mono = $0; autoMono = false })) {
                Text("Colour").tag(false)
                Text("B&W").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .help("Colour, or black and white patterns that print crisply on any printer")
            Divider().frame(height: 20)
            Picker("Trim", selection: $banner.trim) {
                ForEach(Trim.allCases, id: \.self) { Text($0 == .none ? "No Trim" : "\($0.rawValue) Trim").tag($0) }
            }
            .labelsHidden().fixedSize()
            .help("Trim along the edges")
            Divider().frame(height: 20)
            Slider(value: Binding(get: { log2(max(zoomRange.lowerBound, scale)) }, set: { zoom(by: pow(2, $0) / max(scale, 0.01), at: middle) }),
                   in: log2(zoomRange.lowerBound)...log2(zoomRange.upperBound)).frame(width: 90).controlSize(.small)
                .accessibilityLabel("Zoom")
                .help("Zoom. You can also pinch on the trackpad, and scroll to move the paper.")
            Button { withAnimation(.easeOut(duration: 0.2)) { fit() } } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("0")
            .help("Show the whole banner")
            .accessibilityLabel("Zoom to Fit")
        }
        .padding(.horizontal, 18).padding(.vertical, 9)
        .glassEffect(.regular, in: Capsule())
    }
}

/// Every picture in a scrolling gallery, for one end of the banner.
struct PictureGallery: View {
    @Binding var picture: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(Art.groups.enumerated()), id: \.offset) { g, group in
                    Text(group.name).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.top, g == 0 ? 0 : 4)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 8), count: 6), alignment: .leading, spacing: 8) {
                        if g == 0 {
                            Tile(image: nil, label: "No picture", selected: picture == nil) { picture = nil }
                        }
                        ForEach(group.pictures, id: \.self) { name in
                            Tile(image: cached("pic \(name)") { renderPicture(name, px: 88) }, label: name,
                                 selected: picture == name) { picture = name }
                        }
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 6 * 44 + 5 * 8 + 28, height: 330)
    }
}

/// One end of the banner: click the picture there, or the empty spot beside the words, to choose.
struct PictureSlot: View {
    @Binding var picture: String?
    let label: String
    let side: CGFloat
    @State private var open = false
    @State private var hover = false
    var body: some View {
        Button { open = true } label: {
            ZStack {
                if picture == nil {
                    RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
                        .fill(Color.accentColor.opacity(hover || open ? 0.14 : 0.05))
                    RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(hover || open ? 0.9 : 0.45),
                                      style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    Image(systemName: "plus").font(.system(size: side * 0.42, weight: .semibold))
                        .foregroundStyle(Color.accentColor.opacity(hover || open ? 1 : 0.7))
                } else {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(hover || open ? 0.9 : 0), lineWidth: 2)
                        .padding(-5)
                }
            }
            .frame(width: side, height: side)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .popover(isPresented: $open, arrowEdge: .bottom) { PictureGallery(picture: $picture) }
        .help(picture == nil ? "Add a picture at the \(label)" : "Change the picture at the \(label)")
        .accessibilityLabel("Picture at the \(label): \(picture ?? "none")")
    }
}

/// Takes the keyboard for the paper: typing, arrows, delete, paste, clicks and drags to select,
/// and, anywhere in the window, a pinch to zoom and a scroll to move the paper.
struct TypingSurface: NSViewRepresentable {
    let insert: (String) -> Void
    let command: (Selector) -> Void
    let press: (CGFloat, Int, Bool) -> Void    // how far along the paper (0 to 1), click count, shift held
    let drag: (CGFloat) -> Void
    let pinch: (CGFloat, CGPoint) -> Void      // multiply the zoom by this, about this point (0 to 1 across the paper each way)
    let scroll: (CGFloat, CGFloat) -> Void     // move the paper by this many points
    let smart: () -> Void                      // a two-finger double tap
    let focus: (Bool) -> Void

    func makeNSView(context: Context) -> Surface { let v = Surface(); v.owner = self; return v }
    func updateNSView(_ v: Surface, context: Context) { v.owner = self }

    final class Surface: NSView {
        var owner: TypingSurface?
        private var monitor: Any?
        override var acceptsFirstResponder: Bool { true }
        override var isFlipped: Bool { true }
        override func viewDidMoveToWindow() {
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.magnify, .scrollWheel, .smartMagnify]) { [weak self] e in
                guard let self, e.window === self.window else { return e }
                switch e.type {
                case .magnify:
                    let p = self.convert(e.locationInWindow, from: nil)
                    self.owner?.pinch(1 + e.magnification, CGPoint(x: p.x / max(1, self.bounds.width), y: p.y / max(1, self.bounds.height)))
                case .scrollWheel:
                    let k: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 12
                    self.owner?.scroll(e.scrollingDeltaX * k, e.scrollingDeltaY * k)
                    return nil
                default:
                    self.owner?.smart()
                }
                return e
            }
            DispatchQueue.main.async { [weak self] in if let self { self.window?.makeFirstResponder(self) } }
        }
        override func becomeFirstResponder() -> Bool { owner?.focus(true); return true }
        override func resignFirstResponder() -> Bool { owner?.focus(false); return true }
        private func along(_ event: NSEvent) -> CGFloat { convert(event.locationInWindow, from: nil).x / max(1, bounds.width) }
        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            owner?.press(along(event), event.clickCount, event.modifierFlags.contains(.shift))
        }
        override func mouseDragged(with event: NSEvent) { owner?.drag(along(event)) }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .iBeam) }
        override func keyDown(with event: NSEvent) {
            if event.modifierFlags.contains(.command) && !["\u{7F}", "\u{F702}", "\u{F703}"].contains(event.charactersIgnoringModifiers ?? "") {
                super.keyDown(with: event)
            } else {
                interpretKeyEvents([event])
            }
        }
        override func insertText(_ insertString: Any) {
            owner?.insert((insertString as? String) ?? (insertString as? NSAttributedString)?.string ?? "")
        }
        override func doCommand(by selector: Selector) { owner?.command(selector) }
        override func selectAll(_ sender: Any?) { owner?.command(#selector(NSResponder.selectAll(_:))) }
        @objc func copy(_ sender: Any?) { owner?.command(#selector(NSText.copy(_:))) }
        @objc func cut(_ sender: Any?) { owner?.command(#selector(NSText.cut(_:))) }
        @objc func paste(_ sender: Any?) {
            if let s = NSPasteboard.general.string(forType: .string) { owner?.insert(s) }
        }
        override func accessibilityRole() -> NSAccessibility.Role? { .textField }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityLabel() -> String? { "Banner message" }
    }
}

/// The paper on a canvas: pinch to zoom, scroll to move it any way. The banner on it is the
/// editor: click the words and type, drag to select, click an end to choose its picture.
struct PaperView: View {
    let image: NSImage?
    let layout: Layout
    let paper: PaperShape
    let text: String
    @Binding var left: String?
    @Binding var right: String?
    let scale: CGFloat
    let origin: CGPoint
    @Binding var viewSize: CGSize
    @Binding var caret: Int
    @Binding var anchor: Int?
    @Binding var typing: Bool
    let fit: () -> Void
    let zoom: (CGFloat, CGPoint) -> Void
    let pan: (CGFloat, CGFloat) -> Void
    let insert: (String) -> Void
    let command: (Selector) -> Void
    @State private var pressed = 0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                Color.clear
                if let image, scale > 0 {
                    Image(nsImage: image)
                        .resizable().interpolation(scale > 48 ? .none : .medium)
                        .frame(width: paper.length * scale, height: paper.width * scale)
                        .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
                        .overlay(alignment: .topLeading) { editor(inch: scale) }
                        .offset(x: origin.x - paper.start * scale, y: origin.y - paper.top * scale)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .onChange(of: geo.size, initial: true) {
                let first = viewSize.width == 0
                viewSize = geo.size
                if first || scale == 0 { DispatchQueue.main.async { fit() } }
            }
        }
        .background(Desk().ignoresSafeArea())
    }

    /// Everything that sits on the paper, laid out at `inch` points to the inch.
    func editor(inch: CGFloat) -> some View {
        let cell = layout.cell * inch
        let bx = paper.start * inch                                   // the banner's corner
        let by = paper.top * inch
        let bandY = by + CGFloat(layout.letterTop) * cell, bandH = CGFloat(layout.letterRows) * cell
        let carets = layout.carets
        func x(_ i: Int) -> CGFloat { bx + (carets.isEmpty ? 2 : carets[max(0, min(i, carets.count - 1))]) * cell }
        func index(_ f: CGFloat) -> Int {
            let c = (f * paper.length * inch - bx) / cell
            return carets.indices.min { abs(carets[$0] - c) < abs(carets[$1] - c) } ?? 0
        }
        let caretW = max(2, min(4, cell * 0.9))
        let pic = CGFloat(layout.picCells) * cell
        let ghost = max(26, min(pic * 0.5, 44))
        return ZStack(alignment: .topLeading) {
            TypingSurface(insert: insert, command: command, press: { f, clicks, shift in
                let i = index(f), chars = Array(text)
                if clicks >= 3 {
                    anchor = 0; caret = chars.count
                } else if clicks == 2 {
                    var a = min(i, chars.count), b = a
                    while a > 0, chars[a - 1] != " " { a -= 1 }
                    while b < chars.count, chars[b] != " " { b += 1 }
                    anchor = a; caret = b
                } else if shift {
                    if anchor == nil { anchor = caret }
                    caret = i
                } else {
                    anchor = nil; caret = i; pressed = i
                }
            }, drag: { f in
                let i = index(f)
                if i != pressed || anchor != nil { anchor = pressed; caret = i }
            }, pinch: { m, f in
                zoom(m, CGPoint(x: f.x * paper.length, y: f.y * paper.width))
            }, scroll: { dx, dy in
                pan(dx, dy)
            }, smart: {
                withAnimation(.easeOut(duration: 0.2)) { fit() }
            }, focus: { on in DispatchQueue.main.async { typing = on } })
            if text.isEmpty {
                Text("Type your banner")
                    .font(.callout.weight(.medium)).foregroundStyle(.white.opacity(0.85)).fixedSize()
                    .offset(x: max(0, x(0) - 8), y: paper.width * inch + 10)
                    .allowsHitTesting(false)
            }
            if let a = anchor, a != caret {
                Rectangle().fill(Color.accentColor.opacity(0.25))
                    .frame(width: abs(x(a) - x(caret)), height: bandH + 4)
                    .offset(x: min(x(a), x(caret)), y: bandY - 2)
                    .allowsHitTesting(false)
            }
            Caret(on: typing && (anchor == nil || anchor == caret))
                .frame(width: caretW, height: bandH)
                .offset(x: x(caret) - caretW / 2, y: bandY)
                .allowsHitTesting(false)
            // the two ends: on the picture when there is one, in the margin beside the words when not
            if left != nil {
                PictureSlot(picture: $left, label: "start", side: pic)
                    .offset(x: bx + 2 * cell, y: by + (layout.height * inch - pic) / 2)
            } else {
                PictureSlot(picture: $left, label: "start", side: ghost)
                    .offset(x: bx - ghost - 6, y: by + (layout.height * inch - ghost) / 2)
            }
            if right != nil {
                PictureSlot(picture: $right, label: "end", side: pic)
                    .offset(x: bx + CGFloat(layout.cols - 2 - layout.picCells) * cell, y: by + (layout.height * inch - pic) / 2)
            } else {
                PictureSlot(picture: $right, label: "end", side: ghost)
                    .offset(x: bx + layout.length * inch + 6, y: by + (layout.height * inch - ghost) / 2)
            }
        }
    }
}

/// What the paper lies on: the grey check of the old Mac desktop, a few shades apart so it
/// stays quiet, and dark enough that white paper stands out.
struct Desk: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark = scheme == .dark
        Rectangle().fill(ImagePaint(image: Image(nsImage: Desk.pattern(dark: dark)), scale: 1))
    }
    @MainActor static var cache: [Bool: NSImage] = [:]
    /// Two squares by two, each two points across.
    @MainActor static func pattern(dark: Bool) -> NSImage {
        if let i = cache[dark] { return i }
        let a: CGFloat = dark ? 0.17 : 0.52, b: CGFloat = dark ? 0.12 : 0.44
        let img = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { _ in
            for (i, j) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                NSColor(white: (i + j) % 2 == 0 ? a : b, alpha: 1).setFill()
                NSRect(x: i * 2, y: j * 2, width: 2, height: 2).fill()
            }
            return true
        }
        cache[dark] = img
        return img
    }
}

/// The plan in words: the paper, how big the banner comes out, and what to do.
@MainActor func describe(_ plan: PrintPlan, _ layout: Layout) -> (paper: String, size: String, heading: String, steps: [String]) {
    let long = feetAndInches(plan.printedLength(layout))
    let tall = String(format: "%.1f", layout.height * plan.scale).replacingOccurrences(of: ".0", with: "")
    func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
    switch plan {
    case .strip(_, _, _, true):
        return ("Continuous fanfold, 9½ in", "\(long) · \(count(layout.sheets, "sheet", "sheets"))", "Before you print",
                ["Load fanfold paper with a fold at the tear bar.",
                 "Leave \(count(layout.sheets, "sheet", "sheets")) free behind the printer."])
    case .strip(let page, _, _, _):
        let mm = Int((page.width / 72 * 25.4).rounded())
        return ("Roll, prints \(mm) mm wide", "\(long) long, \(tall) in tall", "Before you print",
                ["The banner is shrunk to fit across the roll and comes out as one strip.",
                 "Check there is at least \(long) of paper left on the roll."])
    case .sheets(_, _, _, let pages, let name):
        return ("\(name) sheets, sideways", "\(long) long, \(tall) in tall · \(count(pages, "page", "pages"))", "Then tape it together",
                pages == 1 ? ["It fits on one page."]
                : ["Trim the white edge off the left of each page after the first.",
                   "Tape the pages end to end, in the order they print."])
    }
}

/// The paper to show for a plan, in the banner's own inches. The banner's corner is kept on
/// the eighth-inch grid so its cells land on whole pixels.
func paperShape(_ plan: PrintPlan, _ layout: Layout) -> PaperShape {
    func snap(_ v: CGFloat) -> CGFloat { (v * 8).rounded() / 8 }
    switch plan {
    case .strip(_, _, _, true):
        return .fanfold(layout)
    case .strip(let page, let s, let start, _):
        let width = page.width / 72 / s
        return PaperShape(kind: .roll, length: page.height / 72 / s, width: width, start: snap(start / s),
                          top: snap((width - layout.height) / 2))
    case .sheets(let paper, let m, let s, let pages, _):
        let margin = m / 72 / s, slice = (paper.width - 2 * m) / 72 / s, width = paper.height / 72 / s
        return PaperShape(kind: .sheets, length: CGFloat(pages) * slice + 2 * margin, width: width, start: snap(margin),
                          top: snap((width - layout.height) / 2), seams: (1..<max(1, pages)).map { margin + CGFloat($0) * slice })
    }
}

/// Printing, in the window: this app prints one kind of page on one kind of printer, so the
/// few choices that matter sit here instead of in the system's print dialog.
struct PrintPanel: View {
    let banner: Banner
    let layout: Layout
    @Binding var printer: String?
    @Binding var copies: Int
    let close: () -> Void

    var body: some View {
        let names = NSPrinter.printerNames
        let plan = printPlan(for: printer, layout: layout)
        let facts = describe(plan, layout)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Print", systemImage: "printer.fill").font(.title3.weight(.semibold))
                Spacer()
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }
                    .buttonStyle(.borderless).keyboardShortcut(.cancelAction)
                    .help("Close").accessibilityLabel("Close print settings")
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Text("Printer").foregroundStyle(.secondary)
                    if names.isEmpty {
                        Text("None set up")
                    } else {
                        Picker("Printer", selection: $printer) {
                            if printer == nil { Text("Choose…").tag(String?.none) }
                            ForEach(names, id: \.self) { n in
                                PrinterLabel(name: n).tag(String?.some(n))
                            }
                        }
                        .labelsHidden()
                    }
                }
                GridRow {
                    Text("Paper").foregroundStyle(.secondary)
                    Text(facts.paper)
                }
                GridRow {
                    Text("Size").foregroundStyle(.secondary)
                    Text(facts.size).fixedSize(horizontal: false, vertical: true)
                }
                GridRow {
                    Text("Copies").foregroundStyle(.secondary)
                    Stepper("\(copies)", value: $copies, in: 1...9).accessibilityLabel("Copies")
                }
            }
            if names.isEmpty {
                Label("Add a printer in System Settings first.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.callout)
            } else if printer != nil, !banner.mono, !printsColor(printer) {
                Label("This printer has no colour, so colours print as greys. For crisp results, switch the banner to B&W.",
                      systemImage: "circle.lefthalf.filled")
                    .foregroundStyle(.secondary).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            VStack(alignment: .leading, spacing: 6) {
                Text(facts.heading).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(Array(facts.steps.enumerated()), id: \.offset) { i, step in
                    Label(step, systemImage: "\(i + 1).circle").fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.callout)
            HStack {
                Button("Printers & Scanners…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Print-Scan-Settings.extension")!)
                }
                .buttonStyle(.link)
                Spacer()
                Button("Print") { printBanner(banner, printer: printer, copies: copies) }
                    .buttonStyle(.glassProminent).controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(banner.text.isEmpty || printer == nil)
            }
        }
        .padding(18)
        .frame(width: 310)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

/// The blinking bar where typing goes.
struct Caret: View {
    let on: Bool
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.53)) { t in
            let lit = Int(t.date.timeIntervalSinceReferenceDate / 0.53) % 2 == 0
            RoundedRectangle(cornerRadius: 1).fill(Color.accentColor).opacity(on && lit ? 1 : 0)
        }
    }
}

/// The banner running past from right to left, over and over. Click or press Escape to stop.
struct Marquee: View {
    let image: NSImage
    let stop: () -> Void
    @State private var start = Date()
    var body: some View {
        GeometryReader { geo in
            let h = min(geo.size.height * 0.62, 420)
            let w = h * image.size.width / image.size.height
            TimelineView(.animation) { t in
                let travel = geo.size.width + w
                let x = geo.size.width - CGFloat(t.date.timeIntervalSince(start) * 260).truncatingRemainder(dividingBy: travel)
                Image(nsImage: image)
                    .resizable().interpolation(.medium)
                    .frame(width: w, height: h)
                    .position(x: x + w / 2, y: geo.size.height / 2)
            }
        }
        .background(Color.black)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture(perform: stop)
        .onExitCommand(perform: stop)
        .focusable()
        .focusEffectDisabled()
        .accessibilityLabel("Scrolling preview")
    }
}

// MARK: printing

/// How a banner goes onto one printer's paper.
enum PrintPlan {
    /// One long page with the banner running down it: fanfold in an ImageWriter, or a roll in a
    /// receipt printer, where the banner is shrunk to the roll's width. `start` is how far down
    /// the page the banner begins, in inches.
    case strip(page: CGSize, scale: CGFloat, start: CGFloat, fanfold: Bool)
    /// Cut sheets, sideways, a slice of the banner on each, to trim and tape end to end.
    case sheets(paper: CGSize, margin: CGFloat, scale: CGFloat, pages: Int, name: String)

    /// How long the printed banner comes out, in inches.
    func printedLength(_ layout: Layout) -> CGFloat {
        switch self {
        case .strip(_, let s, _, _), .sheets(_, _, let s, _, _): return layout.length * s
        }
    }
    var scale: CGFloat {
        switch self { case .strip(_, let s, _, _), .sheets(_, _, let s, _, _): return s }
    }
}

/// The custom page sizes a print queue accepts, in points, from its description file.
func customPage(forQueue queue: String) -> (width: ClosedRange<CGFloat>, height: ClosedRange<CGFloat>)? {
    guard let text = try? String(contentsOfFile: "/etc/cups/ppd/\(queue).ppd", encoding: .isoLatin1) else { return nil }
    var w: ClosedRange<CGFloat>?, h: ClosedRange<CGFloat>?
    for line in text.split(separator: "\n") where line.hasPrefix("*ParamCustomPageSize") {
        let f = line.split(separator: " ")
        guard f.count >= 6, let lo = Double(f[4]), let hi = Double(f[5]), lo <= hi else { continue }
        if f[1] == "Width:" { w = CGFloat(lo)...CGFloat(hi) }
        if f[1] == "Height:" { h = CGFloat(lo)...CGFloat(hi) }
    }
    guard let w, let h else { return nil }
    return (w, h)
}

/// Whether `printer` has colour, from its description file. Unknown printers are taken to.
func printsColor(_ printer: String?) -> Bool {
    guard let printer, let q = queue(forPrinter: printer),
          let text = try? String(contentsOfFile: "/etc/cups/ppd/\(q).ppd", encoding: .isoLatin1),
          let line = text.split(separator: "\n").first(where: { $0.hasPrefix("*DefaultColorSpace:") }) else { return true }
    return !line.contains("Gray")
}

@MainActor var printerIcons: [String: NSImage] = [:]
/// The printer's own icon, as Printers & Scanners shows it, at menu size. Printers that came
/// without one get the system's plain printer.
@MainActor func printerIcon(_ printer: String) -> NSImage {
    if let i = printerIcons[printer] { return i }
    var icon: NSImage?
    if let q = queue(forPrinter: printer),
       let text = try? String(contentsOfFile: "/etc/cups/ppd/\(q).ppd", encoding: .isoLatin1),
       let line = text.split(separator: "\n").first(where: { $0.hasPrefix("*APPrinterIconPath:") }) {
        let parts = line.split(separator: "\"")
        if parts.count >= 2 { icon = NSImage(contentsOfFile: String(parts[1])) }
    }
    let source = icon ?? NSImage(contentsOfFile: "/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/GenericPrinterIcon.icns")
        ?? NSImage(systemSymbolName: "printer", accessibilityDescription: nil) ?? NSImage()
    let small = NSImage(size: NSSize(width: 22, height: 22), flipped: false) { rect in source.draw(in: rect); return true }
    printerIcons[printer] = small
    return small
}

/// A printer in a menu: its icon and its name.
struct PrinterLabel: View {
    let name: String
    var body: some View {
        Label { Text(name) } icon: { Image(nsImage: printerIcon(name)) }
            .labelStyle(.titleAndIcon)
    }
}

func plain(_ s: String) -> String { String(s.map { $0.isLetter || $0.isNumber ? $0 : "_" }) }

/// AppKit knows a printer by the name people see ("ImageWriter II"); the queue is "ImageWriter_II".
func printer(forQueue queue: String) -> NSPrinter? {
    guard let name = NSPrinter.printerNames.first(where: { $0 == queue || plain($0) == plain(queue) }) else { return nil }
    return NSPrinter(name: name)
}

func queue(forPrinter name: String) -> String? {
    let files = (try? FileManager.default.contentsOfDirectory(atPath: "/etc/cups/ppd")) ?? []
    return files.filter { $0.hasSuffix(".ppd") }.map { String($0.dropLast(4)) }.first { $0 == name || plain($0) == plain(name) }
}

/// The print queues on this Mac that take fanfold: a page 8.5 in wide and `points` long.
/// An ImageWriter on an AirWriter with continuous paper is one.
func longPagePrinters(points: CGFloat) -> [String] {
    let files = (try? FileManager.default.contentsOfDirectory(atPath: "/etc/cups/ppd")) ?? []
    return files.filter { $0.hasSuffix(".ppd") }.map { String($0.dropLast(4)) }
        .filter { q in
            guard let c = customPage(forQueue: q) else { return false }
            return c.width.lowerBound <= 612.5 && c.width.upperBound >= 611.5 && c.height.upperBound >= points - 0.5
        }
        .sorted { a, _ in a.localizedCaseInsensitiveContains("ImageWriter") }
}

/// Works out how `layout` fits the paper in `printer` (the name people see), or in the default
/// printer when there is none.
@MainActor func printPlan(for printer: String?, layout: Layout) -> PrintPlan {
    let band = layout.height * 72                                   // the banner's height, in points
    if let printer, let q = queue(forPrinter: printer), let c = customPage(forQueue: q), c.height.upperBound >= 2000 {
        if c.width.upperBound >= 611.5 {
            let h = Fanfold.paperLength(for: layout.length) * 72
            if c.width.lowerBound <= 612.5, h <= c.height.upperBound + 0.5 {
                return .strip(page: CGSize(width: 612, height: h), scale: 1, start: Fanfold.start(for: layout.length), fanfold: true)
            }
        } else if c.width.upperBound >= 100 {
            // a roll: as wide as the printer takes, the banner shrunk to fit across it
            let w = c.width.upperBound, s = (w - 8) / band
            let h = layout.length * 72 * s + 36
            if h <= c.height.upperBound { return .strip(page: CGSize(width: w, height: h), scale: s, start: 0.25, fanfold: false) }
        }
    }
    let info = NSPrintInfo.shared.copy() as! NSPrintInfo
    if let printer, let p = NSPrinter(name: printer) { info.printer = p }
    info.orientation = .landscape
    var paper = info.paperSize
    if paper.width < paper.height { paper = CGSize(width: paper.height, height: paper.width) }
    let b = info.imageablePageBounds
    var margin: CGFloat = 18
    if b.width > 72, b.height > 72 {
        margin = max(margin, b.minX, b.minY, paper.width - b.maxX, paper.height - b.maxY)
    }
    margin = min(54, margin.rounded(.up))
    let s = min(1, (paper.height - 2 * margin) / band)
    let pages = max(1, Int(ceil(layout.length * 72 * s / (paper.width - 2 * margin) - 0.001)))
    return .sheets(paper: paper, margin: margin, scale: s, pages: pages, name: info.localizedPaperName ?? "Paper")
}

/// The banner laid out for printing: one long page with the banner running down it, or a row
/// of sideways sheets with a slice on each.
final class PrintView: NSView {
    let layout: Layout
    let plan: PrintPlan
    init(_ layout: Layout, plan: PrintPlan) {
        self.layout = layout; self.plan = plan
        switch plan {
        case .strip(let page, _, _, _):
            super.init(frame: NSRect(origin: .zero, size: page))
        case .sheets(let paper, let m, _, let pages, _):
            super.init(frame: NSRect(x: 0, y: 0, width: CGFloat(pages) * (paper.width - 2 * m), height: paper.height - 2 * m))
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    var pages: Int { if case .sheets(_, _, _, let n, _) = plan { return n } else { return 1 } }
    override func knowsPageRange(_ range: NSRangePointer) -> Bool { range.pointee = NSRange(location: 1, length: pages); return true }
    override func rectForPage(_ page: Int) -> NSRect {
        let w = bounds.width / CGFloat(pages)
        return NSRect(x: CGFloat(page - 1) * w, y: 0, width: w, height: bounds.height)
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        switch plan {
        case .strip(let page, let s, let start, _):
            // the banner's top runs down the right edge
            ctx.translateBy(x: (page.width + layout.height * 72 * s) / 2, y: start * 72)
            ctx.rotate(by: .pi / 2)
            ctx.scaleBy(x: 72 * s, y: 72 * s)
        case .sheets(_, _, let s, _, _):
            ctx.translateBy(x: 0, y: (bounds.height - layout.height * 72 * s) / 2)
            ctx.scaleBy(x: 72 * s, y: 72 * s)
        }
        ctx.setShouldAntialias(false)
        // an ImageWriter's ribbon gets its pure inks; every other printer gets the colours on screen
        var ribbon = false
        if case .strip(_, _, _, true) = plan { ribbon = true }
        layout.draw(in: ctx, forPrint: ribbon)
    }
}

func feetAndInches(_ inches: CGFloat) -> String {
    let i = Int(inches.rounded())
    return i < 12 ? "\(i) in" : i % 12 == 0 ? "\(i / 12) ft" : "\(i / 12) ft \(i % 12) in"
}

/// The page set up for `view` on `printer`, or on the default printer.
@MainActor func printInfo(for view: PrintView, printer chosen: String? = nil) -> NSPrintInfo {
    let info = NSPrintInfo.shared.copy() as! NSPrintInfo
    if let chosen, let p = NSPrinter(name: chosen) { info.printer = p }
    var margin: CGFloat = 0
    switch view.plan {
    case .strip(let page, _, _, _):
        info.orientation = .portrait
        info.paperSize = page
    case .sheets(let paper, let m, _, _, _):
        info.orientation = .landscape
        if info.paperSize.width < info.paperSize.height { info.paperSize = paper }
        margin = m
    }
    info.topMargin = margin; info.bottomMargin = margin; info.leftMargin = margin; info.rightMargin = margin
    info.horizontalPagination = .clip; info.verticalPagination = .clip
    info.isHorizontallyCentered = false; info.isVerticallyCentered = false
    return info
}

/// Sends the banner straight to `printer` (chosen in the window's print panel), or saves it as a
/// PDF. There is no system print dialog: the panel has already said how it will fit the paper.
@MainActor func printBanner(_ banner: Banner, printer: String? = nil, copies: Int = 1, savingTo url: URL? = nil) {
    let layout = Layout(banner)
    let view = PrintView(layout, plan: printPlan(for: printer, layout: layout))
    let info = printInfo(for: view, printer: printer)
    if env["BANNERAMA_DEBUG"] != nil {
        print("PRINT plan=\(view.plan) printer=\(info.printer.name) paper=\(info.paperName?.rawValue ?? "-") size=\(info.paperSize) imageable=\(info.imageablePageBounds)"); fflush(stdout)
    }
    if copies > 1 { info.dictionary()[NSPrintInfo.AttributeKey.copies] = copies }
    if let url {
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
    }
    let op = NSPrintOperation(view: view, printInfo: info)
    op.jobTitle = banner.text
    op.showsPrintPanel = false
    if url != nil {
        op.showsProgressPanel = false
        let ok = op.run()
        if env["BANNERAMA_DEBUG"] != nil { print("SAVED \(ok)"); fflush(stdout) }
        return
    }
    op.showsProgressPanel = true
    guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { op.run(); return }
    op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
}

/// Every font with the same words, stacked on one image.
@MainActor func writeFontSheet(to url: URL, text: String) {
    writeSheet(Banner.fonts.map { ($0.name, Layout(Banner(text: text, font: $0.ps, fill: .solid(.black),
                                                           trim: $0.ps.count % 2 == 0 ? .ribbon : .none, left: nil, right: nil))) }, to: url)
}

@MainActor func writeSheet(_ layouts: [(String, Layout)], to url: URL) {
    let ppi: CGFloat = 24
    let w = Int((layouts.map(\.1.length).max() ?? 10) * ppi) + 260, rowH = Int(8.6 * ppi)
    let ctx = makeContext(width: w, height: rowH * layouts.count)
    ctx.setFillColor(Ink.paper); ctx.fill(CGRect(x: 0, y: 0, width: w, height: rowH * layouts.count))
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    for (i, (name, L)) in layouts.enumerated() {
        (name as NSString).draw(at: CGPoint(x: 8, y: CGFloat(i * rowH) + 80), withAttributes: [.font: NSFont.systemFont(ofSize: 28)])
        ctx.saveGState()
        ctx.translateBy(x: 250, y: CGFloat(i * rowH) + 0.3 * ppi); ctx.scaleBy(x: ppi, y: ppi)
        L.draw(in: ctx)
        ctx.restoreGState()
    }
    try? NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: url)
}
