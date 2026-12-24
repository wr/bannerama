// The canvas under the paper on an iPhone or iPad. It takes the keyboard for the banner's words
// and the fingers that move the paper about.
import SwiftUI
import UIKit

/// Tap the paper to type, tap twice for a word and three times for everything, hold for Paste and
/// Copy. Swipe to slide the paper side to side and pinch to zoom. A trackpad's scroll and a keyboard's arrows
/// work too.
struct TypingSurface: UIViewRepresentable {
    let hasText: Bool
    let hasSelection: Bool
    let insert: (String) -> Void
    let command: (String) -> Void              // an editing command by its AppKit name, as `Typing.perform` takes
    let tap: (CGPoint, Int) -> Bool            // where, and how many taps; true when the tap was on the paper
    let pinch: (CGFloat, CGPoint) -> Void      // multiply the zoom by this, about this point
    let pan: (CGFloat, CGFloat) -> Bool        // move the paper by this many points; true when it is past an end
    let rest: () -> Void                       // the paper was let go or stopped sliding
    let focus: (Bool) -> Void
    var returnKey = UIReturnKeyType.done       // Next on the first line, for the second; Done on the last

    func makeUIView(context: Context) -> Surface { let v = Surface(); v.owner = self; return v }
    func updateUIView(_ v: Surface, context: Context) {
        v.owner = self
        if v.returnKeyType != returnKey { v.returnKeyType = returnKey; v.reloadInputViews() }
    }

    final class Surface: UIView, UIKeyInput, UIGestureRecognizerDelegate {
        var owner: TypingSurface?
        private var glide: CADisplayLink?
        private var speed = CGPoint.zero
        private var lastTap = (time: 0.0, at: CGPoint.zero, count: 0)
        private let menu = UIEditMenuInteraction(delegate: nil)

        // the keyboard: a banner is a sign, so nothing is corrected; Return goes to the second line, then is Done
        var autocorrectionType = UITextAutocorrectionType.no
        var spellCheckingType = UITextSpellCheckingType.no
        var smartQuotesType = UITextSmartQuotesType.no
        var smartDashesType = UITextSmartDashesType.no
        var autocapitalizationType = UITextAutocapitalizationType.sentences
        var returnKeyType = UIReturnKeyType.done

        override init(frame: CGRect) {
            super.init(frame: frame)
            addInteraction(menu)
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held))
            let drag = UIPanGestureRecognizer(target: self, action: #selector(dragged))
            drag.maximumNumberOfTouches = 2
            drag.allowedScrollTypesMask = .all
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
            for g in [tap, hold, drag, pinch] { g.delegate = self; addGestureRecognizer(g) }
            isAccessibilityElement = true
            accessibilityLabel = "Banner message"
            accessibilityTraits = .allowsDirectInteraction
        }
        required init?(coder: NSCoder) { fatalError() }

        override func willMove(toWindow w: UIWindow?) { if w == nil { stopGlide() } }

        // MARK: the keyboard

        override var canBecomeFirstResponder: Bool { true }
        override func becomeFirstResponder() -> Bool {
            let ok = super.becomeFirstResponder()
            if ok { owner?.focus(true) }
            return ok
        }
        override func resignFirstResponder() -> Bool {
            let ok = super.resignFirstResponder()
            if ok { owner?.focus(false) }
            return ok
        }
        var hasText: Bool { owner?.hasText ?? false }
        func insertText(_ text: String) {
            if text == "\n" { owner?.command("insertNewline:"); return }
            owner?.insert(text)
        }
        func deleteBackward() { owner?.command("deleteBackward:") }

        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            switch action {
            case #selector(copy(_:)), #selector(cut(_:)): return owner?.hasSelection ?? false
            case #selector(paste(_:)): return UIPasteboard.general.hasStrings
            case #selector(selectAll(_:)): return hasText
            case #selector(key(_:)): return true
            default: return super.canPerformAction(action, withSender: sender)
            }
        }
        override func copy(_ sender: Any?) { owner?.command("copy:") }
        override func cut(_ sender: Any?) { owner?.command("cut:") }
        override func selectAll(_ sender: Any?) { owner?.command("selectAll:") }
        override func paste(_ sender: Any?) {
            if let s = UIPasteboard.general.string { owner?.insert(s) }
        }

        // a keyboard's arrows and deletes, which a view that only takes keys does not get by itself
        // (plain Delete is not here: it comes to deleteBackward. UIKeyCommand.inputDelete is that key, not Forward Delete.)
        private static let keys: [(input: String, flags: UIKeyModifierFlags, command: String)] = {
            var keys: [(String, UIKeyModifierFlags, String)] = []
            for (input, side, end) in [(UIKeyCommand.inputLeftArrow, "Left", "Beginning"), (UIKeyCommand.inputRightArrow, "Right", "End")] {
                for (flags, extend) in [(UIKeyModifierFlags(), ":"), (.shift, "AndModifySelection:")] {
                    keys.append((input, flags, "move\(side)\(extend)"))
                    keys.append((input, flags.union(.alternate), "moveWord\(side)\(extend)"))
                    keys.append((input, flags.union(.command), "moveTo\(end)OfLine\(extend)"))
                }
            }
            keys += [(UIKeyCommand.inputUpArrow, [], "moveUp:"), (UIKeyCommand.inputDownArrow, [], "moveDown:"),
                     (UIKeyCommand.inputUpArrow, .shift, "moveUpAndModifySelection:"),
                     (UIKeyCommand.inputDownArrow, .shift, "moveDownAndModifySelection:"),
                     ("\u{8}", .alternate, "deleteWordBackward:"), ("\u{8}", .command, "deleteToBeginningOfLine:"),
                     ("\u{7F}", [], "deleteForward:"), (UIKeyCommand.inputEscape, [], "done")]
            return keys
        }()
        override var keyCommands: [UIKeyCommand]? {
            Surface.keys.map {
                let c = UIKeyCommand(input: $0.input, modifierFlags: $0.flags, action: #selector(key(_:)))
                c.wantsPriorityOverSystemBehavior = true
                return c
            }
        }
        @objc func key(_ c: UIKeyCommand) {
            guard let k = Surface.keys.first(where: { $0.input == c.input && $0.flags == c.modifierFlags }) else { return }
            if k.command == "done" { _ = resignFirstResponder() } else { owner?.command(k.command) }
        }

        // MARK: fingers

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        @objc private func tapped(_ g: UITapGestureRecognizer) {
            let p = g.location(in: self), now = CACurrentMediaTime()
            let again = now - lastTap.time < 0.4 && hypot(p.x - lastTap.at.x, p.y - lastTap.at.y) < 36
            lastTap = (now, p, again ? lastTap.count + 1 : 1)
            stopGlide()
            if owner?.tap(p, lastTap.count) == true { _ = becomeFirstResponder() } else { _ = resignFirstResponder() }
        }

        @objc private func held(_ g: UILongPressGestureRecognizer) {
            guard g.state == .began else { return }
            let p = g.location(in: self)
            if !isFirstResponder { guard owner?.tap(p, 1) == true else { return } }
            _ = becomeFirstResponder()
            menu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: p))
        }

        @objc private func dragged(_ g: UIPanGestureRecognizer) {
            switch g.state {
            case .began:
                stopGlide()
            case .changed:
                let t = g.translation(in: self)
                g.setTranslation(.zero, in: self)
                _ = owner?.pan(t.x, t.y)
            case .ended:
                // let go while moving, and the paper slides on and slows down
                speed = g.velocity(in: self)
                guard abs(speed.x) > 120 else { owner?.rest(); return }
                let link = CADisplayLink(target: self, selector: #selector(slide))
                link.add(to: .main, forMode: .common)
                glide = link
            case .cancelled, .failed:
                owner?.rest()
            default: break
            }
        }

        @objc private func slide(_ link: CADisplayLink) {
            let dt = link.targetTimestamp - link.timestamp
            let past = owner?.pan(speed.x * dt, speed.y * dt) ?? false
            // past an end it slows hard, then springs back: the bounce
            let slow = pow(past ? 0.96 : 0.997, dt * 1000)
            speed = CGPoint(x: speed.x * slow, y: speed.y * slow)
            if abs(speed.x) < (past ? 60 : 14) { stopGlide(); owner?.rest() }
        }

        private func stopGlide() { glide?.invalidate(); glide = nil }

        @objc private func pinched(_ g: UIPinchGestureRecognizer) {
            guard g.state == .changed else { if g.state == .began { stopGlide() }; return }
            owner?.pinch(g.scale, g.location(in: self))
            g.scale = 1
        }
    }
}
