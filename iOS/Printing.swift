// Printing from an iPhone or iPad. The system's print screen chooses the printer, and the banner
// follows the paper that printer has: one long strip on continuous or roll paper, sideways
// sheets to trim and tape on anything else.
import UIKit

/// How the banner goes on a roll whose paper is `width` points across and prints `printable`
/// points of that. A roll as wide as fanfold is taken to be fanfold in an ImageWriter.
func rollPlan(_ layout: Layout, width: CGFloat, printable: CGFloat) -> PrintPlan {
    if width < 611.5 { return .onRoll(layout, width: width, printable: printable) }
    if width < 700, case .strip(let page, let s, let start, _) = PrintPlan.onFanfold(layout) {
        return .strip(page: CGSize(width: width, height: page.height), scale: s, start: start, fanfold: true)
    }
    return .strip(page: CGSize(width: width, height: layout.length * 72 + 36), scale: 1, start: 0.25, fanfold: false)
}

/// Draws the banner's pages for whatever paper the print screen settles on.
final class BannerRenderer: UIPrintPageRenderer {
    let layout: Layout
    /// The strip worked out when the printer asked how long to cut its roll.
    var strip: PrintPlan?
    /// The plan the last page count was worked out from.
    private(set) var used: PrintPlan?
    /// The print screen has gone, so the pages drawn now are for the printer, not the preview.
    var printing = false

    init(_ layout: Layout) { self.layout = layout; super.init() }

    /// The plan for the paper as it is now, and whether the banner runs down the page (the page
    /// is upright, so the drawing is turned) or across it.
    var plan: (plan: PrintPlan, turned: Bool) {
        let p = paperRect, b = printableRect
        if let strip, let page = strip.stripPage {
            if abs(page.width - p.width) < 2, abs(page.height - p.height) < 2 { return (strip, true) }
            if abs(page.width - p.height) < 2, abs(page.height - p.width) < 2 { return (strip, false) }
        }
        var margin: CGFloat = 18
        if b.width > 72, b.height > 72 {
            margin = max(margin, b.minX - p.minX, b.minY - p.minY, p.maxX - b.maxX, p.maxY - b.maxY)
        }
        margin = min(54, margin.rounded(.up))
        let long = max(p.width, p.height), short = min(p.width, p.height)
        return (.onSheets(layout, paper: CGSize(width: long, height: short), margin: margin, name: paperName(long, short)),
                p.height > p.width)
    }

    override var numberOfPages: Int {
        let p = plan.plan
        used = p
        if case .sheets(_, _, _, let pages, _) = p { return pages }
        return 1
    }

    override func drawPage(at pageIndex: Int, in printableRect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let (plan, turned) = self.plan
        let p = paperRect
        ctx.saveGState()
        ctx.translateBy(x: p.minX, y: p.minY)
        // from here x runs along the banner and y down it; turned, the banner's top is at the right edge
        if turned { ctx.translateBy(x: p.width, y: 0); ctx.rotate(by: .pi / 2) }
        // A strip on a page that lies sideways is turned onto the roll by the print screen, and
        // it turns it so the banner's end would come out first. So for the printer, not for the
        // preview, the strip is drawn the other way round and comes out from its start.
        if !turned, printing, case .strip = plan { ctx.translateBy(x: p.width, y: p.height); ctx.rotate(by: .pi) }
        let across = turned ? p.width : p.height
        var ribbon = false
        switch plan {
        case .strip(_, let s, let start, let fanfold):
            ctx.translateBy(x: start * 72, y: (across - layout.height * 72 * s) / 2)
            ctx.scaleBy(x: 72 * s, y: 72 * s)
            ribbon = fanfold
        case .sheets(let paper, let m, let s, _, _):
            let slice = paper.width - 2 * m
            ctx.clip(to: CGRect(x: m, y: m, width: slice, height: across - 2 * m))
            ctx.translateBy(x: m - CGFloat(pageIndex) * slice, y: (across - layout.height * 72 * s) / 2)
            ctx.scaleBy(x: 72 * s, y: 72 * s)
        }
        ctx.setShouldAntialias(false)
        // An ImageWriter's ribbon is sent its pure inks, which look garish on a screen, so the
        // preview keeps the colors the app shows; every other printer gets those colors too.
        layout.draw(in: ctx, forPrint: ribbon && printing)
        ctx.restoreGState()
    }
}

/// A sheet's everyday name from its size in points, long side first.
func paperName(_ long: CGFloat, _ short: CGFloat) -> String {
    for (name, l, s) in [("Letter", 792.0, 612.0), ("A4", 842.0, 595.0), ("Legal", 1008.0, 612.0), ("Tabloid", 1224.0, 792.0), ("A3", 1191.0, 842.0)]
    where abs(long - l) < 3 && abs(short - s) < 3 { return name }
    return "Paper"
}

/// One trip to the print screen.
final class PrintJob: NSObject, UIPrintInteractionControllerDelegate {
    let renderer: BannerRenderer
    let strips: Bool            // print one long strip where the printer has continuous or roll paper
    init(_ layout: Layout, strips: Bool) { renderer = BannerRenderer(layout); self.strips = strips }
    @MainActor static var current: PrintJob?

    /// The print screen offers the printer's papers. Left to itself it takes Letter even when the
    /// printer has continuous paper, so the strip is asked for here, unless sheets were chosen.
    func printInteractionController(_ c: UIPrintInteractionController, choosePaper list: [UIPrintPaper]) -> UIPrintPaper {
        let rolls = list.filter(PrintJob.isRoll)
        if strips, let roll = rolls.first { return roll }
        let sheets = list.filter { !PrintJob.isRoll($0) }
        return UIPrintPaper.bestPaper(forPageSize: CGSize(width: 612, height: 792), withPapersFrom: sheets.isEmpty ? list : sheets)
    }
    /// Continuous or roll paper: the print screen gives it a "roll" name and a length far past
    /// any cut sheet's.
    static func isRoll(_ paper: UIPrintPaper) -> Bool {
        let size = paper.paperSize
        return String(describing: paper).contains("roll_") || size.height > 3 * size.width
    }

    /// The print screen draws its preview pages as jobs of their own, so a job starting says
    /// nothing. The pages are drawn once more for the printer after the screen has gone.
    func printInteractionControllerWillDismissPrinterOptions(_ c: UIPrintInteractionController) { renderer.printing = true }

    /// A printer with a roll asks how much to cut off: the banner's length.
    func printInteractionController(_ c: UIPrintInteractionController, cutLengthFor paper: UIPrintPaper) -> CGFloat {
        let plan = rollPlan(renderer.layout, width: paper.paperSize.width, printable: paper.printableRect.width)
        renderer.strip = plan
        return plan.stripPage?.height ?? paper.paperSize.height
    }
}

/// Opens the system's print screen for the banner. With `strips` it goes on continuous or roll
/// paper as one strip where the printer has that; without, always on sheets. `done` gets the
/// plan that was printed, or nil if nothing was.
@MainActor func printBanner(_ banner: Banner, strips: Bool, done: @escaping (PrintPlan?) -> Void) {
    let job = PrintJob(Layout(banner), strips: strips)
    let info = UIPrintInfo.printInfo()
    info.jobName = banner.text
    info.outputType = banner.mono ? .grayscale : .general
    info.orientation = .landscape
    let c = UIPrintInteractionController.shared
    c.printInfo = info
    c.printPageRenderer = job.renderer
    c.delegate = job
    PrintJob.current = job
    c.present(animated: true) { _, completed, _ in
        done(completed ? job.renderer.used : nil)
        PrintJob.current = nil
    }
}

/// The print pages as a PDF, with no printer and no print screen, for checking them. `roll` is a
/// roll that wide; otherwise `paper` is a cut sheet as the printer holds it.
@MainActor func writePages(_ banner: Banner, paper: CGSize, margin: CGFloat, roll: Bool, to url: URL) {
    let renderer = BannerRenderer(Layout(banner))
    var page = CGRect(origin: .zero, size: paper)
    if roll {
        let plan = rollPlan(renderer.layout, width: paper.width, printable: paper.width - 2 * margin)
        renderer.strip = plan
        page.size = plan.stripPage ?? paper
    }
    renderer.printing = true
    renderer.setValue(NSValue(cgRect: page), forKey: "paperRect")
    renderer.setValue(NSValue(cgRect: page.insetBy(dx: margin, dy: roll ? 0 : margin)), forKey: "printableRect")
    UIGraphicsBeginPDFContextToFile(url.path, page, nil)
    for i in 0..<renderer.numberOfPages {
        UIGraphicsBeginPDFPage()
        renderer.drawPage(at: i, in: renderer.printableRect)
    }
    UIGraphicsEndPDFContext()
}
