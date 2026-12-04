// Saving and opening on iPhone and iPad. The app still opens straight onto a banner, the one
// that was there last time. The Files menu starts a new one, opens one from Files and saves
// this one to Files; a banner file tapped in Files or Mail opens here too. Opening and New can
// be undone like any other change, so the banner that was there is never lost.
import SwiftUI
import UniformTypeIdentifiers

/// The banner on screen, kept between launches.
enum WorkingBanner {
    static var url: URL {
        URL.applicationSupportDirectory.appending(path: "Current.\(BannerFile.ending)")
    }
    /// The banner from last time, or a new one. BANNERAMA_TEXT and BANNERAMA_MONO, for checking,
    /// always start a new one.
    static func load() -> Banner {
        if env["BANNERAMA_TEXT"] != nil || env["BANNERAMA_MONO"] != nil { return .fresh }
        guard let data = try? Data(contentsOf: url), let b = try? BannerFile.open(data) else { return .fresh }
        return b
    }
    static func keep(_ banner: Banner) {
        guard let data = try? BannerFile.data(for: banner) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

/// Put on the window: the Files menu, and what it opens.
struct BannerFiles: ViewModifier {
    let banner: Banner
    let show: (Banner) -> Void               // puts a banner on screen in place of this one
    @State private var opening = false
    @State private var saving = false
    @State private var exporting = false
    @State private var problem: String?
    @Environment(\.undoManager) private var undo

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button("New Banner", systemImage: "plus") { show(.fresh) }
                            .keyboardShortcut("n")
                        Button("Open…", systemImage: "folder") { opening = true }
                            .keyboardShortcut("o")
                        Button("Save to Files…", systemImage: "square.and.arrow.down") { saving = true }
                            .keyboardShortcut("s")
                        Button("Export as a Picture…", systemImage: "arrow.down.doc") { exporting = true }
                        Button("Copy as Picture", systemImage: "doc.on.doc") { copyBannerPicture(banner) }
                        Divider()
                        Button("Undo", systemImage: "arrow.uturn.backward") { undo?.undo() }
                            .disabled(!(undo?.canUndo ?? false))
                        Button("Redo", systemImage: "arrow.uturn.forward") { undo?.redo() }
                            .disabled(!(undo?.canRedo ?? false))
                    } label: { Label("Files", systemImage: "folder") }
                }
            }
            .fileImporter(isPresented: $opening, allowedContentTypes: [.banneramaBanner]) { result in
                if case .success(let url) = result { open(url) }
            }
            // on a view of its own: two file screens on one view get in each other's way
            .background {
                Color.clear.fileExporter(isPresented: $saving, document: BannerDocument(banner), contentType: .banneramaBanner,
                                         defaultFilename: banner.text.isEmpty ? "Banner" : banner.text) { result in
                    if case .failure(let error) = result { problem = error.localizedDescription }
                }
            }
            .sheet(isPresented: $exporting) { ExportSheet(banner: banner) }
            .onOpenURL { open($0) }
            .onChange(of: banner) { WorkingBanner.keep(banner) }
            .alert("The banner could not be opened", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") { }
            } message: { Text(problem ?? "") }
    }

    func open(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            show(try BannerFile.open(Data(contentsOf: url)))
        } catch {
            problem = error.localizedDescription
        }
    }
}
