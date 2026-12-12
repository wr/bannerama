// The banner as a file's icon. A `.bannerama` file is a PNG of the banner on its paper (see
// BannerFile.swift), but Finder and Files only draw the picture for types they know as pictures,
// not for ours, so they show a blank page. This extension hands them that picture.
//
// It is the same file for the Mac (built by Tools/bundle.sh) and for iPhone and iPad (the
// BanneramaThumbnail target in project.yml). It reads the picture alone, so it needs none of the
// app's code.
import CoreGraphics
import Foundation
import ImageIO
import QuickLookThumbnailing

final class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(for request: QLFileThumbnailRequest,
                                   _ handler: @escaping (QLThumbnailReply?, Error?) -> Void) {
        // a file from the first builds is the JSON alone, with no picture: it keeps the plain icon
        guard let source = CGImageSourceCreateWithURL(request.fileURL as CFURL, nil),
              let picture = CGImageSourceCreateImageAtIndex(source, 0, nil),
              picture.width > 0, picture.height > 0 else {
            handler(nil, CocoaError(.fileReadCorruptFile))
            return
        }
        // the whole banner, as large as fits
        let width = CGFloat(picture.width), height = CGFloat(picture.height)
        let fit = min(request.maximumSize.width / width, request.maximumSize.height / height)
        let size = CGSize(width: max(1, (width * fit).rounded()), height: max(1, (height * fit).rounded()))
        // the letters are pixels: made larger they stay sharp, made smaller they are smoothed
        let sharp = fit * request.scale >= 1
        handler(QLThumbnailReply(contextSize: size) { context in
            // the context is `size` times the screen's scale, and may come unscaled: fill all of it
            let all = CGRect(x: 0, y: 0, width: context.width, height: context.height)
            context.interpolationQuality = sharp ? .none : .high
            context.draw(picture, in: all.applying(context.ctm.inverted()))
            return true
        }, nil)
    }
}
