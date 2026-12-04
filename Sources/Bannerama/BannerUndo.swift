// Undo and Redo for every change to a banner: its words, font, fill, trim, pictures and ink, a
// ready-made banner, a Surprise. The changes go to the system's undo manager, so the Edit menu,
// Command-Z, a shake and the three-finger swipes all work, and on the Mac a change marks the
// window as edited.
//
// The window keeps changing the banner as it always has. `BannerUndo` watches it, and for each
// change tells the undo manager how to put the old banner back.
import SwiftUI

/// What one window remembers between changes.
final class BannerHistory {
    /// Set just before the app changes the banner by itself, as when a printer with no color
    /// turns the banner black and white. That change is not the person's to undo.
    var automatic = false
    /// The run of typing that the next keystroke may join: Undo takes back a word at a time,
    /// not a letter.
    private var run: (adding: Bool, caret: Int, space: Bool)?

    /// Ends the run of typing, so the next keystroke is a change of its own. The banner's file
    /// calls this when it is saved, so that typing after a save marks the window as edited.
    func cut() { run = nil }

    /// The banner an Undo or Redo has just put back. The window hears of that change a moment
    /// later, like any other, and must not note it a second time.
    private var replayed: Banner?

    /// The banner went from `old` to `new`, and the caret is now at `caret`.
    /// `swap` puts a banner in the window and gives back the one that was there.
    func changed(from old: Banner, to new: Banner, caret: Int, undo: UndoManager?, swap: @escaping (Banner) -> Banner) -> Replay? {
        if let replayed {
            self.replayed = nil
            if replayed == new { return old.text == new.text ? nil : Replay(caret: Self.endOfChange(old.text, new.text)) }
        }
        if automatic { automatic = false; return nil }
        guard let undo else { return nil }
        if joinsRun(old, new, caret) { return nil }
        note(old, was: new, undo: undo, swap: swap)
        return nil
    }

    /// Tells the undo manager how to go back to `old`. Going back notes the way forward again
    /// in the same way, to the banner that is there by then (a run of typing has grown since
    /// it was noted), which is how an Undo comes to have its Redo. `new` only names the change.
    private func note(_ old: Banner, was new: Banner, undo: UndoManager, swap: @escaping (Banner) -> Banner) {
        undo.registerUndo(withTarget: self) { history in
            history.run = nil
            history.replayed = old
            let there = swap(old)
            history.note(there, was: old, undo: undo, swap: swap)
        }
        undo.setActionName(Self.name(old, new))
    }

    /// After an Undo or Redo that changed the words: where the caret goes.
    struct Replay { let caret: Int }

    /// Whether this change is one more letter typed, or one more deleted, in the same word as
    /// the last. If so the undo already noted for the run covers it.
    private func joinsRun(_ old: Banner, _ new: Banner, _ caret: Int) -> Bool {
        var same = old; same.text = new.text
        let o = old.text.count, n = new.text.count
        guard same == new, abs(n - o) == 1 else { run = nil; return false }
        let adding = n > o
        let chars = Array(new.text)
        let space = adding && caret > 0 && caret <= chars.count && chars[caret - 1] == " "
        defer { run = (adding, caret, space) }
        guard let run, run.adding == adding else { return false }
        if adding { return caret == run.caret + 1 && !(run.space && !space) }   // a new word starts a new run
        return caret == run.caret - 1 || caret == run.caret                     // Delete, or Forward Delete
    }

    /// The change by name, for the Edit menu: "Undo Font".
    static func name(_ old: Banner, _ new: Banner) -> String {
        func only<T>(_ part: WritableKeyPath<Banner, T>) -> Bool {
            var b = old; b[keyPath: part] = new[keyPath: part]
            return b == new
        }
        if only(\.text) { return "Typing" }
        if only(\.font) { return "Font" }
        if only(\.fill) { return "Fill" }
        if only(\.trim) { return "Trim" }
        if only(\.left) || only(\.right) { return "Picture" }
        if only(\.mono) { return "Ink" }
        return old.text == new.text ? "New Look" : "Banner"
    }

    /// Where the part of `new` that differs from `old` ends.
    static func endOfChange(_ old: String, _ new: String) -> Int {
        let o = Array(old), n = Array(new)
        var tail = 0
        while tail < o.count, tail < n.count, o[o.count - 1 - tail] == n[n.count - 1 - tail] { tail += 1 }
        return n.count - tail
    }
}

/// Put on the window: notes every change to the banner with the undo manager.
struct BannerUndo: ViewModifier {
    @Binding var banner: Banner
    @Binding var caret: Int
    @Binding var anchor: Int?
    let history: BannerHistory
    @Environment(\.undoManager) private var undo

    func body(content: Content) -> some View {
        content.onAppear { if anchor == nil { caret = banner.text.count } }   // an opened banner: the caret after its last letter
        .onChange(of: banner, initial: true) { old, new in
            if env["BANNERAMA_DEBUG"] != nil {       // for checking Undo with no screen: each banner as it changes
                print("BANNER \(String(decoding: (try? JSONEncoder().encode(new)) ?? Data(), as: UTF8.self)) undo=\(undo?.canUndo ?? false) redo=\(undo?.canRedo ?? false)")
                fflush(stdout)
            }
            guard old != new else { return }
            let banner = $banner
            let swap: (Banner) -> Banner = { let was = banner.wrappedValue; banner.wrappedValue = $0; return was }
            if let replay = history.changed(from: old, to: new, caret: caret, undo: undo, swap: swap) {
                anchor = nil; caret = replay.caret
            }
        }
    }
}
