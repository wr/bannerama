// Bannerama for iPhone and iPad: tap the paper and type, tap an end for a picture, print it from
// the system's print screen. The drawing, the paper and the pieces of the window are the Mac
// app's own, in Sources/Bannerama.
import SwiftUI
import UIKit

let env = ProcessInfo.processInfo.environment

@main
struct BanneramaApp: App {
    init() {
        // for checking the print pages with no printer: BANNERAMA_PAPER is fanfold, roll or sheets
        if let path = env["BANNERAMA_PDF"] {
            var b = Banner(mono: env["BANNERAMA_MONO"] != nil)
            if let t = env["BANNERAMA_TEXT"] { b.text = t }
            b = b.with(env)
            let url = URL(fileURLWithPath: path)
            switch env["BANNERAMA_PAPER"] ?? "sheets" {
            case "fanfold": writePages(b, paper: CGSize(width: 612, height: 792), margin: 18, roll: true, to: url)
            case "roll": writePages(b, paper: CGSize(width: 204, height: 792), margin: 6, roll: true, to: url)
            default: writePages(b, paper: CGSize(width: 612, height: 792), margin: 18, roll: false, to: url)
            }
            exit(0)
        }
    }
    var body: some Scene {
        WindowGroup {
            NavigationStack { ContentView() }
        }
        .commands { CommandGroup(replacing: .help) { HelpCommand() } }     // the iPad's menu bar
    }
}

/// The paper the banner is shown on. On a Mac the chosen printer decides it; an iPhone only
/// learns the printer in the print screen, so it is chosen here and corrected after a print.
enum PaperChoice: String { case fanfold, roll, sheets, receipt }

struct ContentView: View {
    @State private var banner = Banner.fresh            // blank at every launch
    @State private var history = BannerHistory()        // for Undo: see BannerUndo.swift
    @State private var line = 0                         // the line typing goes on: 0 is the first, 1 the second
    @State private var paper: CGImage?
    @State private var shown: Drawn?                    // what is drawn on that paper
    @State private var layout = Layout(.fresh)
    @State private var shape = PaperShape.fanfold(Layout(.fresh))
    @State private var facts = (paper: "", size: "")
    @State private var scale: CGFloat = 0               // points to the inch; 0 until the canvas is measured
    @State private var origin = CGPoint.zero            // where the banner's top-left corner sits in the canvas
    @State private var viewSize = CGSize.zero
    @State private var watching = env["BANNERAMA_WATCH"] != nil     // Watch It Print is showing
    @State private var caret = Banner.fresh.text.count
    @State private var anchor: Int?
    @State private var typing = false                   // the paper has the keyboard
    @State private var showPrint = env["BANNERAMA_PRINTPANEL"] != nil
    @Environment(\.horizontalSizeClass) private var room
    @State private var printNext = false                // open the print screen once the sheet has gone
    @AppStorage("paper") private var choice = PaperChoice.fanfold
    @State private var sheet: (paper: CGSize, margin: CGFloat, name: String)?   // the sheets the last printer took
    @State private var roll: (width: CGFloat, printable: CGFloat)?              // the roll the last printer took
    @AppStorage(ReceiptPaper.key) private var receiptWidth = ReceiptPaper.mm58.rawValue   // the receipt printer's roll

    var body: some View {
        ZStack {
            if watching {
                WatchPrint(banner: banner) { withAnimation { watching = false } }
                    .transition(.opacity)
            } else {
                canvas
                    .safeAreaInset(edge: .bottom) { bar.padding(.horizontal, 8).padding(.bottom, 6) }
            }
        }
        .background(Desk().ignoresSafeArea())
        .navigationTitle(banner.isBlank ? "New Banner" : banner.title)
        .navigationSubtitle(facts.size)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)   // the desk runs up behind the buttons
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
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
                .disabled(watching)
                Button { let b = banner.surprised(); banner = b; refresh(whole: true) } label: {
                    Label("Surprise Me", systemImage: "wand.and.sparkles")
                }
                .keyboardShortcut("t")
                .disabled(watching)
                ShareButton(banner: banner)
                Button { dropKeyboard(); withAnimation { watching.toggle() } } label: {
                    Label(watching ? "Stop" : "Watch It Print", systemImage: watching ? "stop.fill" : "play.fill")
                }
                .keyboardShortcut("r")
            }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button { dropKeyboard(); watching = false; showPrint = true } label: {
                    Label("Print", systemImage: "printer.fill")
                }
                .buttonStyle(.glassProminent)
                .keyboardShortcut("p")
            }
        }
        .sheet(isPresented: $showPrint, onDismiss: {
            guard printNext else { return }
            printNext = false
            printBanner(banner, strips: choice != .sheets) { printed in if let printed { learn(printed) } }
        }) {
            PrintSheet(layout: layout, plan: plan(layout), choice: $choice, hasRoll: roll != nil || choice == .roll, canPrint: !banner.isBlank) {
                printNext = true; showPrint = false
            }
            // a wide screen has room for the whole sheet; a half-height one there is a cramped glass card
            .presentationDetents(room == .regular ? [.large] : [.medium, .large])
        }
        .onChange(of: banner, initial: true) { refresh() }
        .modifier(BannerUndo(banner: $banner, caret: $caret, anchor: $anchor, history: history))
        .modifier(BannerFiles(banner: banner) { b in anchor = nil; caret = b.text.count; banner = b; refresh(whole: true) })
        .onChange(of: choice) { refresh(whole: true) }
        .onChange(of: line) {
            // a second line coming or going changes the banner's length: show all of it again
            let lines = layout.bands.count
            refresh()
            if layout.bands.count != lines { withAnimation(.paper) { fit() } }
        }
        .onChange(of: showPrint) {
            // what prints has no room for an empty second line, so the paper does not show one either
            if showPrint { closeEmptyLine() }
        }
        .onChange(of: receiptWidth) { refresh(whole: true) }
        .onChange(of: caret) { withAnimation(.paper) { showCaret() } }
        .onChange(of: watching) { if !watching { PrinterSound.silence() } }   // at once, however the preview was closed
        .onChange(of: layout.length) { withAnimation(.paper) { settle(); showCaret() } }
        .onChange(of: viewSize) { old, new in
            if scale == 0 || old.width != new.width {
                fit()                                    // the first measure, or the device was turned
            } else {
                settle(); showCaret()                    // the keyboard came or went: stay centered
            }
        }
    }

    /// The paper on a canvas, with the banner on it as the editor.
    var canvas: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                TypingSurface(hasText: !banner[line].isEmpty, hasSelection: typed.selection != nil,
                              insert: insert, command: command, tap: tap, pinch: zoom, pan: pan, rest: rest,
                              focus: { on in DispatchQueue.main.async { typing = on; if !on { closeEmptyLine() } } },
                              returnKey: line == 0 ? .next : .done)
                if let paper, scale > 0 {
                    GlidingPaper(image: paper, shape: shape, banner: layout.length, scale: scale, origin: origin) { inch in
                        PaperMarks(layout: layout, paper: shape, inch: inch, text: banner.title, caret: caret, anchor: anchor,
                                   typing: typing, left: $banner.left, right: $banner.right, hint: "Tap the paper to type your banner", line: line)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .onChange(of: geo.size, initial: true) { viewSize = geo.size }
        }
    }

    // MARK: the paper

    /// How the banner goes on the paper chosen for the screen.
    func plan(_ L: Layout) -> PrintPlan {
        switch choice {
        case .roll:
            if let roll { return rollPlan(L, width: roll.width, printable: roll.printable) }
            return .onFanfold(L)
        case .fanfold:
            return .onFanfold(L)
        case .receipt:
            return ReceiptPaper.chosen.plan(L)
        case .sheets:
            if let sheet { return .onSheets(L, paper: sheet.paper, margin: sheet.margin, name: sheet.name) }
            // until a printer says otherwise: Letter where it is the usual paper, A4 everywhere else
            let letter = Locale.current.measurementSystem == .us || Locale.current.region == .canada
            return .onSheets(L, paper: letter ? CGSize(width: 792, height: 612) : CGSize(width: 842, height: 595),
                             margin: 18, name: letter ? "Letter" : "A4")
        }
    }

    /// After a print, the paper on screen becomes the paper that printer took.
    func learn(_ printed: PrintPlan) {
        switch printed {
        case .strip(_, _, _, true): choice = .fanfold
        case .strip(let page, let s, _, _):
            roll = (page.width, s * layout.height * 72); choice = .roll
        case .sheets(let paper, let margin, _, _, let name):
            sheet = (paper, margin, name); choice = .sheets
        }
        refresh(whole: true)
    }

    /// What the paper should show now.
    var wanted: Drawn { Drawn(banner: banner, open: line == 1) }

    /// Lays the banner out again and redraws it on its paper. With `whole` it then shows all of
    /// the paper; without, the view follows the paper as it grows and shrinks.
    func refresh(whole: Bool = false) {
        let L = Layout(banner, open: line == 1)
        let p = plan(L)
        let old = shape, new = paperShape(p, L)
        let d = describe(p, L)
        facts = (d.paper, d.size)
        caret = min(caret, banner[line].count)
        // another kind of paper is swapped at once; the same kind glides to its new length
        withAnimation(scale > 0 && new.kind == old.kind ? .paper : nil) {
            layout = L
            shape = new
            shown = wanted
            // 8 pixels to a cell, so cell edges land on pixels; half that for a banner too long to draw at once
            let drawn = new.withSpare
            paper = renderPaper(L, on: drawn, ppi: drawn.length * 64 > 16000 ? 32 : 64)
            if whole { fit() } else if new != old { follow(old) }
        }
    }

    // The paper stays in the middle of the canvas, top to bottom, and only slides side to side,
    // like a strip pulled through a window. `origin` is where the banner's own corner sits.

    /// From the whole paper in view to the paper filling the canvas from top to bottom.
    func zoomRange(_ p: PaperShape? = nil) -> ClosedRange<CGFloat> {
        let p = p ?? shape
        let whole = max(1.5, min((viewSize.width - 32) / p.length, viewSize.height * 0.8 / p.width))
        return whole...max(whole, viewSize.height / p.width)
    }

    /// Shows the whole paper, in the middle of the canvas.
    func fit() {
        guard viewSize.width > 0, viewSize.height > 0 else { return }
        center(at: zoomRange().lowerBound)
    }

    func center(at s: CGFloat) {
        scale = s
        origin = CGPoint(x: (viewSize.width - shape.length * s) / 2 + shape.start * s, y: (viewSize.height - shape.width * s) / 2 + shape.top * s)
    }

    /// The paper was `old`. If the zoom had room for all of it, it still does, and the paper is
    /// centered. Zoomed in on a part of it, that part stays put.
    func follow(_ old: PaperShape) {
        guard scale > 0, viewSize.width > 0, viewSize.height > 0 else { return }
        if old.length * scale <= viewSize.width + 1 {
            // as far in from the whole paper as before
            let s = scale * zoomRange().lowerBound / zoomRange(old).lowerBound
            center(at: min(s, (viewSize.width - 32) / shape.length))
        } else {
            origin.x += ((old.still - old.start) - (shape.still - shape.start)) * scale
        }
        settle()
    }

    /// Zooms in or out. What is under the fingers stays put from side to side; up and down the
    /// paper stays in the middle.
    func zoom(by m: CGFloat, at q: CGPoint) {
        guard scale > 0, viewSize.height > 0 else { return }
        let range = zoomRange()
        let new = min(range.upperBound, max(range.lowerBound, scale * m))
        guard new != scale else { return }
        origin.x = q.x + (origin.x - q.x) * new / scale
        scale = new
        settle()
    }

    /// How far left and right the paper's left edge may rest: in the middle when all of the paper
    /// shows, or with no more than a sliver of desk past either end.
    func rests() -> ClosedRange<CGFloat> {
        let w = shape.length * scale, gap: CGFloat = 16
        if w <= viewSize.width - 2 * gap { let mid = (viewSize.width - w) / 2; return mid...mid }
        return (viewSize.width - gap - w)...gap
    }

    /// A swipe slides the paper side to side only. Past an end it stretches, harder the further
    /// it goes, and springs back when let go. True while the paper is past an end.
    func pan(_ dx: CGFloat, _ dy: CGFloat) -> Bool {
        guard scale > 0, viewSize.width > 0 else { return false }
        let r = rests()
        var x0 = origin.x - shape.start * scale
        let over = max(0, r.lowerBound - x0, x0 - r.upperBound)
        let outward = (x0 <= r.lowerBound && dx < 0) || (x0 >= r.upperBound && dx > 0)
        x0 += outward ? dx * 0.5 * max(0.08, 1 - over / (viewSize.width * 0.5)) : dx
        origin.x = x0 + shape.start * scale
        return x0 < r.lowerBound || x0 > r.upperBound
    }

    /// The paper was let go, or stopped sliding: it springs back if it is past an end.
    func rest() {
        let x0 = origin.x - shape.start * scale
        guard !rests().contains(x0) else { return }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) { settle() }
    }

    /// Puts the paper where it belongs: in the middle top to bottom, and within its ends.
    func settle() {
        guard scale > 0, viewSize.width > 0, viewSize.height > 0 else { return }
        let range = zoomRange()
        let s = min(range.upperBound, max(range.lowerBound, scale))
        if s != scale {                                   // the canvas changed size under it
            let mid = viewSize.width / 2
            origin.x = mid + (origin.x - mid) * s / scale
            scale = s
        }
        let r = rests()
        let x0 = min(r.upperBound, max(r.lowerBound, origin.x - shape.start * scale))
        origin = CGPoint(x: x0 + shape.start * scale, y: (viewSize.height - shape.width * scale) / 2 + shape.top * scale)
    }

    /// Slides the paper along if the typing caret has left the canvas.
    func showCaret() {
        let carets = layout.band(line).carets
        guard typing, scale > 0, viewSize.width > 0, !carets.isEmpty else { return }
        let c = carets[max(0, min(caret, carets.count - 1))]
        let x = origin.x + c * layout.cell * scale, edge: CGFloat = 50
        if x > viewSize.width - edge { origin.x -= x - (viewSize.width - edge) }
        else if x < edge { origin.x += edge - x }
        settle()
    }

    // MARK: typing on the paper

    var typed: Typing { Typing(text: banner[line], caret: caret, anchor: anchor) }
    func take(_ t: Typing) {
        anchor = t.anchor; caret = t.caret
        guard banner[line] != t.text else { return }
        banner[line] = t.text
        // onChange draws it, but SwiftUI can skip that when two letters land in one frame. So look again
        // a moment later. Drawing here instead would make SwiftUI skip the other watchers of the banner.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { if shown != wanted { refresh() } }
    }

    /// A second line with nothing typed on it goes away when the typing stops.
    func closeEmptyLine() {
        if line == 1, banner.text2.isEmpty { line = 0; anchor = nil; caret = banner.text.count }
    }

    func insert(_ s: String) {
        var t = typed
        if t.insert(s) { take(t) }
    }

    func command(_ name: String) {
        var t = typed
        if let to = crossLines(name, line: line, caret: caret, selecting: t.selection != nil, banner: banner, layout: layout) {
            line = to.line; caret = to.caret; anchor = nil
            return
        }
        if name == "insertNewline:" { dropKeyboard(); return }      // Return on the second line is Done
        if let copied = t.perform(name) { UIPasteboard.general.string = copied }
        take(t)
    }

    /// A tap in the canvas. On the paper it puts the caret by the nearest letter; off it, it puts
    /// the keyboard away.
    func tap(_ p: CGPoint, _ count: Int) -> Bool {
        let sheet = CGRect(x: origin.x - shape.start * scale, y: origin.y - shape.top * scale,
                           width: shape.length * scale, height: shape.width * scale)
        guard scale > 0, sheet.insetBy(dx: -16, dy: -16).contains(p) else { return false }
        // a tap on the other line moves the typing there
        let to = layout.line(atRow: (p.y - origin.y) / (layout.cell * scale))
        if to != line { line = to; anchor = nil; caret = min(caret, banner[to].count) }
        let i = layout.caret(in: line, nearest: (p.x - origin.x) / (layout.cell * scale))
        var t = typed
        t.press(at: i, clicks: count)
        take(t)
        return true
    }

    func dropKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    // MARK: the bar under the paper

    /// One row where there is room, as on the Mac; two on an iPhone, the fills in a row that scrolls.
    var bar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                fontMenu.fixedSize()
                Divider().frame(height: 22)
                fills
                inkSwitch
                Divider().frame(height: 22)
                trimMenu(short: false).fixedSize()
                linesMenu
                Divider().frame(height: 22)
                fitButton
            }
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    // the padding is room for a tap to miss by: a scrolling row takes none outside itself
                    ScrollView(.horizontal, showsIndicators: false) { fills.padding(.horizontal, 2).padding(.vertical, 6) }
                    linesMenu
                }
                .padding(.top, -4)
                // the longest font and trim names together are wider than an iPhone: then this row scrolls too
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        fontMenu.fixedSize()
                        Spacer(minLength: 0)
                        inkSwitch
                        Spacer(minLength: 0)
                        trimMenu(short: true).fixedSize()
                        fitButton
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) { fontMenu.fixedSize(); inkSwitch; trimMenu(short: true).fixedSize(); fitButton }
                    }
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .frame(maxWidth: 1100)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    var fontMenu: some View {
        Picker("Font", selection: $banner.font) {
            ForEach(Banner.fontGroups, id: \.name) { group in
                Section(group.name) {
                    ForEach(group.fonts, id: \.ps) { f in Text(f.name).tag(f.ps) }
                }
            }
        }
        .pickerStyle(.menu).labelsHidden().lineLimit(1)
    }

    var fills: some View {
        HStack(spacing: 6) {
            ForEach(Fill.all, id: \.self) { f in
                Tile(image: cached("fill \(banner.font) \(f.name) \(banner.mono)") { renderSample(letter: "A", font: banner.font, fill: f, mono: banner.mono, px: 96, dots: 32) },
                     label: f.name, selected: banner.fill == f, size: 32, miss: CGSize(width: 3, height: 6)) { banner.fill = f }
            }
        }
    }

    var inkSwitch: some View {
        Picker("Ink", selection: $banner.mono) {
            Text("Color").tag(false)
            Text("B&W").tag(true)
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
    }

    /// `short` leaves the word Trim off each name, for an iPhone's width.
    func trimMenu(short: Bool) -> some View {
        Picker("Trim", selection: $banner.trim) {
            ForEach(Trim.allCases, id: \.self) { Text($0 == .none ? "No Trim" : short ? $0.rawValue : "\($0.rawValue) Trim").tag($0) }
        }
        .pickerStyle(.menu).labelsHidden().lineLimit(1)
    }

    /// Choosing a split starts the second line if there is none yet.
    var linesMenu: some View {
        LinesMenu(banner: $banner) { if banner.text2.isEmpty, line == 0 { line = 1; caret = 0; anchor = nil } }
    }

    var fitButton: some View {
        Button { withAnimation(.easeOut(duration: 0.2)) { fit() } } label: {
            Image(systemName: "arrow.up.left.and.down.right.magnifyingglass")
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .padding(.horizontal, -8).padding(.vertical, -6)         // a fingertip's room, in a 28 by 32 space
        .keyboardShortcut("0")
        .accessibilityLabel("Show the whole banner")
    }
}

/// Before the system's print screen: the paper the banner is shown on, how big it comes out,
/// and what to do with it.
struct PrintSheet: View {
    let layout: Layout
    let plan: PrintPlan
    @Binding var choice: PaperChoice
    let hasRoll: Bool
    let canPrint: Bool
    let print: () -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var receipt = ReceiptPrinters.shared

    var body: some View {
        let facts = describe(plan, layout)
        NavigationStack {
            Form {
                Section {
                    Picker("Paper", selection: $choice) {
                        Text("Fanfold").tag(PaperChoice.fanfold)
                        if hasRoll { Text("Roll").tag(PaperChoice.roll) }
                        Text("Sheets").tag(PaperChoice.sheets)
                        Text("Receipt").tag(PaperChoice.receipt)
                    }
                    .pickerStyle(.segmented)
                    LabeledContent("Paper", value: facts.paper)
                    LabeledContent("Size", value: facts.size)
                } footer: {
                    Text("Choose the paper in your printer. If the printer turns out to hold something else, the banner is fitted to that.")
                }
                if choice == .receipt { ReceiptSections() }
            }
            .navigationTitle("Print")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if choice == .receipt {
                        // straight to the Bluetooth printer, with no system print screen
                        Button("Print") { receipt.print(layout.banner) }.disabled(!canPrint || !receipt.canPrint)
                    } else {
                    Button("Print", action: print).disabled(!canPrint)
                    }
                }
            }
        }
    }
}
