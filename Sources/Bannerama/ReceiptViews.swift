// The receipt printer's part of the print panel (Mac) and print sheet (iPhone and iPad): the
// roll's width, the printers found nearby, and how the printing is going.
import SwiftUI

/// The name the receipt printer goes by among the Mac's printers. It is not a system printer:
/// choosing it prints over Bluetooth instead.
let receiptPrinterChoice = "Receipt printer (Bluetooth)"

/// 58 mm or 80 mm.
struct ReceiptWidthPicker: View {
    @AppStorage(ReceiptPaper.key) private var width = ReceiptPaper.mm58.rawValue
    var body: some View {
        Picker("Paper width", selection: $width) {
            ForEach(ReceiptPaper.allCases) { Text($0.name).tag($0.rawValue) }
        }
        .pickerStyle(.segmented)
    }
}

/// The printers found nearby, the likely ones first. Tap one to print on it.
struct ReceiptPrinterRows: View {
    @ObservedObject var printers = ReceiptPrinters.shared
    var body: some View {
        let likely = printers.found.filter(\.likely), others = printers.found.filter { !$0.likely }
        ForEach(likely) { row($0) }
        if !others.isEmpty {
            Text(likely.isEmpty ? "No printers found yet. Other things nearby:" : "Other things nearby")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(others) { row($0) }
        }
        if printers.found.isEmpty, let hint = ReceiptHelp.empty(printers) {
            Text(hint).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
    func row(_ p: ReceiptPrinters.Found) -> some View {
        Button { printers.chosen = p.id } label: {
            HStack {
                Image(systemName: p.likely ? "printer" : "dot.radiowaves.left.and.right").foregroundStyle(.secondary).frame(width: 20)
                Text(p.name).lineLimit(1)
                Spacer(minLength: 8)
                if printers.chosen == p.id { Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityLabel("Chosen") }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(printers.busy)
    }
}

/// How the printing is going, with a way to stop it; or what went wrong.
struct ReceiptStatus: View {
    @ObservedObject var printers = ReceiptPrinters.shared
    var body: some View {
        switch printers.job {
        case .idle:
            EmptyView()
        case .connecting:
            HStack { ProgressView().controlSize(.small); Text("Connecting to the printer…"); Spacer(); stop }
        case .sending(let done):
            HStack {
                ProgressView(value: done) { Text("Printing… \(Int(done * 100))%") }
                stop
            }
        case .stopping:
            HStack { ProgressView().controlSize(.small); Text("Stopping…") }
        case .done:
            Label("Sent to the printer.", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed(let why):
            Label(why, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
    var stop: some View { Button("Stop") { printers.cancel() } }
}

enum ReceiptHelp {
    /// What works and what does not, said plainly.
    static var about: String {
        #if os(macOS)
        let classic = "A printer with only the older \u{201C}classic\u{201D} Bluetooth will not show up: Bannerama cannot print on those."
        #else
        let classic = "A printer with only the older \u{201C}classic\u{201D} Bluetooth will not show up: apps on iPhone and iPad are not able to reach those."
        #endif
        return "For Bluetooth receipt printers, 58 or 80 mm, that use Bluetooth Low Energy and the usual receipt printer commands (ESC/POS). It always prints in black and white. " + classic
    }
    /// What to say in place of an empty list.
    static func empty(_ printers: ReceiptPrinters) -> String? {
        switch printers.radio {
        case .ready: return printers.scanning ? "Looking for printers… Switch the printer on and keep it close." : "No printers found. Switch the printer on, keep it close, and look again."
        case .waiting: return "Waiting for Bluetooth…"
        case .off: return "Bluetooth is switched off. Switch it on to find your printer."
        #if os(macOS)
        case .denied: return "Bannerama is not allowed to use Bluetooth. Allow it in System Settings, under Privacy & Security, Bluetooth."
        case .missing: return "This Mac cannot use Bluetooth Low Energy."
        #else
        case .denied: return "Bannerama is not allowed to use Bluetooth. Allow it in Settings, under Apps, Bannerama."
        case .missing: return "Bluetooth is not available on this device."
        #endif
        case .unbundled: return "Bluetooth works only in the built app (Tools/bundle.sh), not from swift run."
        }
    }
}

extension ReceiptPrinters {
    /// Prints with the width and cut chosen in the settings.
    func print(_ banner: Banner) {
        print(banner, paper: .chosen, cut: UserDefaults.standard.bool(forKey: "receiptCut"))
    }
}

#if os(macOS)
extension PrintPanel {
    /// The panel when the receipt printer is chosen: the same top rows, then the printers
    /// nearby in place of copies and the system's Print.
    var receiptBody: some View {
        ReceiptPanel(banner: banner, layout: layout, printer: $printer, close: close)
    }
}

struct ReceiptPanel: View {
    let banner: Banner
    let layout: Layout
    @Binding var printer: String?
    let close: () -> Void
    @ObservedObject private var printers = ReceiptPrinters.shared
    @AppStorage("receiptCut") private var cut = false
    @AppStorage(ReceiptPaper.key) private var width = ReceiptPaper.mm58.rawValue

    var body: some View {
        let facts = describe((ReceiptPaper(rawValue: width) ?? .mm58).plan(layout), layout)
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
                    Picker("Printer", selection: $printer) {
                        ForEach(NSPrinter.printerNames, id: \.self) { n in PrinterLabel(name: n).tag(String?.some(n)) }
                        Divider()
                        Label(receiptPrinterChoice, systemImage: "scroll").tag(String?.some(receiptPrinterChoice))
                    }
                    .labelsHidden()
                }
                GridRow {
                    Text("Paper").foregroundStyle(.secondary)
                    ReceiptWidthPicker().labelsHidden().fixedSize()
                }
                GridRow {
                    Text("Size").foregroundStyle(.secondary)
                    Text(facts.size).fixedSize(horizontal: false, vertical: true)
                }
                GridRow {
                    Text("After").foregroundStyle(.secondary)
                    Toggle("Cut the paper", isOn: $cut).help("For a printer with a cutter. Leave it off to tear the banner off by hand.")
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Printers nearby").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    if printers.scanning { ProgressView().controlSize(.mini) }
                    Spacer()
                    if printers.radio == .ready, !printers.scanning, !printers.busy {
                        Button("Look Again") { printers.look() }.buttonStyle(.link)
                    }
                }
                ScrollView { VStack(alignment: .leading, spacing: 8) { ReceiptPrinterRows() }.frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: 132).fixedSize(horizontal: false, vertical: true)
                ReceiptStatus()
            }
            .font(.callout)
            Text(ReceiptHelp.about).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Print") { printers.print(banner) }
                    .buttonStyle(.glassProminent).controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(banner.text.isEmpty || !printers.canPrint)
            }
        }
        .padding(18)
        .frame(width: 310)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .onAppear { printers.clearResult(); printers.look() }
        .onDisappear { printers.stopLooking() }
    }
}
#else
/// The receipt printer's rows in the print sheet's form.
struct ReceiptSections: View {
    @ObservedObject private var printers = ReceiptPrinters.shared
    @AppStorage("receiptCut") private var cut = false

    var body: some View {
        Section {
            ReceiptWidthPicker()
            Toggle("Cut the paper after printing", isOn: $cut)
        } header: {
            Text(receiptPrinterChoice)
        } footer: {
            Text(ReceiptHelp.about)
        }
        Section {
            ReceiptPrinterRows()
            if printers.radio == .ready, !printers.scanning, !printers.busy {
                Button("Look Again") { printers.look() }
            }
            if printers.job != .idle { ReceiptStatus() }
        } header: {
            HStack {
                Text("Printers nearby")
                if printers.scanning { ProgressView().controlSize(.mini) }
            }
        }
        .onAppear { printers.clearResult(); printers.look() }
        .onDisappear { printers.stopLooking() }
    }
}
#endif
