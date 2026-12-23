// Saving and opening on iPhone and iPad. The app opens straight onto a blank banner. The
// Files menu starts a new one, opens one from Files and saves this one to Files; a banner file
// tapped in Files or Mail opens here too. Opening and New can be undone like any other change.
// A banner that is not saved to Files is gone once the app closes.
import SwiftUI
import UniformTypeIdentifiers

/// Version 1.0 kept the banner on screen in a file of the app's own and opened onto it again. The
/// app no longer does, but after an update that file may hold someone's only copy of a banner. The
/// Files menu offers it until the person deletes it: opening it does not save it anywhere else.
enum OldBanner {
    static var url: URL {
        URL.applicationSupportDirectory.appending(path: "Current.\(BannerFile.ending)")
    }
    /// Read once a launch: the window's views are made anew at every change.
    static let found: Banner? = {
        guard let data = try? Data(contentsOf: url), let b = try? BannerFile.open(data),
              b != .blank, b != Banner() else { return nil }      // nothing of the person's own in it
        return b
    }()
    static func delete() { try? FileManager.default.removeItem(at: url) }
}

/// Put on the window: the Files menu, and what it opens.
struct BannerFiles: ViewModifier {
    let banner: Banner
    let show: (Banner) -> Void               // puts a banner on screen in place of this one
    @State private var opening = false
    @State private var saving = false
    @State private var exporting = false
    @State private var problem: String?
    @State private var old = OldBanner.found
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
                        if let b = old {
                            Menu("Last Banner", systemImage: "clock.arrow.circlepath") {
                                Button("Open", systemImage: "folder") { show(b) }
                                Button("Delete", systemImage: "trash", role: .destructive) { old = nil; OldBanner.delete() }
                            }
                        }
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
