// Proof of concept: type a line straight onto fanfold paper, click an end for a picture, print it
// from the panel in the window.
import SwiftUI
import AppKit

let env = ProcessInfo.processInfo.environment

@main
struct BanneramaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    var body: some Scene {
        // each banner is a file with a window of its own: see BannerDocument.swift
        DocumentGroup(newDocument: { BannerDocument() }) { file in
            BannerWindow(document: file.document, file: file.fileURL)
                .frame(minWidth: 980, minHeight: 560)
        }
        .defaultSize(width: 1280, height: 620)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .appInfo) { CheckForUpdatesCommand() }
            ExportCommands()
            CommandGroup(replacing: .help) { HelpCommand() }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ n: Notification) {
        // open onto a new banner, as the app always has, not onto the system's list of files
        UserDefaults.standard.register(defaults: ["NSShowAppCentricOpenPanelInsteadOfUntitledFile": false])
    }
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular)          // run from `swift run`, with no app bundle
        NSApp.activate(ignoringOtherApps: true)
        Updater.start()                              // the scheduled update checks; nothing in an App Store build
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
        if let path = env["BANNERAMA_LINES"] {       // two lines in every split, in a few fonts
            writeSheet(Banner.twoLineSamples(mono: env["BANNERAMA_MONO"] != nil), to: URL(fileURLWithPath: path))
            exit(0)
        }
        if env["BANNERAMA_PRINTCHECK"] != nil {      // which printer and paper Print would choose
            print("queues=\(longPagePrinters(points: 5544)) names=\(NSPrinter.printerNames)")
            for name in NSPrinter.printerNames { print("\(name): \(printPlan(for: name, layout: Layout(Banner())))") }
            exit(0)
        }
        if let path = env["BANNERAMA_PDF"] {         // for checking the print pages without a panel
            printBanner(Banner(mono: env["BANNERAMA_MONO"] != nil).with(env), printer: env["BANNERAMA_PRINTER"], savingTo: URL(fileURLWithPath: path))
            if env["BANNERAMA_PRINTER"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { exit(0) } }
        }
        if let path = env["BANNERAMA_EXPORT"] { BannerExport.check(to: path); exit(0) }   // an export with no window
        if env["BANNERAMA_DEBUG"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                for w in NSApp.windows where w.isVisible { print("WINDOW \(w.windowNumber)"); fflush(stdout) }
            }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

// MARK: the window

/// One banner's window. It watches the banner's file itself, so a change shows at once even
/// while a chooser is open over the window; the binding the system hands a document's window
/// waits until the chooser closes.
struct BannerWindow: View {
    @ObservedObject var document: BannerDocument
    var file: URL?
    var body: some View {
        ContentView(banner: $document.banner, history: document.history, file: file)
    }
}

struct ContentView: View {
    @Binding var banner: Banner                         // the window's file: see BannerDocument.swift
    let history: BannerHistory                          // for Undo: see BannerUndo.swift
    var file: URL?                                      // where the banner is saved, once it is
    @State private var line = 0                         // the line typing goes on: 0 is the first, 1 the second
    @State private var paper: CGImage?
    @State private var shown: Drawn?                    // what is drawn on that paper
    @State private var layout = Layout(.fresh)
    @State private var shape = PaperShape.fanfold(Layout(.fresh))   // the paper in the chosen printer
    @State private var facts = (paper: "", size: "")
    @State private var scale: CGFloat = 0               // points to the inch; 0 until the window is measured
    @State private var origin = CGPoint.zero            // where the banner's top-left corner sits in the canvas
    @State private var viewSize = CGSize.zero
    @State private var watching = env["BANNERAMA_WATCH"] != nil     // Watch It Print is showing
    @State private var caret = Banner.fresh.text.count   // typing goes in before this character
    @State private var anchor: Int? = env["BANNERAMA_SELECT"].flatMap { Int($0) }   // the other end of the selection, if any
    @State private var typing = false                   // the paper has the keyboard
    @State private var printerName: String? = env["BANNERAMA_PRINTER"]             // the printer chosen in the print panel
    @State private var showPrint = env["BANNERAMA_PRINTPANEL"] != nil
    @State private var copies = 1
    @State private var autoMono = false                 // black and white was switched on by a printer with no color
    @AppStorage(ReceiptPaper.key) private var receiptWidth = ReceiptPaper.mm58.rawValue   // the receipt printer's roll

    var body: some View {
        ZStack {
            if watching {
                WatchPrint(banner: banner) { withAnimation { watching = false } }
                    .transition(.opacity)
            } else {
                PaperView(image: paper, layout: layout, paper: shape, words: [banner.text, banner.text2], line: $line, left: $banner.left, right: $banner.right,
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
        .navigationSubtitle(subtitle)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)   // the desk runs up behind the toolbar
        .toolbar(removing: .title)                                   // the name and paper sit on glass instead, below
        .toolbar {
            ToolbarItem(placement: .navigation) {
                // on glass like the buttons, so it reads on any desk
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.headline).lineLimit(1)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: 420, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            ToolbarSpacer(.flexible)
            ToolbarItemGroup(placement: .primaryAction) {
                // a ready-made banner and a surprise are two ways to a new look, so they sit together
                Menu {
                    ForEach(Banner.readyMade.indices, id: \.self) { i in
                        Button(Banner.readyMade[i].title) {
                            line = 0; anchor = nil; caret = Banner.readyMade[i].text.count
                            var b = Banner.readyMade[i]; b.mono = banner.mono
                            banner = b
                            refresh(whole: true)
                        }
                    }
                } label: { Label("Ready-Made Banners", systemImage: "rectangle.stack") }
                .help("Start from a ready-made banner")
                .disabled(watching)
                Button { let b = banner.surprised(); banner = b; refresh(whole: true) } label: { Label("Surprise Me", systemImage: "wand.and.sparkles") }
                    .labelStyle(.titleAndIcon)
                    .help("A new look for the same words")
                    .keyboardShortcut("t")
                    .disabled(watching)
                ShareButton(banner: banner)
                Button { withAnimation { showPrint = false; watching.toggle() } } label: {
                    Label(watching ? "Stop" : "Watch It Print", systemImage: watching ? "stop.fill" : "play.fill")
                }
                .help("Watch and hear the banner come out of a dot matrix printer")
                .keyboardShortcut("r")
            }
            ToolbarSpacer(.fixed)
            ToolbarItem(placement: .primaryAction) {
                // the printer decides the paper, so it is chosen here, in plain sight
                Picker("Printer", selection: $printerName) {
                    if printerName == nil { Text("No Printer").tag(String?.none) }
                    ForEach(NSPrinter.printerNames, id: \.self) { n in PrinterLabel(name: n).tag(String?.some(n)) }
                    Divider()
                    Label(receiptPrinterChoice, systemImage: "scroll").tag(String?.some(receiptPrinterChoice))
                }
                .pickerStyle(.menu)
                .labelStyle(.titleAndIcon)
                .help("The printer, which decides the paper the banner is shown on")
                .disabled(watching)        // the paper is out of sight while the banner prints
            }
            ToolbarItem(placement: .primaryAction) {
                Button { withAnimation(.snappy(duration: 0.25)) { watching = false; showPrint.toggle() } } label: {
                    Label("Print", systemImage: "printer.fill")
                }
                .labelStyle(.titleAndIcon)
                .buttonStyle(.glassProminent)
                .keyboardShortcut("p")
                .help("Choose a printer and print the banner")
            }
        }
        .onChange(of: banner, initial: true) { BannerExport.front = banner }   // for the menu bar's commands
        .onChange(of: banner, initial: true) { refresh() }
        .modifier(BannerUndo(banner: $banner, caret: $caret, anchor: $anchor, history: history))
        .onChange(of: printerName) {
            // a printer with no color switches the banner to black and white, and a color one
            // switches it back if that is how it got there
            if !printsColor(printerName) {
                if !banner.mono { history.automatic = true; banner.mono = true; autoMono = true }
            } else if autoMono {
                history.automatic = banner.mono; banner.mono = false; autoMono = false
            }
            refresh(whole: true)
        }
        .onChange(of: line) {
            // a second line coming or going changes the banner's length: show all of it again
            let lines = layout.bands.count
            refresh()
            if layout.bands.count != lines { withAnimation(.paper) { fit() } }
        }
        .onChange(of: showPrint) {
            // what prints has no room for an empty second line, so the paper does not show one either
            if showPrint, line == 1, banner.text2.isEmpty { line = 0; anchor = nil; caret = banner.text.count }
        }
        .onChange(of: receiptWidth) { refresh(whole: true) }
        .onChange(of: caret) { withAnimation(.paper) { showCaret() } }
        .onChange(of: watching) { if !watching { PrinterSound.silence() } }   // at once, however the preview was closed
        .onChange(of: layout.length) { withAnimation(.paper) { showCaret() } }
        .onChange(of: viewSize) { old, _ in follow(shape, in: old) }
        .onAppear { findPrinter() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in findPrinter() }
    }

    var subtitle: String { "\(facts.paper) · \(facts.size)" }
    /// The file's name once the banner is saved; until then, its words.
    var name: String { file?.deletingPathExtension().lastPathComponent ?? (banner.isBlank ? "New Banner" : banner.title) }

    /// What the paper should show now.
    var wanted: Drawn { Drawn(banner: banner, open: line == 1) }

    /// Lays the banner out again and redraws it on the chosen printer's paper. With `whole` it
    /// then shows all of the paper; without, the view follows the paper as it grows and shrinks.
    func refresh(whole: Bool = false) {
        let L = Layout(banner, open: line == 1)
        let plan = printPlan(for: printerName, layout: L)
        let old = shape, new = paperShape(plan, L)
        let d = describe(plan, L)
        facts = (d.paper, d.size)
        caret = min(caret, banner[line].count)
        // another kind of paper is swapped at once; the same kind glides to its new length
        withAnimation(scale > 0 && new.kind == old.kind ? .paper : nil) {
            layout = L
            shape = new
            shown = wanted
            paper = renderPaper(L, on: new.withSpare, ppi: 64)       // 8 pixels to a cell, so cell edges land on pixels
            if whole { fit() } else if new != old { follow(old, in: viewSize) }
        }
    }

    /// Until one is chosen: the printer on this Mac that takes the banner as one long page, if any.
    func findPrinter() {
        if let p = printerName, NSPrinter.printerNames.contains(p) || p == receiptPrinterChoice { return }
        let points = Fanfold.paperLength(for: layout.length) * 72
        printerName = longPagePrinters(points: points).lazy.compactMap { printer(forQueue: $0)?.name }.first
            ?? NSPrinter.printerNames.first { $0 == NSPrintInfo.shared.printer.name } ?? NSPrinter.printerNames.first
    }

    // MARK: typing on the paper

    // The paper lies on a canvas: it can be zoomed and pushed about freely. `origin` is where the
    // banner's own corner sits. Typing leaves the paper where it is, and the letters make room on it.

    /// Room kept clear at the bottom of the canvas for the bar.
    let barClear: CGFloat = 64
    let zoomRange: ClosedRange<CGFloat> = 1.5...400

    /// Shows the whole paper, centered between the toolbar and the bar.
    func fit() {
        guard viewSize.width > 0 else { return }
        center(at: fitScale(shape, in: viewSize))
    }

    /// The zoom that shows all of `p` in a canvas of `size`.
    func fitScale(_ p: PaperShape, in size: CGSize) -> CGFloat {
        min(zoomRange.upperBound, max(zoomRange.lowerBound, min((size.width - 64) / p.length, (size.height - barClear) * 0.72 / p.width)))
    }

    func center(at s: CGFloat) {
        scale = s
        origin = CGPoint(x: (viewSize.width - shape.length * s) / 2 + shape.start * s,
                         y: (viewSize.height - barClear - shape.width * s) / 2 + shape.top * s)
    }

    /// The paper was `old`, or the canvas was `size`. If the zoom had room for all of the paper, it
    /// still does, and the paper is centered. Zoomed in on a part of it, that part stays put.
    func follow(_ old: PaperShape, in size: CGSize) {
        guard scale > 0, size.width > 0, viewSize.width > 0 else { return }
        if old.length * scale <= size.width + 1, old.width * scale <= size.height + 1 {
            // as far in or out from the whole paper as before
            let s = scale * fitScale(shape, in: viewSize) / fitScale(old, in: size)
            center(at: max(zoomRange.lowerBound, min(s, (viewSize.width - 64) / shape.length)))
        } else {
            origin.x += ((old.still - old.start) - (shape.still - shape.start)) * scale
        }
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
        let carets = layout.band(line).carets
        guard scale > 0, viewSize.width > 0, !carets.isEmpty else { return }
        let x0 = origin.x - shape.start * scale
        if x0 >= 0, x0 + shape.length * scale <= viewSize.width { return }      // both ends are in view
        let c = carets[max(0, min(caret, carets.count - 1))]
        let x = origin.x + c * layout.cell * scale, edge: CGFloat = 70
        if x > viewSize.width - edge { origin.x -= x - (viewSize.width - edge) }
        else if x < edge { origin.x += edge - x }
    }

    var typed: Typing { Typing(text: banner[line], caret: caret, anchor: anchor) }
    func take(_ t: Typing) {
        anchor = t.anchor; caret = t.caret
        guard banner[line] != t.text else { return }
        banner[line] = t.text
        BannerExport.front = banner     // the menu bar's commands must not miss a letter either
        // onChange draws it, but SwiftUI can skip that when two letters land in one frame. So look again
        // a moment later. Drawing here instead would make SwiftUI skip the other watchers of the banner.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { if shown != wanted { refresh() } }
    }

    func insert(_ s: String) {
        var t = typed
        if t.insert(s) { take(t) } else { NSSound.beep() }
    }

    func command(_ sel: Selector) {
        var t = typed
        if let to = crossLines(NSStringFromSelector(sel), line: line, caret: caret, selecting: t.selection != nil, banner: banner, layout: layout) {
            line = to.line; caret = to.caret; anchor = nil
            return
        }
        if let copied = t.perform(NSStringFromSelector(sel)) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(copied, forType: .string)
        }
        take(t)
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
                    Tile(image: cached("fill \(banner.font) \(f.name) \(banner.mono)") { renderSample(letter: "A", font: banner.font, fill: f, mono: banner.mono, px: 96, dots: 24) },
                         label: f.name, selected: banner.fill == f, size: 24) { banner.fill = f }
                }
            }
            Picker("Ink", selection: Binding(get: { banner.mono }, set: { banner.mono = $0; autoMono = false })) {
                Text("Color").tag(false)
                Text("B&W").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .help("Color, or black and white patterns that print crisply on any printer")
            Divider().frame(height: 20)
            Picker("Trim", selection: $banner.trim) {
                ForEach(Trim.allCases, id: \.self) { Text($0 == .none ? "No Trim" : "\($0.rawValue) Trim").tag($0) }
            }
            .labelsHidden().fixedSize()
            .help("Trim along the edges")
            LinesMenu(banner: $banner) { if banner.text2.isEmpty, line == 0 { line = 1; caret = 0; anchor = nil } }
                .fixedSize()
            Divider().frame(height: 20)
            Slider(value: Binding(get: { log2(max(zoomRange.lowerBound, scale)) }, set: { zoom(by: pow(2, $0) / max(scale, 0.01), at: middle) }),
                   in: log2(zoomRange.lowerBound)...log2(zoomRange.upperBound)).frame(width: 90).controlSize(.small)
                .accessibilityLabel("Zoom")
                .help("Zoom. You can also pinch on the trackpad, and scroll to move the paper.")
            Button { withAnimation(.easeOut(duration: 0.2)) { fit() } } label: {
                Image(systemName: "arrow.up.left.and.down.right.magnifyingglass")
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
    var row: (CGFloat) -> Void = { _ in }      // how far down the paper (0 to 1) a click is, told before `press`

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
            owner?.row(convert(event.locationInWindow, from: nil).y / max(1, bounds.height))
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
    let image: CGImage?
    let layout: Layout
    let paper: PaperShape
    let words: [String]              // the first line and the second
    @Binding var line: Int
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
                    GlidingPaper(image: image, shape: paper, banner: layout.length, scale: scale, origin: origin) { editor(inch: $0) }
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
        func index(_ f: CGFloat) -> Int {
            layout.caret(in: line, nearest: (f * paper.length * inch - paper.start * inch) / cell)
        }
        return ZStack(alignment: .topLeading) {
            TypingSurface(insert: insert, command: command, press: { f, clicks, shift in
                let i = index(f)
                var t = Typing(text: words[line], caret: caret, anchor: anchor)
                t.press(at: i, clicks: clicks, extend: shift)
                anchor = t.anchor; caret = t.caret
                if clicks == 1 && !shift { pressed = i }
            }, drag: { f in
                let i = index(f)
                if i != pressed || anchor != nil { anchor = pressed; caret = i }
            }, pinch: { m, f in
                zoom(m, CGPoint(x: f.x * paper.length, y: f.y * paper.width))
            }, scroll: { dx, dy in
                pan(dx, dy)
            }, smart: {
                withAnimation(.easeOut(duration: 0.2)) { fit() }
            }, focus: { on in DispatchQueue.main.async { typing = on } }, row: { f in
                // a click on the other line moves the typing there
                let to = layout.line(atRow: (f * paper.width - paper.top) / layout.cell)
                if to != line { line = to; anchor = nil; caret = min(caret, words[to].count) }
            })
            PaperMarks(layout: layout, paper: paper, inch: inch, text: words.joined(), caret: caret, anchor: anchor,
                       typing: typing, left: $left, right: $right, line: line)
        }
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

    @ViewBuilder var body: some View {
        if printer == receiptPrinterChoice { receiptBody } else { systemBody }
    }

    @ViewBuilder var systemBody: some View {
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
                            Divider()
                            Label(receiptPrinterChoice, systemImage: "scroll").tag(String?.some(receiptPrinterChoice))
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
                Label("This printer has no color, so colors print as grays. For crisp results, switch the banner to B&W.",
                      systemImage: "circle.lefthalf.filled")
                    .foregroundStyle(.secondary).font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Printers & Scanners…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Print-Scan-Settings.extension")!)
                }
                .buttonStyle(.link)
                Spacer()
                Button("Print") { printBanner(banner, printer: printer, copies: copies) }
                    .buttonStyle(.glassProminent).controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(banner.isBlank || printer == nil)
            }
        }
        .padding(18)
        .frame(width: 310)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

// MARK: printing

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

/// Whether `printer` has color, from its description file. Unknown printers are taken to.
func printsColor(_ printer: String?) -> Bool {
    if printer == receiptPrinterChoice { return false }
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
    if printer == receiptPrinterChoice { return ReceiptPaper.chosen.plan(layout) }
    if let printer, let q = queue(forPrinter: printer), let c = customPage(forQueue: q), c.height.upperBound >= 2000 {
        if c.width.upperBound >= 611.5 {
            let plan = PrintPlan.onFanfold(layout)
            if c.width.lowerBound <= 612.5, plan.stripPage!.height <= c.height.upperBound + 0.5 { return plan }
        } else if c.width.upperBound >= 100 {
            // a roll: as wide as the printer takes, the banner shrunk to fit across it
            let plan = PrintPlan.onRoll(layout, width: c.width.upperBound)
            if plan.stripPage!.height <= c.height.upperBound { return plan }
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
    return .onSheets(layout, paper: paper, margin: margin, name: info.localizedPaperName ?? "Paper")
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
        // an ImageWriter's ribbon gets its pure inks; every other printer gets the colors on screen
        var ribbon = false
        if case .strip(_, _, _, true) = plan { ribbon = true }
        layout.draw(in: ctx, forPrint: ribbon)
    }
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
