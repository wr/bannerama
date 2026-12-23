// Saving and opening: a banner comes back from its file the same, files from other versions
// still open, and Undo steps back through changes in order.
import XCTest
import ImageIO
@testable import Bannerama

final class BannerFileTests: XCTestCase {
    func json(_ s: String) -> Data { s.data(using: .utf8)! }

    func testEveryReadyMadeComesBackTheSame() throws {
        for banner in Banner.allReadyMade {
            XCTAssertEqual(try BannerFile.banner(from: BannerFile.data(for: banner)), banner)
        }
    }

    func testEveryFillTrimAndPictureComesBackTheSame() throws {
        for fill in Fill.all {
            for mono in [false, true] {
                let b = Banner(text: "Fill \"é\" 🎉", font: "Georgia-Bold", fill: fill, trim: .none, left: nil, right: "Star", mono: mono)
                XCTAssertEqual(try BannerFile.banner(from: BannerFile.data(for: b)), b)
            }
        }
        for trim in Trim.allCases {
            let b = Banner(text: "", trim: trim, left: nil, right: nil)
            XCTAssertEqual(try BannerFile.banner(from: BannerFile.data(for: b)), b)
        }
        for name in Art.pictureNames {
            let b = Banner(left: name, right: nil)
            XCTAssertEqual(try BannerFile.banner(from: BannerFile.data(for: b)), b)
        }
    }

    func testFillNamesAreAllDifferent() {
        XCTAssertEqual(Set(Fill.all.map(\.name)).count, Fill.all.count)
    }

    func testTheSameBannerMakesTheSameFile() throws {
        XCTAssertEqual(try BannerFile.data(for: Banner()), try BannerFile.data(for: Banner()))
    }

    func testTheFileIsWhatTheNotesSay() throws {
        let b = Banner(text: "Go Team!", font: "Impact", fill: .solid(.orange), trim: .stripes, left: "Star", right: nil, mono: true)
        let top = try JSONSerialization.jsonObject(with: BannerFile.data(for: b)) as! [String: Any]
        XCTAssertEqual(top["format"] as? String, "bannerama")
        XCTAssertEqual(top["version"] as? Int, 1)
        let saved = top["banner"] as! [String: Any]
        XCTAssertEqual(saved["text"] as? String, "Go Team!")
        XCTAssertEqual(saved["font"] as? String, "Impact")
        XCTAssertEqual(saved["fill"] as? String, "Orange")
        XCTAssertEqual(saved["trim"] as? String, "Candy Stripe")
        XCTAssertEqual(saved["left"] as? String, "Star")
        XCTAssertTrue(saved["right"] is NSNull)
        XCTAssertEqual(saved["mono"] as? Bool, true)
    }

    func testAKeyItDoesNotKnowIsSkippedAndAMissingKeyTakesTheUsualValue() throws {
        // from a later version: more keys, at both levels; and no "trim" or "mono"
        let b = try BannerFile.banner(from: json("""
            { "format": "bannerama", "version": 7, "app": "Bannerama 3.0", "pages": [1, 2],
              "banner": { "text": "Hello", "font": "Impact", "fill": "Blue", "left": null, "right": "Star",
                          "shape": "Arch", "effect": "3-D", "sparkle": { "amount": 3 } } }
            """))
        XCTAssertEqual(b, Banner(text: "Hello", font: "Impact", fill: .solid(.cyan), trim: Banner().trim, left: nil, right: "Star", mono: Banner().mono))
    }

    /// The app opens onto this one, and so do New Banner and a Mac's new window.
    func testANewBannerIsBlank() throws {
        let b = BannerDocument().banner
        XCTAssertTrue(b.isBlank)
        XCTAssertEqual(b.trim, .none)
        XCTAssertNil(b.left); XCTAssertNil(b.right)
        XCTAssertEqual(try BannerFile.banner(from: BannerFile.data(for: b)), b)     // saved blank, opened blank
    }

    func testAnEmptyBannerIsANewBanner() throws {
        XCTAssertEqual(try BannerFile.banner(from: json(#"{ "banner": {} }"#)), Banner())
    }

    func testAValueItCannotReadTakesTheUsualValue() throws {
        let b = try BannerFile.banner(from: json("""
            { "format": "bannerama", "version": 1,
              "banner": { "text": "Hi", "fill": "Glitter", "trim": 12, "mono": "yes", "left": ["Cake"] } }
            """))
        XCTAssertEqual(b, Banner(text: "Hi"))
    }

    func testNoPictureIsNotAMissingPicture() throws {
        let none = try BannerFile.banner(from: json(#"{ "banner": { "left": null } }"#))
        XCTAssertNil(none.left)
        XCTAssertEqual(none.right, Banner().right)
    }

    func testSomethingElseIsNotABanner() {
        XCTAssertThrowsError(try BannerFile.banner(from: json("Happy Birthday")))
        XCTAssertThrowsError(try BannerFile.banner(from: json(#"{ "name": "package", "version": 1 }"#)))
        XCTAssertThrowsError(try BannerFile.banner(from: json(#"{ "format": "something else", "banner": {} }"#)))
    }

    func testABannerSavedWithTheOldFontNamesOpensInTheNewFonts() {
        XCTAssertEqual(BitFonts.all.count, 11)
        XCTAssertEqual(BitFonts.pictureGroups.map(\.name), ["Nile", "Bayou"])
        let old = Banner(text: "Hi", font: "BIT:Chicago", left: "Cairo 3", right: "Mobile 5").fitted()
        XCTAssertEqual(old.font, "BIT:Windy")
        XCTAssertEqual(old.left, "Nile 3")
        XCTAssertEqual(old.right, "Bayou 5")
        XCTAssertEqual(Banner(font: "Georgia-Bold", left: "Cake", right: nil).fitted().left, "Cake")
    }

    func testAFontOrPictureThisDeviceLacksGivesWay() throws {
        let b = try BannerFile.open(json(#"{ "banner": { "font": "NoSuchFont-Bold", "left": "Hovercraft", "right": "Star" } }"#))
        XCTAssertEqual(b.font, Banner().font)
        XCTAssertNil(b.left)
        XCTAssertEqual(b.right, "Star")
    }

    // MARK: Undo

    /// A window's banner, with the undo manager watching it as `BannerUndo` does. As in the app,
    /// the undo manager makes one step of each turn of the run loop, and the window hears of a
    /// change only after it is made, an Undo's included.
    final class Desk {
        var banner = Banner(text: "")
        var caret = 0
        let history = BannerHistory()
        let undo = UndoManager()

        func change(_ make: (inout Banner) -> Void) {
            let old = banner
            make(&banner)
            hear(old)
        }
        func hear(_ old: Banner) {
            if old != banner {
                let replay = history.changed(from: old, to: banner, caret: caret, undo: undo) { [unowned self] b in
                    let was = self.banner
                    self.banner = b
                    return was
                }
                if let replay { caret = replay.caret }
            }
            RunLoop.current.run(until: Date())
        }
        func back() { let old = banner; undo.undo(); hear(old) }
        func again() { let old = banner; undo.redo(); hear(old) }
        func type(_ s: String) {
            for ch in s { caret += 1; change { $0.text.append(ch) } }
        }
    }

    func testUndoStepsBackThroughAFontASurpriseAndTypingInOrder() {
        let d = Desk()
        d.type("Hello")
        let typed = d.banner
        d.change { $0.font = "Impact" }
        let fonted = d.banner
        XCTAssertEqual(d.undo.undoActionName, "Font")
        d.change { $0 = $0.surprised() }
        let surprised = d.banner
        XCTAssertEqual(d.undo.undoActionName, "New Look")
        d.type(" there")
        let last = d.banner
        XCTAssertEqual(last.text, "Hello there")

        d.back(); XCTAssertEqual(d.banner.text, "Hello "); XCTAssertEqual(d.caret, 6)   // a word at a time
        d.back(); XCTAssertEqual(d.banner, surprised)
        d.back(); XCTAssertEqual(d.banner, fonted)
        d.back(); XCTAssertEqual(d.banner, typed)
        d.back(); XCTAssertEqual(d.banner, Banner(text: ""))
        XCTAssertFalse(d.undo.canUndo)

        d.again(); XCTAssertEqual(d.banner, typed); XCTAssertEqual(d.caret, 5)
        d.again(); XCTAssertEqual(d.banner, fonted)
        d.again(); XCTAssertEqual(d.banner, surprised)
        d.again(); d.again(); XCTAssertEqual(d.banner, last)
        XCTAssertFalse(d.undo.canRedo)
    }

    func testTypingAfterASaveIsAChangeOfItsOwn() {
        let d = Desk()
        d.type("Hel")
        d.history.cut()                      // what saving does
        d.undo.removeAllActions()
        d.type("lo")
        XCTAssertTrue(d.undo.canUndo)
        d.back(); XCTAssertEqual(d.banner.text, "Hel")
    }

    func testAChangeTheAppMakesItselfIsNotUndone() {
        let d = Desk()
        d.history.automatic = true
        d.change { $0.mono = true }
        XCTAssertFalse(d.undo.canUndo)
        d.change { $0.trim = .dots }
        XCTAssertTrue(d.undo.canUndo)
    }

    func testChangesHaveNames() {
        let b = Banner()
        func name(_ make: (inout Banner) -> Void) -> String { var n = b; make(&n); return BannerHistory.name(b, n) }
        XCTAssertEqual(name { $0.text = "x" }, "Typing")
        XCTAssertEqual(name { $0.fill = .solid(.black) }, "Fill")
        XCTAssertEqual(name { $0.trim = .none }, "Trim")
        XCTAssertEqual(name { $0.right = nil }, "Picture")
        XCTAssertEqual(name { $0.mono = true }, "Ink")
        XCTAssertEqual(name { $0 = Banner.allReadyMade[1] }, "Banner")
    }

    /// The saved file is a picture any program can show, with the banner inside it.
    func testTheFileIsAPictureWithTheBannerInside() throws {
        var b = Banner(); b.text = "Welcome Home"; b.text2 = "Sam"
        let file = try BannerFile.file(for: b)
        XCTAssertEqual(try BannerFile.banner(from: file), b)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(file as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.png")
        let picture = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertGreaterThan(picture.width, picture.height)
        XCTAssertEqual(try BannerFile.file(for: b), file)           // the same banner, the same file
    }

    func testAPictureWithNoBannerInsideIsNotABanner() throws {
        let plain = Export.png(Banner(), ExportSettings(look: .onPaper, size: .small))
        XCTAssertNil(PNGChunk.find(in: plain))
        XCTAssertThrowsError(try BannerFile.banner(from: plain))
    }

    func testTheChecksumIsThePNGOne() {
        XCTAssertEqual(PNGChunk.crc(Array("IEND".utf8)), 0xAE42_6082)
    }
}
