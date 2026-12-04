// Sharing a banner as a picture: the Share menu in the toolbar, the choices for an export, and on
// the Mac the File and Edit menu commands, the save panel and the share picker. The iPhone and
// iPad app's own parts are in iOS/Sharing.swift.
import SwiftUI
import UniformTypeIdentifiers

extension ExportFormat {
    var type: UTType { self == .png ? .png : .pdf }
}

/// The choices for an export, as rows for a form. They are remembered, and sharing and copying
/// use the same look.
struct ExportOptions: View {
    let banner: Banner
    @AppStorage("exportLook") private var look = ExportLook.onPaper
    @AppStorage("exportClear") private var clear = false
    @AppStorage("exportFormat") private var format = ExportFormat.png
    @AppStorage("exportSize") private var size = ExportSize.medium

    var body: some View {
        let layout = Layout(banner)
        Picker("Look", selection: $look) {
            ForEach(ExportLook.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        if look == .bannerOnly {
            Picker("Background", selection: $clear) {
                Text("Paper").tag(false)
                Text("See-Through").tag(true)
            }
        }
        Picker("Format", selection: $format) {
            ForEach(ExportFormat.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        if format == .png {
            Picker("Size", selection: $size) {
                ForEach(ExportSize.allCases, id: \.self) { s in
                    let px = Export.pixels(layout, ExportSettings(look: look, size: s))
                    Text("\(s.title) (\(px.width) × \(px.height))").tag(s)
                }
            }
        }
    }
}

/// A small picture of what an export will look like, on the desk so a see-through one shows.
struct ExportPreview: View {
    let banner: Banner
    @AppStorage("exportLook") private var look = ExportLook.onPaper
    @AppStorage("exportClear") private var clear = false

    var body: some View {
        let image = Export.image(Layout(banner), ExportSettings(look: look, clear: clear), ppi: 16)
        Image(decorative: image, scale: 1)
            .resizable().interpolation(.medium).aspectRatio(contentMode: .fit)
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 56, maxHeight: 72)
            .background(Desk())
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityLabel("Preview")
    }
}

/// The Share button in the toolbar: share the picture, copy it, or export it as a file.
struct ShareMenu: View {
    let banner: Banner
    @AppStorage("exportLook") private var look = ExportLook.onPaper
    #if os(iOS)
    @State private var exporting = false
    #endif

    var body: some View {
        Menu {
            #if os(macOS)
            Button("Share…", systemImage: "square.and.arrow.up") { BannerExport.share(banner) }
            Button("Copy as Picture", systemImage: "doc.on.doc") { BannerExport.copy(banner) }
            Button("Export…", systemImage: "arrow.down.doc") { BannerExport.export(banner) }
            #else
            ShareLink(item: BannerPicture(banner: banner, settings: ExportSettings.saved.picture),
                      preview: SharePreview(Export.fileName(banner),
                                            image: BannerPicture(banner: banner, settings: ExportSettings(look: look, size: .small)))) {
                Label("Share…", systemImage: "square.and.arrow.up")
            }
            Button("Copy as Picture", systemImage: "doc.on.doc") { copyBannerPicture(banner) }
            Button("Export…", systemImage: "arrow.down.doc") { exporting = true }
            #endif
            Picker("Share and Copy", selection: $look) {
                ForEach(ExportLook.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        .help("Share the banner as a picture, copy it, or export it")
        #if os(iOS)
        .sheet(isPresented: $exporting) { ExportSheet(banner: banner) }
        #endif
    }
}

#if os(macOS)
import AppKit

/// File > Export… and Share…, and Edit > Copy Banner as Picture. They act on the window's banner,
/// which the window keeps in `BannerExport.front`.
struct ExportCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .importExport) {
            Button("Export…") { if let banner = BannerExport.front { BannerExport.export(banner) } }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Button("Share…") { if let banner = BannerExport.front { BannerExport.share(banner) } }
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Copy Banner as Picture") { if let banner = BannerExport.front { BannerExport.copy(banner) } }
                .keyboardShortcut("c", modifiers: [.command, .shift])
        }
    }
}

/// What sits in the save panel under the file's name.
struct ExportAccessory: View {
    let banner: Banner
    let formatChanged: (ExportFormat) -> Void
    @AppStorage("exportFormat") private var format = ExportFormat.png
    var body: some View {
        VStack(spacing: 10) {
            ExportPreview(banner: banner)
            Form { ExportOptions(banner: banner) }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(width: 400, height: 210)
        .onChange(of: format) { formatChanged(format) }
    }
}

@MainActor enum BannerExport {
    /// The banner in the window, as it is now.
    static var front: Banner?

    /// The banner's window, also when the app is not in front.
    static var window: NSWindow? {
        NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
    }

    /// Puts the picture on the clipboard, as a PNG and as the TIFF older programs paste.
    static func copy(_ banner: Banner) {
        let png = Export.png(banner, ExportSettings.saved.picture)
        let board = NSPasteboard.general
        board.clearContents()
        board.declareTypes([.png, .tiff], owner: nil)
        board.setData(png, forType: .png)
        if let tiff = NSBitmapImageRep(data: png)?.tiffRepresentation { board.setData(tiff, forType: .tiff) }
    }

    /// Opens the share picker with the picture, under the toolbar's Share button.
    static func share(_ banner: Banner) {
        guard let window = BannerExport.window, let view = window.contentView else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Bannerama", isDirectory: true)
        let url = folder.appendingPathComponent(Export.fileName(banner)).appendingPathExtension("png")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Export.png(banner, ExportSettings.saved.picture).write(to: url)
        } catch { NSApp.presentError(error); return }
        let area = window.contentLayoutRect                     // the window under its toolbar
        let spot = view.convert(CGRect(x: area.maxX - 330, y: area.maxY - 2, width: 2, height: 2), from: nil)
        NSSharingServicePicker(items: [url]).show(relativeTo: spot, of: view, preferredEdge: view.isFlipped ? .maxY : .minY)
    }

    /// File > Export…: a save panel with the choices under the name.
    static func export(_ banner: Banner) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = Export.fileName(banner)
        panel.allowedContentTypes = [ExportSettings.saved.format.type]
        panel.prompt = "Export"
        let options = NSHostingView(rootView: ExportAccessory(banner: banner) { [weak panel] f in
            panel?.allowedContentTypes = [f.type]               // the name takes the new ending
        })
        options.frame = CGRect(x: 0, y: 0, width: 400, height: 210)
        panel.accessoryView = options
        let done: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            do { try Export.data(banner, ExportSettings.saved).write(to: url) } catch { NSApp.presentError(error) }
        }
        if let window = BannerExport.window { panel.beginSheetModal(for: window, completionHandler: done) }
        else { done(panel.runModal()) }
    }

    /// For checking exports with no window: BANNERAMA_EXPORT is the file, a PNG or a PDF by its
    /// ending; BANNERAMA_LOOK is paper or banner; BANNERAMA_CLEAR and BANNERAMA_SIZE as named.
    static func check(to path: String) {
        var b = Banner(mono: env["BANNERAMA_MONO"] != nil)
        if let t = env["BANNERAMA_TEXT"] { b.text = t }
        if let f = env["BANNERAMA_FONT"] { b.font = f }
        b = b.with(env)                      // a second line, its split and where it sits
        let url = URL(fileURLWithPath: path)
        let s = ExportSettings(look: env["BANNERAMA_LOOK"] == "banner" ? .bannerOnly : .onPaper,
                               clear: env["BANNERAMA_CLEAR"] != nil,
                               format: url.pathExtension.lowercased() == "pdf" ? .pdf : .png,
                               size: env["BANNERAMA_SIZE"].flatMap(ExportSize.init) ?? .medium)
        try? Export.data(b, s).write(to: url)
    }
}
#endif
