// A banner that is saved and opened. On the Mac each one has a window of its own, and the system
// gives it New, Open, Open Recent, Save, Save As, Duplicate, Revert and the question about
// unsaved changes. On iPhone and iPad it is what goes to and comes from Files.
import SwiftUI
import UniformTypeIdentifiers

final class BannerDocument: ReferenceFileDocument {
    static let readableContentTypes = [UTType.banneramaBanner]

    @Published var banner: Banner
    let history = BannerHistory()

    init(_ banner: Banner = .fresh) { self.banner = banner }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw BannerFile.Problem.notABanner }
        banner = try BannerFile.open(data)
    }

    func snapshot(contentType: UTType) throws -> Banner {
        history.cut()
        return banner
    }

    func fileWrapper(snapshot: Banner, configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try BannerFile.data(for: snapshot))
    }
}

extension Banner {
    /// A new banner. BANNERAMA_TEXT and BANNERAMA_MONO set its words and ink, for checking.
    static var fresh: Banner {
        var b = Banner(mono: env["BANNERAMA_MONO"] != nil)
        if let t = env["BANNERAMA_TEXT"] { b.text = t }
        return b.with(env)
    }
}
