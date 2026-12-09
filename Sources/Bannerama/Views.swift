// The pieces of the window that the Mac app and the iPhone and iPad app both use: the tiles in
// the choosers, the picture gallery, what sits on the paper and the desk under it.
import SwiftUI

// MARK: pictures of things, cached

@MainActor var sampleCache: [String: CGImage] = [:]
/// A small drawing, made once. It is drawn at two pixels to the point.
@MainActor func cached(_ key: String, _ make: () -> CGImage) -> Image {
    let cg: CGImage
    if let c = sampleCache[key] { cg = c } else { cg = make(); sampleCache[key] = cg }
    return Image(decorative: cg, scale: 2)
}

struct Tile: View {
    let image: Image?
    let label: String
    let selected: Bool
    var size: CGFloat = 44
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Group {
                if let image { image.resizable().interpolation(.none) }
                else { Image(systemName: "nosign").font(.system(size: size * 0.4)).foregroundStyle(.secondary) }
            }
            .frame(width: size, height: size)
            .background(Color(cgColor: Ink.paper))
            .clipShape(RoundedRectangle(cornerRadius: min(9, size * 0.24), style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: min(9, size * 0.24), style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.14), lineWidth: selected ? 2.5 : 1))
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Every picture in a scrolling gallery, for one end of the banner.
struct PictureGallery: View {
    @Binding var picture: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(Art.groups.enumerated()), id: \.offset) { g, group in
                    Text(group.name).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.top, g == 0 ? 0 : 4)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 8), count: 6), alignment: .leading, spacing: 8) {
                        if g == 0 {
                            Tile(image: nil, label: "No picture", selected: picture == nil) { picture = nil }
                        }
                        ForEach(group.pictures, id: \.self) { name in
                            Tile(image: cached("pic \(name)") { renderPicture(name, px: 88) }, label: name,
                                 selected: picture == name) { picture = name }
                        }
                    }
                }
            }
            .padding(14)
        }
        // as tall as this where there is room; on a small screen it shrinks and scrolls
        .frame(width: 6 * 44 + 5 * 8 + 28)
        .frame(minHeight: 180, idealHeight: 330, maxHeight: 330)
    }
}

/// One end of the banner: click or tap the picture there, or the empty spot beside the words, to
/// choose.
struct PictureSlot: View {
    @Binding var picture: String?
    let label: String
    let side: CGFloat
    @State private var open = false
    @State private var hover = false
    var body: some View {
        Button {
            #if os(iOS)
            // The keyboard goes first, so the pictures get the room it was taking. A popover that
            // opens while the keyboard is up keeps it up, so this waits for it to leave.
            if UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { open = true }
                return
            }
            #endif
            open = true
        } label: {
            ZStack {
                if picture == nil {
                    RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
                        .fill(Color.accentColor.opacity(hover || open ? 0.14 : 0.05))
                    RoundedRectangle(cornerRadius: side * 0.22, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(hover || open ? 0.9 : 0.45),
                                      style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    Image(systemName: "plus").font(.system(size: side * 0.42, weight: .semibold))
                        .foregroundStyle(Color.accentColor.opacity(hover || open ? 1 : 0.7))
                } else {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(hover || open ? 0.9 : 0), lineWidth: 2)
                        .padding(-5)
                }
            }
            .frame(width: side, height: side)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .popover(isPresented: $open, arrowEdge: .bottom) {
            PictureGallery(picture: $picture)
                .presentationCompactAdaptation(.popover)     // a popover on an iPhone too, not a sheet
        }
        .help(picture == nil ? "Add a picture at the \(label)" : "Change the picture at the \(label)")
        .accessibilityLabel("Picture at the \(label): \(picture ?? "none")")
    }
}

extension Animation {
    /// How the paper moves when typing changes its length. A spring, so quick typing runs
    /// together into one movement.
    static let paper = Animation.smooth(duration: 0.25)
}

/// The paper on the canvas, and what sits on it. When the paper gets longer or shorter in an
/// animation, its ends slide to their new places while the banner zooms. Animating the picture's
/// frame would not do: the new banner would start out squeezed into the old paper's shape.
struct GlidingPaper<Marks: View>: View, Animatable {
    let image: CGImage               // drawn on `shape.withSpare`
    let shape: PaperShape
    let marks: (CGFloat) -> Marks    // laid out at this many points to the inch, from the paper's corner
    private var scale: CGFloat       // points to the inch
    private var still: CGFloat       // where the paper's `still` place is, across the canvas
    private var top: CGFloat         // and the paper's top edge
    private var left: CGFloat        // and its two ends
    private var right: CGFloat

    /// `origin` is where the banner's top-left corner sits in the canvas.
    init(image: CGImage, shape: PaperShape, scale: CGFloat, origin: CGPoint, @ViewBuilder marks: @escaping (CGFloat) -> Marks) {
        self.image = image; self.shape = shape; self.scale = scale; self.marks = marks
        left = origin.x - shape.start * scale
        right = left + shape.length * scale
        still = left + shape.still * scale
        top = origin.y - shape.top * scale
    }

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>> {
        get { .init(.init(scale, still), .init(top, .init(left, right))) }
        set {
            scale = newValue.first.first; still = newValue.first.second
            top = newValue.second.first; left = newValue.second.second.first; right = newValue.second.second.second
        }
    }

    var body: some View {
        let corner = still - shape.still * scale                  // the paper's, at this moment's zoom
        let drawn = shape.withSpare, x = corner - PaperShape.spare * scale
        let height = shape.width * scale
        let from = max(left, x), to = max(from, min(right, x + drawn.length * scale))
        return ZStack(alignment: .topLeading) {
            Image(decorative: image, scale: 2)
                .resizable().interpolation(scale > 48 ? .none : .medium)
                .frame(width: drawn.length * scale, height: height)
                .offset(x: x - from)
                .frame(width: to - from, height: height, alignment: .topLeading)
                .clipped()
                .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
                .allowsHitTesting(false)
                .offset(x: from, y: top)
            marks(scale)
                .frame(width: shape.length * scale, height: height, alignment: .topLeading)
                .offset(x: corner, y: top)
        }
        .transaction { $0.animation = nil }                       // each moment is already worked out above
    }
}

/// What sits on the paper over the banner, laid out at `inch` points to the inch from the paper's
/// corner: the typing caret, the selection, and a spot at each end to choose a picture.
struct PaperMarks: View {
    let layout: Layout
    let paper: PaperShape
    let inch: CGFloat
    let text: String
    let caret: Int
    let anchor: Int?
    let typing: Bool                 // the paper has the keyboard
    @Binding var left: String?
    @Binding var right: String?
    var hint = "Type your banner"
    var line = 0                     // the line the caret is on

    var body: some View {
        let cell = layout.cell * inch
        let bx = paper.start * inch                                   // the banner's corner
        let by = paper.top * inch
        let band = layout.band(line)
        let bandY = by + CGFloat(band.top) * cell, bandH = CGFloat(band.rows) * cell
        let carets = band.carets
        func x(_ i: Int) -> CGFloat { bx + (carets.isEmpty ? 2 : carets[max(0, min(i, carets.count - 1))]) * cell }
        let caretW = max(2, min(4, cell * 0.9))
        let pic = CGFloat(layout.picCells) * cell
        let ghost = max(26, min(pic * 0.5, 44))
        return ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(hint)
                    .font(.callout.weight(.medium)).foregroundStyle(.white.opacity(0.85)).fixedSize()
                    .offset(x: max(0, x(0) - 8), y: paper.width * inch + 10)
                    .allowsHitTesting(false)
            }
            if let a = anchor, a != caret {
                Rectangle().fill(Color.accentColor.opacity(0.25))
                    .frame(width: abs(x(a) - x(caret)), height: bandH + 4)
                    .offset(x: min(x(a), x(caret)), y: bandY - 2)
                    .allowsHitTesting(false)
            }
            Caret(on: typing && (anchor == nil || anchor == caret))
                .frame(width: caretW, height: bandH)
                .offset(x: x(caret) - caretW / 2, y: bandY)
                .allowsHitTesting(false)
            // the two ends: on the picture when there is one, in the margin beside the words when not
            if left != nil {
                PictureSlot(picture: $left, label: "start", side: pic)
                    .offset(x: bx + 2 * cell, y: by + (layout.height * inch - pic) / 2)
            } else {
                PictureSlot(picture: $left, label: "start", side: ghost)
                    .offset(x: bx - ghost - 6, y: by + (layout.height * inch - ghost) / 2)
            }
            if right != nil {
                PictureSlot(picture: $right, label: "end", side: pic)
                    .offset(x: bx + CGFloat(layout.cols - 2 - layout.picCells) * cell, y: by + (layout.height * inch - pic) / 2)
            } else {
                PictureSlot(picture: $right, label: "end", side: ghost)
                    .offset(x: bx + layout.length * inch + 6, y: by + (layout.height * inch - ghost) / 2)
            }
        }
    }
}

/// The blinking bar where typing goes.
struct Caret: View {
    let on: Bool
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.53)) { t in
            let lit = Int(t.date.timeIntervalSinceReferenceDate / 0.53) % 2 == 0
            RoundedRectangle(cornerRadius: 1).fill(Color.accentColor).opacity(on && lit ? 1 : 0)
        }
    }
}

/// What the paper lies on: the gray check of the old Mac desktop, a few shades apart so it
/// stays quiet, and dark enough that white paper stands out.
struct Desk: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Rectangle().fill(ImagePaint(image: Desk.pattern(dark: scheme == .dark), scale: 1))
    }
    @MainActor static var cache: [Bool: CGImage] = [:]
    /// Two squares by two, each two points across.
    @MainActor static func pattern(dark: Bool) -> Image {
        if let cg = cache[dark] { return Image(decorative: cg, scale: 2).interpolation(.none) }
        let a: CGFloat = dark ? 0.17 : 0.52, b: CGFloat = dark ? 0.12 : 0.44
        let ctx = makeContext(width: 8, height: 8)
        for (i, j) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
            ctx.setFillColor(CGColor(srgbRed: (i + j) % 2 == 0 ? a : b, green: (i + j) % 2 == 0 ? a : b, blue: (i + j) % 2 == 0 ? a : b, alpha: 1))
            ctx.fill(CGRect(x: i * 4, y: j * 4, width: 4, height: 4))
        }
        let cg = ctx.makeImage()!
        cache[dark] = cg
        return Image(decorative: cg, scale: 2).interpolation(.none)
    }
}
