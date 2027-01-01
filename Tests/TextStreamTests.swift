#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// Text that is typed straight on the page: what passes a page's end goes on in the next one, and
/// not a letter is lost, doubled or changed on the way.
struct TextStreamTests {
    private static let words = Array(repeating: "ממוצע המדגם הוא אומד חסר הטיה של התוחלת", count: 400).joined(separator: " ")
    private static let room = CGSize(width: 700, height: 900)

    private func own(_ string: String, after: UUID? = nil) -> TextBody {
        var text = TextBody(string: string)
        text.flow = TextBody.Flow(after: after)
        return text
    }

    /// `text` over as many pages as it takes.
    private func pages(_ text: TextBody) -> [TextBody] {
        var (pages, rest) = ([TextBody](), text)
        while let poured = TextStream.pour(rest, next: nil, in: Self.room) {
            pages.append(poured.here)
            rest = poured.rest
        }
        return pages + [rest]
    }

    private func together(_ pages: [TextBody]) -> String { pages.map(\.string).joined() }

    private func fits(_ text: TextBody) -> Bool { TextStream.cut(text, in: Self.room) == nil }

    @Test func aLongTextIsWholeOverItsPagesAndComesBack() throws {
        let laid = pages(own(Self.words))
        #expect(laid.count >= 3)
        #expect(together(laid) == Self.words)
        #expect(laid.allSatisfy(fits))
        // A page is filled: the next one's first word had no room on it.
        let next = try #require(laid[1].string.split(separator: " ").first)
        #expect(!fits(TextStream.joined(laid[0], own(String(repeating: "\(next) ", count: 20)))))

        // Half of the first page goes, and as much comes back from the second.
        let left = laid[0].part(NSRange(location: 0, length: laid[0].string.utf16.count / 2))
        let poured = try #require(TextStream.pour(left, next: laid[1], in: Self.room))
        #expect(poured.here.string + poured.rest.string == left.string + laid[1].string)
        #expect(poured.here.string.utf16.count > left.string.utf16.count)
        #expect(fits(poured.here))

        // A next page with little on it comes back whole.
        let last = try #require(TextStream.pour(own("שורה"), next: own("\nועוד"), in: Self.room))
        #expect(last.here.string == "שורה\nועוד")
        #expect(last.rest.string.isEmpty)
    }

    /// The page had a text of its own, which did not open when another was begun there. Both stay.
    @Test func aTextThatOpensLateStaysBesideTheOneThatWasTyped() throws {
        let frame = CGRect(origin: .zero, size: Self.room)
        let (old, new) = (PageElement(frame: frame, kind: .text(own("ממוצע"))), PageElement(frame: frame, kind: .text(own("שונות"))))
        let both = TextStream.over([old], [new])
        #expect(Set(both.map(\.id)) == [old.id, new.id])
        #expect(TextStream.text(in: both)?.id == new.id && both.first { $0.id == old.id }?.text?.string == "ממוצע")
        // And it stays when more is typed.
        #expect(TextStream.put(new, in: both).count == 2)
        #expect(TextStream.over([new], [new]) == [new])
    }

    /// The end of a page is looked for in a part of a long text. It is where the whole text has it, also
    /// on a page of more letters than the first part, and every line keeps its side.
    @Test(arguments: [6.0, 17, 60]) func aPageOfALongTextEndsWhereTheWholeTextHasIt(size: Double) {
        let string = (0..<400).map { $0.isMultiple(of: 3) ? "The sample mean is an unbiased estimator" : "ממוצע המדגם הוא אומד חסר הטיה של התוחלת, ולכן" }
        var rest = TextBody(string: string.joined(separator: "\n"), size: size)
        for line in stride(from: 0, to: 400, by: 3) { rest.lines[line] = TextBody.Line(rightToLeft: false) }
        for _ in 0..<4 {
            let cut = TextStream.cut(rest, in: Self.room)
            #expect(cut == TextLayout(rest, width: Self.room.width).cut(at: Self.room.height))
            guard let cut, cut < rest.string.utf16.count else { break }
            let (here, after) = TextStream.split(rest, at: cut)
            let whole = NSRange(location: 0, length: rest.string.utf16.count)
            #expect(here == rest.part(NSRange(location: 0, length: cut)))
            #expect(after == rest.part(NSRange(location: cut, length: whole.length - cut)))
            rest = after
        }
    }

    @Test func aTextThatFitsMovesNothing() {
        #expect(TextStream.pour(own("ממוצע"), next: nil, in: Self.room) == nil)
        #expect(TextStream.pour(own(""), next: nil, in: Self.room) == nil)
        let laid = pages(own(Self.words))
        #expect(TextStream.pour(laid[0], next: laid[1], in: Self.room) == nil)
    }

    @Test func endsOfLinesAreKeptAtThePagesEnd() {
        let string = (0..<120).map { "שורה \($0)" }.joined(separator: "\n") + "\n\n"
        let laid = pages(own(string))
        #expect(laid.count > 1)
        #expect(together(laid) == string)
        let empty = pages(own(String(repeating: "\n", count: 200)))
        #expect(together(empty) == String(repeating: "\n", count: 200))
    }

    @Test func looksAndLinesGoWithTheirLetters() throws {
        var text = own("כותרת\nmean and variance\nסוף")
        text.bold = [TextBody.Span(start: 2, length: 8)]
        text.lines = [0: TextBody.Line(), 1: TextBody.Line()]
        text.lines[1]?.rightToLeft = false
        text.lines[2] = TextBody.Line()
        text.lines[2]?.indent = 2
        for cut in [3, 6, 11, 24] {
            let (here, rest) = TextStream.split(text, at: cut)
            #expect(here.string + rest.string == text.string)
            let whole = TextStream.joined(here, rest)
            #expect(whole.string == text.string)
            #expect(whole.bold == text.bold, "cut at \(cut)")
            #expect(whole.lines[1]?.rightToLeft == false)
            #expect(whole.lines[2]?.indent == 2)
        }
    }

    @Test func aTextOfOtherLettersLooksTheSameAfterAnother() {
        var other = own("גדול")
        (other.size, other.colour) = (32, [0.8, 0.1, 0.1, 1])
        let all = TextStream.joined(own("קטן "), other)
        #expect(all.string == "קטן גדול")
        let last = all.runs.last?.look
        #expect(last?.size == 32)
        #expect(last?.colour == [0.8, 0.1, 0.1, 1])
    }

    @Test func numbersCountOnOverThePagesEnd() {
        let rest = TextStream.numbered(own("1. שלישי\n2. רביעי"), after: own("1. ראשון\n2. שני\n"))
        #expect(rest.string == "3. שלישי\n4. רביעי")
        // What does not follow a list keeps its own numbers.
        #expect(TextStream.numbered(own("1. ראשון"), after: own("פתיחה\n")).string == "1. ראשון")
    }

    @Test func aTapBelowTheTextBringsTheCaretThere() {
        let row = TextLayout.font(own("")).lineHeight
        #expect(TextStream.reaching(0, own(""), in: Self.room).string.isEmpty)
        #expect(TextStream.reaching(row * 4.5, own(""), in: Self.room).string == "\n\n\n\n")
        // Beside the text nothing is added, right under it a line begins, and further down there are more.
        #expect(TextStream.reaching(2, own("א"), in: Self.room).string == "א")
        #expect(TextStream.reaching(row * 1.5, own("א"), in: Self.room).string == "א\n")
        let far = TextStream.reaching(100_000, own("א"), in: Self.room)
        #expect(fits(far))
        #expect(TextStream.trimmed(far).string == "א")
    }

    // MARK: Files

    @Test func anotherBuildReadsAPagesTextAsAnyText() throws {
        let from = UUID()
        let mine = PageElement(frame: CGRect(x: 40, y: 40, width: 700, height: 60), kind: .text(own("ממוצע", after: from)))
        let data = try PageElements.encode([mine])
        let back = try #require(PageElements.decode(data)?.first)
        #expect(back == mine)
        #expect(back.text?.flow?.after == from)

        // Without the mark, as a build that does not know it writes the page.
        let string = try #require(String(data: data, encoding: .utf8))
        #expect(string.contains("\"flow\""))
        let old = try #require(PageElements.decode(Data(string.replacingOccurrences(of: "\"flow\"", with: "\"other\"").utf8))?.first)
        #expect(old.text?.string == "ממוצע")
        #expect(old.text?.flow == nil)
        #expect(old.frame == mine.frame)
        // And a mark this build cannot read costs the mark, not the letters.
        let odd = Data(string.replacingOccurrences(of: from.uuidString, with: "?").utf8)
        #expect(PageElements.decode(odd)?.first?.text?.string == "ממוצע")
    }

    // MARK: Time

    /// A key lays out the text of one page, however many follow.
    @Test func aKeyOnAPageOfFourHundredWordsIsQuick() throws {
        let page = Array(repeating: "ממוצע המדגם הוא אומד", count: 100).joined(separator: " ")
        let (first, second) = (own(page), own(page))
        #expect(page.split(separator: " ").count == 400)
        let clock = ContinuousClock()
        _ = TextStream.pour(first, next: second, in: Self.room)
        let took = (0..<5).map { _ in clock.measure { _ = TextStream.pour(first, next: second, in: Self.room) } }.min() ?? .zero
        print("MEASURE a key on 400 words: \(took)")
        #expect(took < .milliseconds(40 * pace))
    }
}

/// The same on the real canvas, under a finger and a keyboard.
@MainActor
struct PageTypingTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: UUID
    /// The canvas has its window's undo manager; a test has no window.
    let manager = UndoManager()
    let view: NotebookCanvasView
    let canvas: PKCanvasView
    let handle = CanvasHandle()

    var things: ElementLayer { view.things }
    var objects: PageObjects { handle.objects }

    init() throws {
        let made = store.create(title: "סטטיסטיקה א")
        notebook = made.id
        let name = "typing-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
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

    /// The step of the event that just passed closes.
    private func turn() async throws { try await Task.sleep(for: .milliseconds(30)) }

    private var pages: [UUID] { store.notebook(notebook)?.livePages.map(\.id) ?? [] }

    private var typing: ElementTextView? { typed(in: things) }

    private func tap(_ x: CGFloat, _ y: CGFloat, on page: UUID? = nil) {
        things.tap(at: things.onScreen(CGPoint(x: x, y: y), of: page ?? pages[0]))
    }

    /// The keyboard's letters, one after the other, to the text that is open as each comes.
    private func type(_ string: String) throws {
        for letter in string.map(String.init) {
            let view = try #require(typing)
            if things.textView(view, shouldChangeTextIn: view.selectedRange, replacementText: letter) { view.insertText(letter) }
        }
    }

    private func onPage(_ page: UUID) -> [PageElement] { store.elements(notebook: notebook, page: page) }

    private func own(_ page: UUID) -> TextBody? { TextStream.text(in: onPage(page))?.text }

    /// All that is typed on the pages, in their order.
    private var all: String { pages.compactMap { own($0)?.string }.joined() }

    private func room(_ page: UUID) -> CGSize { TextStream.room(on: things.size(of: page)).size }

    /// Pages that are full of one text, from the first on, and the last as full as it is.
    @discardableResult
    private func fill(_ count: Int) throws -> [UUID] {
        while pages.count < count { store.addPage(to: notebook) }
        view.reload()
        var rest = TextBody(string: Array(repeating: "ממוצע המדגם", count: count * 1500).joined(separator: " "))
        rest.flow = TextBody.Flow()
        for page in pages.prefix(count) {
            let poured = try #require(TextStream.pour(rest, next: nil, in: room(page)))
            let element = PageElement(frame: TextStream.room(on: things.size(of: page)), kind: .text(poured.here))
            store.save([element], notebook: notebook, page: page)
            rest = poured.rest
            rest.flow = TextBody.Flow(after: element.id)
        }
        view.reload()
        return pages
    }

    /// The caret is after the last letter of a page's text.
    private func open(_ page: UUID) throws {
        objects.mode = .text
        things.tap(at: things.onScreen(CGPoint(x: 100, y: 60), of: page))
        let view = try #require(typing)
        view.selectedRange = NSRange(location: view.textStorage.length, length: 0)
    }

    // MARK: Where the caret is

    @Test func theCaretIsOnThePageAsSoonAsTheToolIsChosen() async throws {
        objects.mode = .text
        #expect(objects.doing == .typing)
        #expect(onPage(pages[0]).isEmpty)
        try type("ממוצע ושונות")
        things.letGo()
        let element = try #require(onPage(pages[0]).first)
        #expect(onPage(pages[0]).count == 1)
        #expect(element.text?.flow != nil)
        #expect(element.text?.string.hasSuffix("ממוצע ושונות") == true)
        #expect(element.text?.rightToLeft == true)
        #expect(element.frame.minX == TextStream.margin)
        #expect(!element.canBeHeld)
        try await turn()
        manager.undo()
        #expect(onPage(pages[0]).isEmpty)
        manager.redo()
        #expect(onPage(pages[0]) == [element])
    }

    @Test func aToolThatNothingWasTypedWithLeavesNothing() async throws {
        objects.mode = .text
        tap(500, 900)
        things.letGo()
        objects.mode = .ink
        try await turn()
        #expect(onPage(pages[0]).isEmpty)
        #expect(!manager.canUndo)
    }

    @Test func aTapPutsTheCaretAtTheHeightOfTheFinger() throws {
        objects.mode = .text
        tap(500, 600)
        let view = try #require(typing)
        #expect(view.selectedRange.location == view.textStorage.length)
        let caret = things.convert(view.caretRect(for: view.endOfDocument), from: view)
        let finger = things.onScreen(CGPoint(x: 500, y: 600), of: pages[0]), row = TextLayout.font(view.body).lineHeight * things.zoom
        #expect(abs(caret.midY - finger.y) <= row)
        // The writing begins at the right.
        #expect(caret.midX > things.bounds.midX)

        // Below the last line, and back up in it: the same text, and the same keyboard.
        try type("כאן")
        tap(500, 1000)
        try type("שם")
        #expect(typing === view)
        things.letGo()
        let string = try #require(own(pages[0])?.string)
        #expect(string.split(separator: "\n") == ["כאן", "שם"])
        #expect(onPage(pages[0]).count == 1)
    }

    @Test func aTapOnABoxOverTheTextOpensTheBox() throws {
        try fill(1)
        let was = own(pages[0])?.string
        let box = PageElement(frame: CGRect(x: 200, y: 300, width: 200, height: 40), kind: .text(TextBody(string: "תיבה")), z: 5)
        store.save(onPage(pages[0]) + [box], notebook: notebook, page: pages[0])
        view.reload()
        objects.mode = .text
        #expect(typing?.body.flow != nil)
        tap(390, 312)
        #expect(typing?.body.string == "תיבה")
        try type("!")
        things.letGo()
        #expect(own(pages[0])?.string == was)
        #expect(onPage(pages[0]).contains { $0.id == box.id && $0.text?.string.contains("!") == true })
    }

    @Test func aLineOfAnotherLanguageTurnsByItself() throws {
        objects.mode = .text
        tap(500, 50)
        try type("ממוצע\nmean value\nשונות")
        things.letGo()
        let text = try #require(own(pages[0]))
        #expect(text.string == "ממוצע\nmean value\nשונות")
        #expect(text.rightToLeft)
        #expect(text.lines[0]?.rightToLeft == nil)
        #expect(text.lines[1]?.rightToLeft == false)
        #expect(text.lines[2]?.rightToLeft == nil)
    }

    // MARK: From page to page

    @Test func aLongTextGoesOnFromPageToPageAndOneStepTakesItBack() async throws {
        let long = Array(repeating: "ממוצע המדגם הוא אומד חסר הטיה", count: 500).joined(separator: " ")
        objects.mode = .text
        tap(500, 45)
        try #require(typing).insertText(long)
        #expect(all == long)
        #expect(pages.filter { own($0) != nil }.count >= 3)
        // The caret went with the letters, and the typing goes on there.
        try await turn()
        try type(" סוף")
        things.letGo()
        #expect(all == long + " סוף")
        #expect(pages.compactMap { page in own(page).map { TextStream.cut($0, in: room(page)) } }.allSatisfy { $0 == nil })
        try await turn()
        manager.undo()
        #expect(all == long)
        manager.undo()
        #expect(all.isEmpty)
        manager.redo()
        manager.redo()
        #expect(all == long + " סוף")
    }

    /// A book of some thirty pages at once. All its pages are on the canvas and on disk after it.
    @Test func aVeryLongPasteIsOnItsPagesInOneGo() throws {
        let long = Array(repeating: "ממוצע המדגם הוא אומד חסר הטיה של התוחלת, ולכן\nThe sample mean is an unbiased estimator", count: 700).joined(separator: "\n")
        objects.mode = .text
        tap(500, 45)
        let view = try #require(typing)
        let took = ContinuousClock().measure { view.insertText(long) }
        print("MEASURE a paste of \(long.utf16.count) letters over \(pages.count) pages: \(took)")
        #expect(took < .seconds(4 * pace))
        #expect(all == long)
        #expect(pages.count >= 20)
        #expect(pages.allSatisfy { things.size(of: $0) != .zero })
        #expect(NotebookStore(directory: store.directory).notebook(notebook)?.livePages.map(\.id) == pages)
        things.letGo()
        #expect(all == long)
    }

    @Test func aWordOverThePagesEndIsOnTheNextOneAndOneStepTakesBothBack() async throws {
        try fill(1)
        let was = try #require(own(pages[0])?.string)
        try open(pages[0])
        try type(" שלום לכולם בעמוד הבא")
        things.letGo()
        #expect(all == was + " שלום לכולם בעמוד הבא")
        #expect(own(pages[1])?.flow?.after == TextStream.text(in: onPage(pages[0]))?.id)
        try await turn()
        manager.undo()
        #expect(own(pages[0])?.string == was)
        #expect(own(pages[1]) == nil)
        manager.redo()
        #expect(all == was + " שלום לכולם בעמוד הבא")
    }

    @Test func aNewLineAtThePagesEndBeginsOnTheNextOne() throws {
        objects.mode = .text
        tap(500, 45)
        let lines = (0..<90).map { "שורה \($0)" }
        try type(lines.joined(separator: "\n"))
        things.letGo()
        #expect(all == lines.joined(separator: "\n"))
        #expect(pages.filter { own($0) != nil }.count >= 2)
    }

    @Test func whatWasTakenAwayBringsBackWhatWentOn() throws {
        try fill(2)
        let (first, second) = (try #require(own(pages[0])?.string), try #require(own(pages[1])?.string))
        try open(pages[0])
        let view = try #require(typing), half = first.utf16.count / 2
        view.selectedRange = NSRange(location: half, length: first.utf16.count - half)
        view.deleteBackward()
        things.letGo()
        let left = (first as NSString).substring(to: half)
        #expect(all == left + second)
        #expect(own(pages[0])?.string.utf16.count ?? 0 > half)
    }

    @Test func deletingBeforeTheFirstLetterTakesTheLastOfThePageBefore() throws {
        try fill(2)
        let was = all, first = try #require(own(pages[0])?.string)
        try open(pages[1])
        let view = try #require(typing)
        view.selectedRange = NSRange(location: 0, length: 0)
        view.deleteBackward()
        things.letGo()
        let at = first.utf16.count - 1
        #expect(all == (was as NSString).replacingCharacters(in: NSRange(location: at, length: 1), with: ""))
    }

    @Test func aPageInTheMiddleThatGoesTakesOnlyItsOwn() throws {
        let made = try fill(3)
        let texts = made.map { own($0)?.string }
        store.trashPages([made[1]], in: notebook)
        view.reload()
        #expect(own(made[0])?.string == texts[0])
        #expect(own(made[2])?.string == texts[2])
        // The two that are neighbours now are two texts: what goes over the end comes in front of the other.
        try open(made[0])
        try type(" ועוד כמה מילים כאן")
        things.letGo()
        let both = try #require(texts[0]) + " ועוד כמה מילים כאן\n" + (try #require(texts[2]))
        #expect(all.hasPrefix(both))
        #expect(own(made[1])?.string == texts[1])
    }

    @Test func aPageThatCameBackIsInItsPlaceInTheText() throws {
        let made = try fill(3)
        let was = made.compactMap { own($0)?.string }.joined()
        store.trashPages([made[1]], in: notebook)
        view.reload()
        store.restorePage(made[1], in: notebook)
        view.reload()
        try open(made[0])
        try type(" ועוד")
        things.letGo()
        let first = try #require(own(made[0])?.string)
        #expect(all.hasPrefix(first))
        #expect(all.utf16.count == was.utf16.count + " ועוד".utf16.count)
    }

    // MARK: Lines in a loop

    private let lines = ["הממוצע", "The mean", "השונות", "סטיית התקן"]

    private func save(_ string: String) {
        var text = TextBody(string: string)
        text.flow = TextBody.Flow()
        store.save([PageElement(frame: TextStream.room(on: things.size(of: pages[0])), kind: .text(text))], notebook: notebook, page: pages[0])
        view.reload()
    }

    /// Four lines on the first page, with a loop round those that `from` and `to` say.
    private func loop(_ from: Int, _ to: Int) throws -> UUID {
        save(lines.joined(separator: "\n"))
        let own = try #require(TextStream.text(in: onPage(pages[0]))), text = try #require(own.text)
        let rows = TextLayout(text, width: own.frame.width).rows.map { $0.box.offsetBy(dx: own.frame.minX, dy: own.frame.minY) }
        let (top, bottom) = (rows[from].midY - 4, rows[to].midY + 4)
        let way = [CGPoint(x: 0, y: top), CGPoint(x: 900, y: top), CGPoint(x: 900, y: bottom), CGPoint(x: 0, y: bottom)]
        view.lasso.take(way, on: pages[0])
        return try #require(things.chosen?.element.id)
    }

    @Test func linesInALoopThatAreLetGoAreInThePageAsTheyWere() throws {
        _ = try loop(1, 2)
        #expect(things.chosen?.element.text?.string == "The mean\nהשונות")
        #expect(own(pages[0])?.string == lines.joined(separator: "\n"))
        things.letGo()
        #expect(things.elements(on: pages[0]).count == 1)
        #expect(own(pages[0])?.string == lines.joined(separator: "\n"))
        #expect(!manager.canUndo)
    }

    @Test func linesInALoopAreMovedAndNothingElseOnThePageMoves() throws {
        let id = try loop(1, 1), before = onPage(pages[0])
        let layout = { (text: TextBody) in TextLayout(text, width: self.room(self.pages[0]).width).rows }
        let last = try #require(own(pages[0]).map { layout($0)[3].box })
        things.chosen?.element.frame.origin.y += 300
        things.keepChosen()
        let moved = try #require(onPage(pages[0]).first { $0.id == id })
        #expect(moved.text?.string == "The mean")
        #expect(moved.text?.flow == nil)
        #expect(own(pages[0])?.string == "הממוצע\n\nהשונות\nסטיית התקן")
        let now = try #require(own(pages[0]).map { layout($0)[3].box })
        #expect(abs(now.minY - last.minY) < 1)
        manager.undo()
        #expect(onPage(pages[0]) == before)
    }

    @Test func linesInALoopAreDeletedAlone() throws {
        _ = try loop(3, 3)
        things.perform(.delete)
        #expect(own(pages[0])?.string.hasPrefix("הממוצע\nThe mean\nהשונות") == true)
        #expect(own(pages[0])?.string.contains("סטיית") == false)
        manager.undo()
        #expect(own(pages[0])?.string == lines.joined(separator: "\n"))
    }

    @Test func allTheLinesInALoopLeaveNoEmptyText() throws {
        let id = try loop(0, 3)
        things.chosen?.element.frame.origin.y += 100
        things.keepChosen()
        #expect(onPage(pages[0]).map(\.id) == [id])
        #expect(onPage(pages[0]).first?.text?.string == lines.joined(separator: "\n"))
    }

    @Test func aLoopBesideTheLettersTakesNone() throws {
        save("הממוצע")
        view.lasso.take([CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 0), CGPoint(x: 200, y: 900), CGPoint(x: 0, y: 900)], on: pages[0])
        #expect(things.chosen == nil)
    }

    // MARK: Arrows

    @Test func anArrowFromTheLastLineGoesOnToTheNextPage() throws {
        let made = try fill(2)
        try open(made[0])
        let view = try #require(typing)
        #expect(!view.edges.contains(-1))
        #expect(view.edges.contains(1))
        view.overEdge(1)
        #expect(things.chosen?.page == made[1])
        #expect(typing?.selectedRange.location == 0)
        #expect(typing?.edges.contains(-1) == true)
        typing?.overEdge(-1)
        #expect(things.chosen?.page == made[0])
    }

    @Test func anArrowOverTheFirstLineOfAllScrollsAndKeepsTheText() throws {
        var by: [CGFloat] = []
        things.scroll = { by.append($0) }
        objects.mode = .text
        try type("שורה")
        typing?.overEdge(-1)
        typing?.overEdge(1)
        #expect(by.map { $0 < 0 } == [true, false])
        #expect(typing?.text.hasSuffix("שורה") == true)
    }

    @Test func aKeyOnPagesFullOfTextIsQuick() throws {
        while pages.count < 3 { store.addPage(to: notebook) }
        view.reload()
        var after: UUID?
        for page in pages.prefix(3) {
            var text = TextBody(string: Array(repeating: "ממוצע המדגם הוא אומד", count: 100).joined(separator: " "))
            text.flow = TextBody.Flow(after: after)
            let element = PageElement(frame: TextStream.room(on: things.size(of: page)), kind: .text(text))
            store.save([element], notebook: notebook, page: page)
            after = element.id
        }
        view.reload()
        try open(pages[0])
        try #require(typing).selectedRange = NSRange(location: 200, length: 0)
        try type("א") // the first key takes back what has room
        let clock = ContinuousClock()
        let took = try clock.measure { try type(String(repeating: "ב", count: 20)) } / 20
        print("MEASURE a key over 3 pages of 400 words: \(took)")
        #expect(took < .milliseconds(60 * pace))
    }
}
#endif
