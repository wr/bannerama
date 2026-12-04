// Sharing a banner as a picture on an iPhone or iPad: what the share sheet is handed, the copy,
// and the export into Files. The Share menu and the choices are in Sources/Bannerama/ExportViews.swift.
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The banner as a PNG, made when the share sheet asks for it.
struct BannerPicture: Transferable {
    let banner: Banner
    let settings: ExportSettings
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { Export.png($0.banner, $0.settings) }
            .suggestedFileName { Export.fileName($0.banner) }
    }
}

/// Puts the picture on the clipboard. Copying selected words is separate, in the paper's own menu.
@MainActor func copyBannerPicture(_ banner: Banner) {
    UIPasteboard.general.setData(Export.png(banner, ExportSettings.saved.picture), forPasteboardType: UTType.png.identifier)
}

/// A finished export, on its way into Files.
struct ExportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.png, .pdf]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// The choices for an export, then the system's screen for choosing where in Files it goes.
struct ExportSheet: View {
    let banner: Banner
    @AppStorage("exportFormat") private var format = ExportFormat.png
    @State private var file: ExportFile?
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section { ExportPreview(banner: banner).listRowInsets(EdgeInsets()) }
                Section { ExportOptions(banner: banner) } footer: {
                    Text("A PNG is a picture. A PDF is one long page.")
                }
            }
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save to Files") {
                        file = ExportFile(data: Export.data(banner, ExportSettings.saved))
                        saving = true
                    }
                }
            }
            .fileExporter(isPresented: $saving, document: file, contentType: format.type,
                          defaultFilename: Export.fileName(banner)) { result in
                if case .success = result { dismiss() }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
