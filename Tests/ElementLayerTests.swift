#if canImport(UIKit)
import ImageIO
import PencilKit
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import SederNotebook

/// Text, notes and pictures under a hand, on the real canvas: a touch goes where a student means
/// it, what is typed and moved is kept, and one undo takes everything back in its order.
@MainActor
struct ElementLayerTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: UUID
    let page: UUID
    let defaults: UserDefaults
    /// The canvas has its window's undo manager; a test has no window.
    let manager = UndoManager()
    let view: NotebookCanvasView
    let canvas: PKCanvasView
    let handle = CanvasHandle()

    var things: ElementLayer { view.things }
    var objects: PageObjects { handle.objects }

    init() throws {
        let made = store.create(title: "סטטיסטיקה א")
        (notebook, page) = (made.id, made.pages[0].id)
        store.addPage(to: made.id)
        let name = "elements-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        view = NotebookCanvasView(store: store, notebookID: notebook, settings: defaults)
        canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first)
        view.history = { [manager] _ in manager }
        view.handle = handle
        view.things.pasteboard = .withUniqueName()
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        canvas.drawingPolicy = .pencilOnly
    }

    // MARK: A hand

    /// The step of the event that just passed closes, and the screen around has heard of it.
    private func turn() async throws { try await Task.sleep(for: .milliseconds(30)) }

    private func screen(_ x: CGFloat, _ y: CGFloat) -> CGPoint { things.onScreen(CGPoint(x: x, y: y), of: page) }

    private func tap(_ x: CGFloat, _ y: CGFloat) { things.tap(at: screen(x, y)) }

    /// A finger comes down at one place of the page and lifts at another; false when it held nothing.
    @discardableResult
    private func drag(from: CGPoint, to: CGPoint, lifts: Bool = true) -> Bool {
        guard things.take(at: screen(from.x, from.y)) else { return false }
        for part in [0.3, 0.7, 1] { things.drag(to: screen(from.x + (to.x - from.x) * part, from.y + (to.y - from.y) * part)) }
        if lifts { things.drop() }
        return true
    }

    private var typing: ElementTextView? { typed(in: things) }

    /// The keyboard's letters, one after the other, as the text view is asked about each.
    private func type(_ string: String) throws {
        let view = try #require(typing)
        for letter in string.map(String.init) where things.textView(view, shouldChangeTextIn: view.selectedRange, replacementText: letter) {
            view.insertText(letter)
        }
    }

    private func onPage(_ page: UUID? = nil) -> [PageElement] { store.elements(notebook: notebook, page: page ?? self.page) }

    private func strings() -> [String] { onPage().compactMap(\.text?.string) }

    /// PencilKit adds the stroke to the drawing and registers the step that takes it away.
    private func write() {
        let stroke = testInk(at: CGPoint(x: 100, y: 900)).strokes[0]
        func add() {
            manager.registerUndo(withTarget: canvas) { canvas in
                manager.registerUndo(withTarget: canvas) { _ in add() }
                canvas.drawing.strokes.removeLast()
            }
            canvas.drawing.strokes.append(stroke)
        }
        view.canvasViewDidBeginUsingTool(canvas)
        add()
        view.canvasViewDrawingDidChange(canvas)
        view.canvasViewDidEndUsingTool(canvas)
    }

    private func picture(_ frame: CGRect, _ width: Int = 400, _ height: Int = 200, red: CGFloat = 0.1, z: Int = 0) throws -> PageElement {
        PageElement(frame: frame, kind: .picture(PictureBody(file: try store.addPicture(try testPicture(width, height, red: red), notebook: notebook))), z: z)
    }

    /// `elements` lie on the page, and the canvas knows it, as when the notebook was opened with them.
    private func lay(_ elements: PageElement...) {
        store.save(elements, notebook: notebook, page: page)
        view.reload()
    }

    // MARK: Typing on the page

    @Test func aTapPutsATextThereAndWhatIsTypedIsKept() async throws {
        objects.insert(.text)
        #expect(objects.mode == .text && objects.doing == .nothing)
        tap(500, 300)
        #expect(objects.doing == .typing && onPage().isEmpty)
        try type("ממוצע ושונות")
        things.flush()
        #expect(strings() == ["ממוצע ושונות"])

        // Closed in the middle of a word, the page has all but the last moment of it.
        try type(" של X")
        tap(500, 700)
        #expect(objects.doing == .nothing && objects.mode == .ink && typing == nil)
        let element = try #require(onPage().first)
        #expect(onPage().count == 1 && element.text?.string == "ממוצע ושונות של X" && element.text?.rightToLeft == true)
        // It starts where the finger was, and its box ends where its letters do.
        #expect(abs(element.frame.maxX - 500) < 1 && element.frame.width < 300 && element.frame.minX > 200)
        #expect(element.frame.minY < 300 && element.frame.maxY > 300)

        // All of the typing is one step.
        try await turn()
        manager.undo()
        #expect(onPage().isEmpty && !manager.canUndo)
        manager.redo()
        #expect(onPage() == [element])
    }

    @Test func aTextNothingWasTypedInIsNotThere() async throws {
        for typed in ["", "  \n", "• "] {
            objects.insert(.text)
            tap(500, 300)
            try type(typed)
            things.flush()
            things.letGo()
            #expect(onPage().isEmpty && objects.doing == .nothing)
        }
        try await turn()
        #expect(!manager.canUndo)

        // One whose letters were all deleted goes, and comes back with one step.
        lay(PageElement(frame: CGRect(x: 100, y: 100, width: 200, height: 30), kind: .text(TextBody(string: "א"))))
        objects.mode = .text
        tap(290, 115)
        try #require(typing).deleteBackward()
        things.letGo()
        #expect(onPage().isEmpty && objects.mode == .text)
        try await turn()
        manager.undo()
        #expect(strings() == ["א"])
    }

    /// A tap chooses a figure and a second one writes in it; the figure grows only when it has to.
    @Test func lettersAreTypedInAFigure() async throws {
        let empty = PageElement(frame: CGRect(x: 200, y: 200, width: 240, height: 120), kind: .shape(ShapeBody(form: .rectangle)))
        lay(empty)
        tap(320, 260)
        #expect(objects.doing == .chosen && onPage() == [empty])
        tap(320, 260)
        #expect(objects.doing == .typing)
        things.letGo()
        try await turn()
        #expect(onPage() == [empty] && !manager.canUndo) // opened and left: nothing was done

        tap(320, 260)
        tap(320, 260)
        try type("ביקוש")
        things.flush()
        #expect(onPage().first?.letters?.string == "ביקוש")
        tap(320, 215) // beside the letters, in the figure: the typing goes on
        #expect(objects.doing == .typing)
        things.letGo()
        let written = try #require(onPage().first)
        #expect(written.frame == empty.frame && written.letters?.string == "ביקוש" && written.letters?.alignment == .middle)
        try await turn()

        things.letGo()
        tap(320, 260)
        things.perform(.write)
        try type(String(repeating: "\nשורה", count: 6))
        things.letGo()
        let grown = try #require(onPage().first)
        #expect(grown.frame.height > 150 && grown.frame.minY == 200 && grown.frame.width == 240)
        try await turn()
        manager.undo()
        #expect(onPage() == [written])
        manager.undo()
        #expect(onPage() == [empty])

        // Where a text was asked for, an empty figure is a place on the page like another.
        things.letGo()
        objects.insert(.text)
        tap(320, 260)
        try type("ליד")
        things.letGo()
        #expect(onPage().count == 2 && strings() == ["ליד"])
    }

    @Test func aTextOpenedAndLeftAsItWasIsNoStep() async throws {
        let long = "משפט ארוך עם mean ו־median שממשיך גם בשורה השנייה של התיבה"
        let element = PageElement(frame: CGRect(x: 100, y: 100, width: 240, height: 120), kind: .text(TextBody(string: long)))
        lay(element)
        tap(200, 120)
        #expect(objects.doing == .chosen)
        tap(200, 120)
        #expect(objects.doing == .typing)
        things.letGo()
        try await turn()
        #expect(onPage().first?.frame.width == 240 && strings() == [long])
        #expect(onPage().first?.frame.minX == 100)
    }

    @Test func theSideFollowsTheFirstLetterUntilItIsChosen() throws {
        objects.insert(.text)
        tap(500, 300)
        try type("1. ")
        #expect(objects.text?.rightToLeft == true)
        try type("Variance")
        #expect(objects.text?.rightToLeft == false)
        // It runs from the tap to the other side now.
        #expect(abs((objects.chosen?.frame.minX ?? 0) - 500) < 1)
        objects.write { $0.change { $0.rightToLeft = true } }
        try type(" b")
        #expect(objects.text?.rightToLeft == true)
        // The side a later line starts with changes nothing.
        try type("\nשונות")
        #expect(objects.text?.string == "1. Variance b\n2. שונות")
    }

    /// A box whose ground is seen is as wide as its letters, at every one of them.
    @Test func aBoxWithAGroundGrowsWithItsLetters() throws {
        objects.insert(.text)
        tap(500, 300)
        try type("אב")
        objects.write { $0.change { $0.changeGround { $0.colour = [1, 1, 0, 1] } } }
        let short = try #require(objects.chosen?.frame)
        #expect(short.width < 100)
        try type(" ועוד שלוש")
        let long = try #require(objects.chosen?.frame)
        #expect(long.width > short.width + 40 && abs(long.maxX - short.maxX) < 0.01 && long.height == short.height)
        things.letGo()
        #expect(onPage().first?.frame == long)
        // Opened again it goes on so, and its lines go on below at the page's end.
        tap(long.midX, long.midY)
        tap(long.midX, long.midY)
        typing?.selectedRange = NSRange(location: 12, length: 0)
        try type(String(repeating: " מילים", count: 40))
        let full = try #require(objects.chosen?.frame)
        #expect(full.height > long.height && full.minX > 0 && full.minX < 60)
        // Without the ground the letters stay where they are.
        objects.write { $0.change { $0.ground = nil } }
        #expect(abs((objects.chosen?.frame.maxX ?? 0) - (full.maxX - TextBody.notePadding)) < 0.01)
    }

    @Test func aBoxTheStudentMadeWideOrNarrowKeepsItsWidth() throws {
        for (width, string) in [(CGFloat(300), "אב"), (120, "ממוצע, חציון ושכיח הם מדדי מרכז")] {
            var text = TextBody(string: string)
            text.ground = TextBody.Ground(colour: [1, 1, 0, 1])
            lay(PageElement(frame: CGRect(x: 200, y: 100, width: width, height: 200), kind: .text(text)))
            tap(210, 110)
            tap(210, 110)
            try type("ג")
            #expect(objects.chosen?.frame.width == width)
            things.letGo()
            #expect(onPage().first?.frame.width == width && strings().first?.utf16.count == string.utf16.count + 1)
        }
    }

    @Test func theLastLookOfATextIsTheNextOnes() throws {
        objects.insert(.text)
        tap(500, 300)
        objects.write { $0.change { ($0.size, $0.colour) = (32, [0.8, 0.1, 0.1, 1]) } }
        try type("כותרת")
        things.letGo()
        objects.insert(.text)
        tap(500, 600)
        #expect(objects.text?.size == 32 && objects.text?.colour == [0.8, 0.1, 0.1, 1])
        things.letGo()
        things.addText("הודבק")
        #expect(onPage().last?.text?.size == 32)
    }

    @Test func boldAndUnderlineAreOfTheLettersChosen() throws {
        objects.insert(.text)
        tap(500, 300)
        try type("שלום mean")
        let text = try #require(typing)
        text.selectedRange = NSRange(location: 5, length: 4)
        text.toggleBold()
        #expect(objects.text?.bold == [TextBody.Span(start: 5, length: 4)] && objects.caret.bold)
        text.selectedRange = NSRange(location: 0, length: 4)
        #expect(objects.caret.bold == false)
        text.toggleUnderline()
        #expect(objects.text?.underlined == [TextBody.Span(start: 0, length: 4)] && objects.text?.bold == [TextBody.Span(start: 5, length: 4)])
        text.selectedRange = NSRange(location: 5, length: 4)
        text.toggleBold()
        #expect(objects.text?.bold == [])
        // With no letters chosen, the next ones.
        text.selectedRange = NSRange(location: 9, length: 0)
        text.toggleBold()
        #expect(objects.caret.bold)
        try type("ab")
        #expect(objects.text?.bold == [TextBody.Span(start: 9, length: 2)])
        // Hebrew letters too are bold when they are said to be, whatever font they come from.
        text.toggleBold()
        text.selectedRange = NSRange(location: 0, length: 4)
        text.toggleBold()
        #expect(objects.text?.bold == [TextBody.Span(start: 0, length: 4), TextBody.Span(start: 9, length: 2)])
        things.letGo()
        #expect(onPage().first?.text?.bold == [TextBody.Span(start: 0, length: 4), TextBody.Span(start: 9, length: 2)])
    }

    @Test func aListGoesOnAndABoxIsTickedWithATap() async throws {
        objects.insert(.text)
        tap(500, 300)
        try type("לקרוא")
        let text = try #require(typing)
        text.makeList(.checks)
        #expect(objects.caret.list == .checks && objects.text?.string == "☐ לקרוא")
        try type("\nלפתור\n")
        #expect(objects.text?.string == "☐ לקרוא\n☐ לפתור\n☐ ")
        try type("\n") // an empty line of a list ends it
        #expect(objects.text?.string == "☐ לקרוא\n☐ לפתור\n" && objects.caret.list == nil)
        text.selectedRange = NSRange(location: 3, length: 12)
        text.makeList(.numbers)
        #expect(objects.text?.string == "1. לקרוא\n2. לפתור\n")
        text.makeList(.numbers)
        #expect(objects.text?.string == "לקרוא\nלפתור\n")
        text.selectedRange = NSRange(location: 0, length: 0)
        text.makeList(.checks)
        things.letGo()
        try await turn()

        let element = try #require(onPage().first), body = try #require(element.text)
        let box = TextLayout(body, width: element.frame.width).rect(of: NSRange(location: 0, length: 1))
        tap(element.frame.minX + box.midX, element.frame.minY + box.midY)
        #expect(strings() == ["☑ לקרוא\nלפתור\n"] && objects.doing == .nothing)
        try await turn()
        manager.undo()
        #expect(strings() == ["☐ לקרוא\nלפתור\n"])
    }

    /// While a text is open its own steps come first; then it is closed, and the page's follow.
    @Test func undoWhileTypingTakesBackLetters() async throws {
        lay(PageElement(frame: CGRect(x: 100, y: 100, width: 300, height: 30), kind: .text(TextBody(string: "שונות"))))
        tap(390, 115)
        tap(390, 115)
        let text = try #require(typing)
        #expect(text.undoManager != nil && text.undoManager !== manager)
        #expect(!manager.canUndo)
        view.undo() // no letter was typed: the text is closed
        #expect(objects.doing == .nothing && strings() == ["שונות"])
    }

    // MARK: Notes

    @Test func aNoteLandsWhereTheStudentLooksReadyToTypeIn() async throws {
        objects.insert(.note(.green))
        #expect(objects.doing == .typing && objects.chosen?.isNote == true)
        let landed = try #require(onPage().first)
        #expect(landed.text?.note == .green && landed.frame.width == 200 && landed.frame.height == 200)
        let onScreen = things.onScreen(ElementGeometry.centre(of: landed.frame), of: page)
        #expect(abs(onScreen.x - 590) < 1 && (200...500).contains(onScreen.y))
        // A note that is empty is still a note; its colour changes; a second one lies beside it.
        things.letGo()
        #expect(onPage() == [landed])
        objects.insert(.note(.blue))
        try type("שאלה למרצה")
        things.letGo()
        #expect(onPage().count == 2 && onPage()[1].frame.minX == landed.frame.minX + ElementLayer.aside)
        #expect(onPage()[1].frame.height == 200)
        try await turn()
        // The pencil writes over it: no touch on it is the note's in the pen's mode but a finger's.
        write()
        #expect(objects.doing == .nothing && canvas.drawing.strokes.count == 1)
    }

    // MARK: One undo

    @Test func inkAndElementsAreTakenBackInTheOrderTheyWereDone() async throws {
        write()
        try await turn()
        objects.insert(.note(.yellow))
        try type("ראשון")
        things.letGo()
        try await turn()
        write()
        try await turn()
        things.perform(.delete) // nothing is chosen: nothing happens
        let note = try #require(onPage().first), middle = ElementGeometry.centre(of: note.frame)
        tap(middle.x, middle.y)
        drag(from: middle, to: CGPoint(x: middle.x + 90, y: middle.y + 60))
        let moved = try #require(onPage().first)
        #expect(moved.frame.origin != note.frame.origin && objects.chosen == moved)
        try await turn()

        view.undo()
        #expect(onPage() == [note] && canvas.drawing.strokes.count == 2)
        #expect(objects.chosen == note)
        view.undo()
        #expect(onPage() == [note] && canvas.drawing.strokes.count == 1)
        view.undo()
        #expect(onPage().isEmpty && canvas.drawing.strokes.count == 1 && objects.doing == .nothing)
        view.undo()
        #expect(canvas.drawing.strokes.isEmpty && !manager.canUndo)
        for _ in 0..<4 { view.redo() }
        #expect(onPage() == [moved] && canvas.drawing.strokes.count == 2)
    }

    // MARK: Choosing, and whose a touch is

    @Test func aFingerTapsAThingAndThePencilWritesOverIt() throws {
        lay(try picture(CGRect(x: 100, y: 100, width: 300, height: 150)))
        #expect(things.wantsTap(at: screen(200, 150)) && !things.wantsTap(at: screen(600, 600)))
        // Where a finger writes it writes, on a picture as beside it.
        canvas.drawingPolicy = .anyInput
        #expect(!things.wantsTap(at: screen(200, 150)))
        objects.mode = .objects
        #expect(things.wantsTap(at: screen(200, 150)) && !canvas.drawingGestureRecognizer.isEnabled)
        objects.mode = .ink
        #expect(canvas.drawingGestureRecognizer.isEnabled)
        canvas.drawingPolicy = .pencilOnly

        // A finger that has not chosen it holds nothing: it scrolls.
        #expect(!drag(from: CGPoint(x: 200, y: 150), to: CGPoint(x: 300, y: 300)))
        tap(200, 150)
        #expect(objects.doing == .chosen)
        tap(600, 600)
        #expect(objects.doing == .nothing)
        // Neither the page nor a chosen thing takes a touch from the canvas under it.
        tap(200, 150)
        #expect(things.hitTest(screen(200, 150), with: nil) == nil && things.hitTest(screen(600, 600), with: nil) == nil)
    }

    @Test func thePencilTakesTheHandFromWhatItHeld() throws {
        let element = try picture(CGRect(x: 100, y: 100, width: 300, height: 150))
        lay(element)
        tap(200, 150)
        drag(from: CGPoint(x: 200, y: 150), to: CGPoint(x: 400, y: 500), lifts: false)
        #expect(things.chosen?.element.frame.origin != element.frame.origin)
        #expect(things.shown(on: page).isEmpty) // held, it is not drawn with its page as well
        write()
        #expect(onPage() == [element] && objects.doing == .nothing && things.shown(on: page) == [element])

        // What was typed stays when the pencil comes down in the middle of it.
        objects.insert(.text)
        tap(500, 600)
        try type("רגע")
        write()
        #expect(strings() == ["רגע"] && typing == nil)
    }

    // MARK: Moving, sizing, turning

    @Test func aThingIsMovedAndHoldsToTheMiddleOfThePage() async throws {
        let element = try picture(CGRect(x: 100, y: 100, width: 200, height: 100))
        lay(element)
        let width = things.size(of: page).width
        tap(200, 150)
        // Three points off the middle is the middle.
        drag(from: CGPoint(x: 200, y: 150), to: CGPoint(x: width / 2 + 3, y: 450))
        let moved = try #require(onPage().first)
        #expect(abs(moved.frame.midX - width / 2) < 0.01 && abs(moved.frame.midY - 450) < 0.01 && moved.frame.size == element.frame.size)
        // A thing taken away by something else is as it was before the finger came.
        drag(from: CGPoint(x: width / 2, y: 450), to: CGPoint(x: 300, y: 300), lifts: false)
        things.drop(keeps: false)
        #expect(onPage() == [moved] && objects.chosen == moved)
    }

    @Test func aPictureIsSizedByACornerInItsProportionsAndTurned() throws {
        let element = try picture(CGRect(x: 100, y: 100, width: 200, height: 100))
        lay(element)
        tap(200, 150)
        #expect(drag(from: CGPoint(x: 300, y: 200), to: CGPoint(x: 400, y: 250)))
        let larger = try #require(onPage().first)
        #expect(abs(larger.frame.width / larger.frame.height - 2) < 0.01 && larger.frame.width > 280)
        #expect(abs(larger.frame.minX - 100) < 0.01 && abs(larger.frame.minY - 100) < 0.01)
        // The handle under it turns it: from under its middle to beside it is a quarter turn.
        let middle = ElementGeometry.centre(of: larger.frame)
        let stem = larger.frame.height / 2 + Thing.turnStem / canvas.zoomScale
        #expect(drag(from: CGPoint(x: middle.x, y: middle.y + stem), to: CGPoint(x: middle.x - stem, y: middle.y)))
        let turned = try #require(onPage().first)
        #expect(abs(abs(turned.angle) - 90) < 0.01 && turned.frame.size == larger.frame.size)
    }

    @Test func aTextIsMadeNarrowerAndItsLinesGoOnBelow() throws {
        let element = PageElement(frame: CGRect(x: 100, y: 100, width: 400, height: 30), kind: .text(TextBody(string: "ממוצע, חציון ושכיח הם מדדי מרכז")))
        lay(element)
        tap(480, 115)
        #expect(drag(from: CGPoint(x: 100, y: 115), to: CGPoint(x: 380, y: 115)))
        let narrow = try #require(onPage().first)
        #expect(abs(narrow.frame.maxX - 500) < 0.01 && abs(narrow.frame.width - 120) < 1 && abs(narrow.frame.minY - 100) < 0.01)
        #expect(narrow.frame.height > 60)
    }

    @Test func aLockedThingStaysWhereItIs() async throws {
        let element = try picture(CGRect(x: 100, y: 100, width: 300, height: 150))
        lay(element)
        tap(200, 150)
        objects.perform(.lock)
        #expect(onPage().first?.locked == true)
        #expect(ElementAction.keys(for: try #require(objects.chosen)) == [.unlock])
        #expect(!drag(from: CGPoint(x: 200, y: 150), to: CGPoint(x: 400, y: 400)))
        #expect(!drag(from: CGPoint(x: 400, y: 250), to: CGPoint(x: 500, y: 400)))
        objects.perform(.unlock)
        #expect(onPage() == [element])
    }

    @Test func aPictureIsCroppedAndTheRestOfItIsKept() async throws {
        let element = try picture(CGRect(x: 100, y: 100, width: 400, height: 200))
        lay(element)
        tap(200, 150)
        objects.perform(.crop)
        #expect(objects.doing == .cropping)
        // Its right side is brought to its middle.
        drag(from: CGPoint(x: 500, y: 200), to: CGPoint(x: 300, y: 200))
        objects.perform(.done)
        let cropped = try #require(onPage().first)
        #expect(objects.doing == .chosen && abs(cropped.frame.width - 200) < 0.01 && abs(cropped.frame.minX - 100) < 0.01)
        guard case .picture(let picture) = cropped.kind else { Issue.record("no picture"); return }
        #expect(abs((picture.crop?.width ?? 0) - 0.5) < 0.001 && picture.crop?.minX == 0)
        try await turn()
        // Looked at again and left as it was: no step.
        objects.perform(.crop)
        objects.perform(.done)
        #expect(onPage() == [cropped])
        // All of it is there to bring back.
        objects.perform(.crop)
        objects.perform(.whole)
        objects.perform(.done)
        let whole = try #require(onPage().first)
        #expect(abs(whole.frame.width - 400) < 0.01 && abs(whole.frame.minX - 100) < 0.01)
        try await turn()
        manager.undo()
        #expect(onPage() == [cropped])
        manager.undo()
        #expect(onPage() == [element] && !manager.canUndo)
    }

    // MARK: What the bar over a thing does

    @Test func thingsAreCopiedPiledAndDeleted() async throws {
        let (under, over) = (try picture(CGRect(x: 100, y: 100, width: 200, height: 100)),
                             try picture(CGRect(x: 150, y: 120, width: 200, height: 100), red: 0.9, z: 1))
        lay(under, over)
        tap(110, 110)
        #expect(objects.chosen?.id == under.id && objects.rises && !objects.sinks)
        objects.perform(.forwards)
        #expect(PageElements.pile(onPage()).map(\.id) == [over.id, under.id] && !objects.rises && objects.sinks)
        objects.perform(.backwards)
        #expect(PageElements.pile(onPage()).map(\.id) == [under.id, over.id])
        objects.perform(.duplicate)
        #expect(onPage().count == 3 && objects.chosen?.id != under.id)
        #expect(objects.chosen?.frame.origin == CGPoint(x: 100 + ElementLayer.aside, y: 100 + ElementLayer.aside))
        objects.perform(.delete)
        #expect(onPage().count == 2 && objects.doing == .nothing)
        try await turn()
    }

    @Test func aThingGoesToAnotherPageByCopyAndPaste() async throws {
        let element = try picture(CGRect(x: 100, y: 100, width: 200, height: 100))
        lay(element)
        tap(200, 150)
        objects.perform(.cut)
        #expect(onPage().isEmpty)
        // Another app gets a picture of it.
        #expect(things.pasteboard.data(forPasteboardType: UTType.png.identifier).flatMap(UIImage.init) != nil)
        let second = try #require(store.notebook(notebook)?.livePages.last?.id)
        canvas.contentOffset.y = canvas.contentSize.height - canvas.bounds.height
        view.layoutIfNeeded()
        view.scrollViewDidScroll(canvas)
        objects.insert(.paste)
        let pasted = try #require(onPage(second).first)
        #expect(pasted.id != element.id && pasted.kind == element.kind && pasted.frame.size == element.frame.size)
        #expect(objects.chosen == pasted)

        // Letters come as letters, in another app and here.
        things.pasteboard.string = "Copied טקסט"
        objects.insert(.paste)
        #expect(onPage(second).last?.text?.string == "Copied טקסט" && onPage(second).last?.text?.rightToLeft == false)
        things.pasteboard.items = []
        objects.insert(.paste)
        #expect(objects.trouble != nil && onPage(second).count == 2)
    }

    @Test func whatCannotBeCopiedIsNotCut() throws {
        let element = try picture(CGRect(x: 100, y: 100, width: 200, height: 100))
        lay(element)
        try FileManager.default.removeItem(at: store.mediaURL(notebook: notebook, file: try #require(element.pictureFile)))
        tap(200, 150)
        objects.perform(.cut)
        #expect(onPage() == [element] && objects.trouble != nil)
    }

    // MARK: Pictures

    @Test func picturesLandOnePerFileAsideAndGoWithOneStep() async throws {
        let data = try [testPicture(400, 200), testPicture(200, 400, red: 0.5), Data("not a picture".utf8), testPicture(300, 300, red: 0.9)]
        things.bring(data.map { data in { data } })
        #expect(objects.arriving == 4)
        for _ in 0..<500 where objects.arriving > 0 || onPage().isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(onPage().count == 3 && objects.chosen == onPage().last && objects.trouble != nil)
        let size = things.size(of: page)
        for element in onPage() { #expect(CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01).contains(element.frame)) }
        #expect(Set(onPage().map(\.frame.midX)).count == 3)
        try await turn()
        manager.undo()
        #expect(onPage().isEmpty && !manager.canUndo)
    }

    /// A picture copied in another app, in each form that one may leave it in.
    @Test(arguments: ["image", "png", "jpeg", "heic", "tiff"]) func aPictureFromAnotherAppIsPasted(_ form: String) async throws {
        let png = try testPicture(400, 200), image = try #require(UIImage(data: png))
        switch form {
        case "image": things.pasteboard.image = image
        case "png": things.pasteboard.setData(png, forPasteboardType: UTType.png.identifier)
        case "jpeg": things.pasteboard.setData(try #require(image.jpegData(compressionQuality: 0.8)), forPasteboardType: UTType.jpeg.identifier)
        default:
            let type = form == "heic" ? UTType.heic : .tiff, written = NSMutableData()
            let file = try #require(CGImageDestinationCreateWithData(written, type.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(file, try #require(image.cgImage), nil)
            try #require(CGImageDestinationFinalize(file))
            things.pasteboard.setData(written as Data, forPasteboardType: type.identifier)
            // What a machine without the codec makes of it is told apart from what the clipboard does to it.
            #expect((try? PictureFile(written as Data)) != nil, "\(form) of \(written.length) bytes does not open here")
            #expect(things.pasteboard.data(forPasteboardType: type.identifier) == written as Data, "the clipboard does not give \(form) back")
        }
        #expect(things.pasteboard.holdsPicture) // the menu offers to paste it
        objects.insert(.paste)
        for _ in 0..<500 where onPage().isEmpty && objects.trouble == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(onPage().count == 1 && objects.trouble == nil, "\(objects.trouble ?? "nothing came")")
    }

    /// The first form of it does not come, or cannot be opened, and another can.
    @Test(arguments: [nil, Data("no picture".utf8)]) func anotherFormOfAPictureIsTaken(_ first: Data?) async throws {
        let provider = NSItemProvider(), png = try testPicture(400, 200)
        for (type, data) in [(UTType.heic, first), (.png, png)] {
            provider.registerDataRepresentation(for: type, visibility: .all) { done in
                done(data, data == nil ? CocoaError(.fileReadUnknown) : nil)
                return nil
            }
        }
        #expect(try await ElementLayer.reading(provider)() == png)
        // As a Mac leaves it: the form with every pixel is asked for last.
        #expect(ElementLayer.forms(["public.tiff", "public.utf8-plain-text", "public.png"]) == ["public.png", "public.tiff"])
    }

    /// What does not come is told in other words than what is no picture.
    @Test func aPictureThatDoesNotComeIsTold() async throws {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(for: .png, visibility: .all) { done in
            done(nil, CocoaError(.fileReadUnknown))
            return nil
        }
        things.bring([ElementLayer.reading(provider)])
        for _ in 0..<500 where objects.trouble == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(objects.trouble?.contains("לא הגיעה") == true && onPage().isEmpty && objects.arriving == 0)
    }

    /// With no room for its file a picture is not shown as if it were there.
    @Test func aPictureThatCannotBeWrittenIsNotAdded() throws {
        try FileManager.default.createDirectory(at: store.mediaFolder(notebook).deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: store.mediaFolder(notebook)) // a file where the folder should be
        things.add([try PictureFile(testPicture(400, 200))])
        #expect(onPage().isEmpty && objects.trouble != nil && objects.doing == .nothing && store.lastError == nil)
    }

    /// While the pencil writes, what arrives is put on the page and not into the hand.
    @Test func aPictureThatArrivesWhileThePencilWritesIsNotChosen() throws {
        view.canvasViewDidBeginUsingTool(canvas)
        things.add([try PictureFile(testPicture(400, 200))])
        #expect(onPage().count == 1 && objects.doing == .nothing)
        view.canvasViewDidEndUsingTool(canvas)
    }

    // MARK: Pages

    @Test func aChosenThingGoesWithItsPage() async throws {
        lay(try picture(CGRect(x: 100, y: 100, width: 200, height: 100)))
        tap(200, 150)
        things.perform(.crop)
        store.trashPages([page], in: notebook)
        view.reload()
        #expect(objects.doing == .nothing && objects.chosen == nil)
        #expect(onPage().count == 1) // it is in the trash with the page
    }

    /// Its page goes while a finger moves it: the line it was held at goes too.
    @Test func whatHeldAMovedThingGoesWithItsPage() async throws {
        lay(try picture(CGRect(x: 100, y: 100, width: 200, height: 100)))
        let lines = { (things.layer.sublayers ?? []).compactMap { $0 as? CAShapeLayer }.filter { !$0.isHidden && $0.path?.isEmpty == false }.count }
        let before = lines()
        tap(200, 150)
        let middle = things.size(of: page).width / 2
        drag(from: CGPoint(x: 200, y: 150), to: CGPoint(x: middle, y: 400), lifts: false)
        #expect(things.chosen?.element.frame.midX == middle && lines() > before)
        store.trashPages([page], in: notebook)
        view.reload()
        #expect(lines() == before)
        things.drop()
        #expect(lines() == before && onPage().count == 1)
    }

    /// A page the pencil writes on costs what it did, whatever lies on it: its things are in one picture.
    @Test func strokesCostNothingMoreOverTwentyPictures() async throws {
        func cost() async throws -> (stroke: Double, scroll: Double) {
            try await Task.sleep(for: .milliseconds(1500)) // the page's picture is made
            let clock = ContinuousClock()
            // The quickest of a few rounds: what else the machine does at the time is not the page's cost.
            let stroke = (0..<5).map { _ in clock.measure { for _ in 0..<10 { write() } } / 10 }.min() ?? .zero
            let scroll = (0..<5).map { _ in clock.measure { for step in 0..<40 { canvas.contentOffset.y = CGFloat(step); view.scrollViewDidScroll(canvas) } } / 40 }.min() ?? .zero
            canvas.drawing = PKDrawing()
            func ms(_ time: Duration) -> Double { Double(time.components.attoseconds) / 1e15 }
            return (ms(stroke), ms(scroll))
        }
        let bare = try await cost()
        store.save(try (0..<20).map { i in
            try picture(CGRect(x: CGFloat(i % 4) * 180, y: CGFloat(i / 4) * 180, width: 170, height: 170), 1600, 1600, red: CGFloat(i) / 20, z: i)
        }, notebook: notebook, page: page)
        view.reload()
        let full = try await cost()
        print("MEASURE stroke \(bare.stroke) ms bare, \(full.stroke) ms over 20 pictures; scroll step \(bare.scroll) ms, \(full.scroll) ms")
        #expect(full.stroke < bare.stroke * 2 + 1)
    }
}
#endif
