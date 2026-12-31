#if canImport(UIKit)
import AVFAudio
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// The text that is typed, by itself: what each key and each choice of its bar makes of it.
@MainActor
struct ElementTextTests {
    private let view = ElementTextView(TextBody(string: ""), width: 400, dark: false)

    /// The keyboard's letters, one after the other, as its delegate passes them on.
    private func type(_ string: String, in view: ElementTextView? = nil) {
        let view = view ?? self.view
        for letter in string.map(String.init) where view.takes(letter, in: view.selectedRange) {
            view.insertText(letter)
            view.typed()
        }
    }

    private func choose(_ words: String, in view: ElementTextView? = nil) {
        let view = view ?? self.view
        view.selectedRange = (view.body.string as NSString).range(of: words)
    }

    @Test func aHeadingIsOneLineAndTheNextOneIsPlain() {
        view.setStyle(.title)
        type("ביקוש\nהכמות")
        #expect(view.body.string == "ביקוש\nהכמות")
        #expect(view.body.lines == [0: TextBody.Line(style: .title)])
        #expect(view.caret.line.style == nil && view.caret.size == TextBody.size)
        choose("ביקוש")
        #expect(view.caret.line.style == .title && view.caret.size > TextBody.size)
        view.setStyle(.title) // asked again, it is plain
        #expect(view.body.lines.isEmpty)
    }

    /// Shift and Return: another line of the same kind. Return alone goes on with the text.
    @Test func aQuoteGoesOnWithShiftAndReturn() throws {
        let row = try #require(view.keyCommands?.first { $0.input == "\r" && $0.modifierFlags == .shift }?.action)
        type("> ראשונה")
        view.perform(row)
        type("שנייה")
        #expect(view.body.string == "ראשונה\nשנייה")
        #expect(view.body.lines == [0: TextBody.Line(style: .quote), 1: TextBody.Line(style: .quote)])
        type("\nאחרי")
        #expect(view.body.string == "ראשונה\nשנייה\nאחרי" && view.body.lines[1]?.style == .quote && view.body.lines[2] == nil)
        // An empty line leaves the quote, and stays where it is.
        view.setStyle(.quote)
        view.perform(row)
        #expect(view.body.lines[3]?.style == .quote)
        type("\n")
        #expect(view.body.string == "ראשונה\nשנייה\nאחרי\n" && view.body.lines[2]?.style == .quote && view.body.lines[3] == nil)
    }

    /// What a line has beyond its letters goes on in the next one, also while that one is empty.
    @Test func aLineInTheMiddleIsFollowedByAnother() {
        type("אחת")
        view.selectedRange = NSRange(location: 3, length: 0)
        view.dressLines { $0.alignment = .middle }
        type("\n")
        #expect(view.body.lines == [0: TextBody.Line(alignment: .middle), 1: TextBody.Line(alignment: .middle)])
    }

    @Test func tabTakesALineInAndAnEmptyLineStepsOut() {
        type("- א\t\nב\n")
        #expect(view.body.string == "• א\n• ב\n• ")
        #expect(view.body.lines.mapValues(\.indent) == [0: 1, 1: 1, 2: 1])
        type("\n")
        #expect(view.body.lines[2] == nil && view.body.string == "• א\n• ב\n• ")
        type("\n")
        #expect(view.body.string == "• א\n• ב\n")
    }

    @Test func aSizeIsOfWhatIsChosen() {
        type("אחת שתיים")
        view.setSize(36) // with no letter chosen, of the next ones
        type("!")
        #expect(view.body.size == TextBody.size && view.body.look(in: NSRange(location: 9, length: 1)).size == 36)
        choose("אחת")
        view.setSize(48)
        #expect(view.body.look(in: NSRange(location: 0, length: 3)).size == 48 && view.body.look(in: NSRange(location: 4, length: 5)).size == nil)
        view.selectedRange = NSRange(location: 0, length: view.textStorage.length)
        view.setSize(14) // of all: the text is so, and no letter differs
        #expect(view.body.size == 14 && view.body.runs.isEmpty)
    }

    @Test func lettersArePastedInTheLookOfTheirPlace() throws {
        view.board = .withUniqueName()
        type("אחת שתיים")
        choose("אחת")
        view.dress { ($0.bold, $0.colour) = (true, [1, 0, 0, 1]) }
        view.copy(nil)
        choose("שתיים")
        view.toggle(\.italic)
        view.selectedRange = NSRange(location: 9, length: 0)
        view.caretMoved() // its delegate says so
        view.pasteAndMatchStyle(nil)
        #expect(view.body.string == "אחת שתייםאחת")
        #expect(view.body.look(in: NSRange(location: 4, length: 8)) == .init(italic: true))
        view.selectedRange = NSRange(location: 12, length: 0)
        view.paste(nil)
        #expect(view.body.look(in: NSRange(location: 12, length: 3)).bold) // the other way keeps its own
        // With nothing chosen the row is there; the system's own row is not doubled.
        #expect(try rows([]).filter { $0.hasPrefix("הדבקה") }.count == 1)
        let own = UICommand(title: "", action: #selector(UIResponderStandardEditActions.pasteAndMatchStyle(_:)))
        #expect(try rows([UIMenu(children: [own])]).filter { $0.hasPrefix("הדבקה") }.isEmpty)
    }

    /// The titles in the menu over the chosen letters, or over the caret.
    private func rows(_ suggested: [UIMenuElement] = []) throws -> [String] {
        try #require(view.menu(over: view.selectedRange, suggested)).children.map(\.title)
    }

    /// The pencil types where the iPad reads the language, and in Hebrew it stays a pencil.
    @Test func thePencilTypesWhereTheLanguageIsRead() {
        #expect(!TextStyle.readsPencil(in: "", keyboard: "he-IL"))
        #expect(!TextStyle.readsPencil(in: "1. ביקוש and supply", keyboard: "he-IL"))
        #expect(!TextStyle.readsPencil(in: "", keyboard: nil))
        #expect(TextStyle.readsPencil(in: "• Demand", keyboard: "he-IL"))
        #expect(TextStyle.readsPencil(in: "", keyboard: "en-US"))
        // The keyboard was changed to go on in another language.
        #expect(TextStyle.readsPencil(in: "ביקוש", keyboard: "en-US"))
    }

    @Test func aLinkIsOfTheChosenLettersOrComesWithItsName() {
        type("ראו כאן ")
        choose("כאן")
        view.link(to: "https://example.com", named: "אתר")
        #expect(view.body.string == "ראו כאן ")
        #expect(view.body.link(at: 5) == URL(string: "https://example.com"))
        view.selectedRange = NSRange(location: 8, length: 0)
        view.link(to: "https://example.org", named: "פיזיקה")
        type(" ועוד")
        #expect(view.body.string == "ראו כאן פיזיקה ועוד")
        #expect(view.body.link(at: 9) == URL(string: "https://example.org"))
        #expect(view.body.link(at: 15) == nil)
    }

    @Test func aFormulaIsMadeOfTheChosenLettersInTheirPlace() throws {
        type("אז 1+1=2 וזהו")
        choose("1+1=2")
        #expect(try rows().contains { $0.hasPrefix("נוסחה") })
        #expect(view.chosenLatex == "1+1=2")
        view.putFormula(view.chosenLatex)
        #expect(view.body.string == "אז \(Formula.mark) וזהו")

        view.setCode(.last)
        #expect(try !rows().contains { $0.hasPrefix("נוסחה") })
    }

    @Test func readingAloudIsLineByLineAtTheChosenPace() throws {
        let said = ReadingAloud.said("שלום לכולם\n\n—\nThe demand curve", .slow)
        #expect(said.map(\.speechString) == ["שלום לכולם", "The demand curve"])
        #expect(said.allSatisfy { $0.rate == ReadingAloud.Pace.slow.rate })
        type("א")
        #expect(try !rows().contains { $0.hasPrefix("הקראה") }) // nothing is left after the caret
        view.selectedRange = NSRange(location: 0, length: 0)
        #expect(try rows().contains { $0.hasPrefix("הקראה") })
        let name = "aloud-\(UUID().uuidString)"
        let settings = try #require(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name) }
        #expect(ReadingAloud.pace(settings) == .usual)
        #expect(ReadingAloud.minutes(settings) == nil)
        ReadingAloud.keep(.fast, settings)
        ReadingAloud.keep(minutes: 10, settings)
        #expect(ReadingAloud.pace(settings) == .fast)
        #expect(ReadingAloud.minutes(settings) == 10)
        ReadingAloud.keep(minutes: nil, settings)
        #expect(ReadingAloud.minutes(settings) == nil)
    }

    @Test func looksAreOfTheLettersChosenAndGoOnAsTheyAreTyped() {
        type("אחת שתיים שלוש")
        choose("שתיים")
        view.toggle(\.struck)
        view.toggle(\.italic)
        view.toggle(.above)
        view.dress { $0.behind = TextLook.marker }
        let look = view.body.look(in: NSRange(location: 4, length: 5))
        #expect(look.struck && look.italic && look.script == .above && look.behind == TextLook.marker)
        #expect(view.body.look(in: NSRange(location: 0, length: 3)) == .init())
        view.selectedRange = NSRange(location: 14, length: 0)
        view.toggleBold()
        type(" ארבע")
        #expect(view.body.bold == [TextBody.Span(start: 14, length: 5)] && view.caret.bold)
    }

    @Test func aLookIsAStepOfTheKeyboardsOwnWayBack() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        window.addSubview(view)
        type("אחת")
        let manager = try #require(view.undoManager)
        manager.removeAllActions()
        manager.groupsByEvent = false
        manager.beginUndoGrouping()
        view.selectedRange = NSRange(location: 0, length: 3)
        view.toggleBold()
        manager.endUndoGrouping()
        #expect(view.body.bold.count == 1)
        manager.undo()
        #expect(view.body.bold.isEmpty && view.body.string == "אחת")
        manager.redo()
        #expect(view.body.bold.count == 1)
    }

    /// Shown small and large again, all of the text is drawn: letters at both its ends, at every zoom.
    @Test func allOfALongTextIsDrawnAtEveryZoom() async throws {
        let long = (1...9).map { "שורה \($0) של טקסט ארוך שממלא את כל רוחב התיבה מצד לצד בלי להפסיק באמצע" }.joined(separator: "\n")
        let text = ElementTextView(TextBody(string: long, size: 20), width: 700, dark: false)
        text.bounds.size.height = text.linesHeight
        // Text is drawn only in a window that is on a screen.
        guard let scene = UIApplication.shared.connectedScenes.first(where: { $0 is UIWindowScene }) as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        defer { window.isHidden = true }
        let stage = TextStage()
        stage.addSubview(text)
        window.addSubview(stage)
        window.isHidden = false
        for zoom in [1.2, 0.7, 1.6, 0.7] as [CGFloat] {
            stage.show(text, at: CGPoint(x: 500, y: 400), CGAffineTransform(scaleX: zoom, y: zoom))
            text.sharpen(zoom * 2)
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(250))
            var told = "" // what each layer holds, for the day this fails
            func tell(_ layer: CALayer, _ depth: Int) {
                let image = layer.contents.map { CFGetTypeID($0 as CFTypeRef) == CGImage.typeID ? "image \(($0 as! CGImage).width)x\(($0 as! CGImage).height)" : "\($0)".prefix(90).description } ?? "none"
                told += "\n" + String(repeating: " ", count: depth) + "\(Swift.type(of: layer)) \(layer.frame) scale \(layer.contentsScale) \(image)"
                layer.sublayers?.forEach { tell($0, depth + 1) }
            }
            tell(text.layer, 0)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
            let box = text.convert(text.bounds, to: window), right = try #require(image.cgImage?.cropping(to: CGRect(x: box.maxX - 60 * zoom, y: box.minY, width: 60 * zoom, height: box.height)))
            #expect(Self.dark(right) > 40, "zoom \(zoom)\(told)")
            // The middle of the text takes a touch, and beside it nothing does.
            #expect(stage.hitTest(stage.convert(CGPoint(x: 500, y: 400), from: window), with: nil) != nil)
            #expect(stage.hitTest(stage.convert(CGPoint(x: 5, y: 5), from: window), with: nil) == nil)
        }
    }

    /// How many of its points are dark.
    private static func dark(_ image: CGImage) -> Int {
        var points = [UInt8](repeating: 255, count: image.width * image.height)
        guard let ctx = CGContext(data: &points, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return 0 }
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return points.count { $0 < 110 }
    }

    @Test func theSideAndThePlaceAreOfTheLinesChosen() {
        type("שורה\nline")
        choose("line")
        view.setSide(rightToLeft: false)
        #expect(view.body.rightToLeft && view.body.lines[1]?.rightToLeft == false && view.body.lines[0] == nil)
        view.setAlignment(.middle)
        #expect(view.body.lines[1]?.alignment == .middle && view.body.alignment == nil)
        view.selectedRange = NSRange(location: 0, length: view.textStorage.length)
        view.setAlignment(.left)
        #expect(view.body.alignment == .left && view.body.lines[1]?.alignment == nil)
        view.dressLines { $0.spacing = 2 }
        #expect(view.body.lines[0]?.spacing == 2 && view.body.lines[1]?.spacing == 2)
    }

    @Test func aFormulaIsTypedBetweenTwoSignsAndIsOneLetter() {
        type("אז $x^2$ גדל")
        #expect(view.body.string == "אז \(Formula.mark) גדל" && view.body.plain == "אז $x^2$ גדל")
        #expect(view.body.look(in: NSRange(location: 3, length: 1)).formula == "x^2")
        #expect(view.body.look(in: NSRange(location: 4, length: 4)).formula == nil)
        type(" $5 או 6$") // an amount of money is none
        #expect(view.body.plain.hasSuffix(" $5 או 6$"))
    }

    /// What is drawn of a formula lies in its own line: not over the letters above it, nor under it.
    @Test(arguments: [#"\frac{\frac{a}{b}}{\frac{c}{d}}"#, #"\sum_{i=1}^{n} i"#, "x^2"])
    func aFormulaIsDrawnInItsOwnLine(_ latex: String) throws {
        var body = TextBody(string: "\n\(Formula.mark)\n", size: 24) // empty lines: all that is drawn is the formula
        body.take([.init(start: 1, length: 1, look: .init(formula: latex))])
        let layout = TextLayout(body, width: 300), line = try #require(layout.rows.dropFirst().first).box, over = 40
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (1, true)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 300, height: Int(layout.height) + 2 * over), format: format).image {
            UIColor.white.setFill()
            $0.fill($0.format.bounds)
            layout.draw(at: CGPoint(x: 0, y: over))
        }
        let drawn = try #require(image.cgImage), (width, height) = (drawn.width, drawn.height)
        var grey = [UInt8](repeating: 255, count: width * height)
        try #require(CGContext(data: &grey, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
            .draw(drawn, in: CGRect(x: 0, y: 0, width: width, height: height))
        let inked = (0..<height).filter { row in grey[row * width..<(row + 1) * width].contains { $0 < 160 } }
        let (top, bottom) = (CGFloat(try #require(inked.first) - over), CGFloat(try #require(inked.last) + 1 - over))
        #expect(top >= line.minY - 2 && bottom <= line.maxY + 2, "\(top)–\(bottom) in a line of \(line.minY)–\(line.maxY)")
    }

    @Test func aFormulaIsChangedInItsPlace() {
        view.putFormula("a+b")
        type(" ועוד")
        let at = TextLayout(view.body, width: 400).rect(of: NSRange(location: 0, length: 1))
        var asked: String?
        view.onFormula = { asked = $0 }
        #expect(view.askFormula(at: CGPoint(x: at.midX, y: at.midY)) && asked == "a+b")
        view.putFormula("\\frac{a}{b}")
        #expect(view.body.plain == "$\\frac{a}{b}$ ועוד")
        #expect(!view.askFormula(at: CGPoint(x: 5, y: 5)), "beside it there is none")
    }

    @Test func codeIsTypedLetterForLetterAndGoesOnAsDeep() {
        type("```python def f(x):\nreturn x")
        #expect(view.body.code == .python && view.body.string == "def f(x):\n    return x" && !view.body.rightToLeft)
        #expect(view.autocorrectionType == .no && view.smartQuotesType == .no)
        type("\n- 3")
        #expect(view.body.string.hasSuffix("\n    - 3"), "no list in code")
        view.setCode(nil)
        #expect(view.body.code == nil && view.autocorrectionType != .no)
    }

    @Test func copiedLettersKeepTheirLook() {
        view.board = .withUniqueName()
        type("אחת שתיים")
        choose("שתיים")
        view.toggleBold()
        view.toggle(\.struck)
        view.copy(nil)
        #expect(view.board.string == "שתיים")
        let other = ElementTextView(TextBody(string: ""), width: 400, dark: false)
        other.board = view.board
        type("לפני ", in: other)
        other.paste(nil)
        #expect(other.body.string == "לפני שתיים")
        let look = other.body.look(in: NSRange(location: 5, length: 5))
        #expect(look.bold && look.struck && !other.body.look(in: NSRange(location: 0, length: 4)).bold)
    }

    @Test func aSavedStyleIsPutOn() {
        type("מושג")
        view.selectedRange = NSRange(location: 0, length: 4)
        view.wear(SavedTextStyle(size: 36, colour: [1, 0, 0, 1], font: "Georgia", bold: true))
        #expect(view.worn == SavedTextStyle(size: 36, colour: [1, 0, 0, 1], font: "Georgia", bold: true))
    }
}

/// Tables, graphs and formulas under a hand, on the real canvas with its history.
@MainActor
struct BlocksOnThePageTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: UUID
    let page: UUID
    let manager = UndoManager()
    let view: NotebookCanvasView
    let handle = CanvasHandle()

    var things: ElementLayer { view.things }
    var objects: PageObjects { handle.objects }

    init() throws {
        let made = store.create(title: "מיקרו כלכלה")
        (notebook, page) = (made.id, made.pages[0].id)
        let name = "blocks-\(UUID().uuidString)", settings = try #require(UserDefaults(suiteName: name))
        settings.removePersistentDomain(forName: name)
        view = NotebookCanvasView(store: store, notebookID: notebook, settings: settings)
        view.history = { [manager] _ in manager }
        view.handle = handle
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
    }

    private func turn() async throws { try await Task.sleep(for: .milliseconds(30)) }
    private var typing: ElementTextView? { typed(in: things) }
    private func onPage() -> [PageElement] { store.elements(notebook: notebook, page: page) }
    private func table() -> TableBody? { onPage().first?.text?.table }

    private func type(_ string: String) throws {
        let view = try #require(typing)
        for letter in string.map(String.init) where things.textView(view, shouldChangeTextIn: view.selectedRange, replacementText: letter) {
            view.insertText(letter)
        }
    }

    /// The middle of a cell, on the screen.
    private func middle(_ row: Int, _ column: Int) throws -> CGPoint {
        let element = try #require(onPage().first), inside = TableLayout(try #require(element.text?.table)).inside(.init(row: row, column: column))
        return things.onScreen(CGPoint(x: element.frame.minX + inside.midX, y: element.frame.minY + inside.midY), of: page)
    }

    /// At the head of the notebook a small scroll is enough, and a layout after it is not the way back to the top.
    @Test func theLineBeingTypedStaysOverTheKeyboard() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = view.frame
        window.addSubview(view)
        window.isHidden = false
        defer { window.isHidden = true }
        (view.bars, view.name) = (true, "ביולוגיה")
        view.layoutIfNeeded()
        let canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first)
        let top = canvas.contentOffset.y
        try #require(top < -40)

        objects.mode = .text
        things.tap(at: CGPoint(x: 600, y: 400))
        try type("אברון")
        let text = try #require(typing), end = try #require(text.selectedTextRange?.end)
        func caret() -> CGFloat { text.convert(text.caretRect(for: end), to: view).maxY }
        // The bar of the text would lie over the lower half of the line.
        let keys = caret() + TextBar.height + 2 * TextBar.margin - 8
        let frame = window.convert(CGRect(x: 0, y: keys, width: view.bounds.width, height: view.bounds.height - keys), to: window.screen.coordinateSpace)
        NotificationCenter.default.post(name: UIResponder.keyboardWillChangeFrameNotification, object: nil,
                                        userInfo: [UIResponder.keyboardFrameEndUserInfoKey: frame])
        try await Task.sleep(for: .seconds(1)) // the scroll is animated
        view.setNeedsLayout()
        view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        #expect(things.covered > 0)
        #expect(caret() <= view.bounds.height - things.covered, "the line ends at \(caret()), and the bar begins at \(view.bounds.height - things.covered)")
        #expect(canvas.contentOffset.y > top && canvas.contentOffset.y < 0, "the scroll was a small one")
    }

    @Test func tabGoesFromCellToCellAndEachIsAStepBack() async throws {
        objects.insert(.table(rows: 1, columns: 2, header: true))
        try await turn()
        try type("שם")
        try type("\t")
        try await turn()
        try type("ציון")
        try type("\t") // past the last cell there is a new row
        try await turn()
        try type("דנה")
        things.letGo()
        try await turn()
        #expect(table()?.cells.map { $0.map(\.string) } == [["שם", "ציון"], ["דנה", ""]])
        #expect(table()?.header == true)

        manager.undo()
        #expect(table()?.cells.map { $0.map(\.string) } == [["שם", "ציון"], ["", ""]] || table()?.rows.count == 1)
        while manager.canUndo { manager.undo() }
        #expect(onPage().isEmpty)
        while manager.canRedo { manager.redo() }
        #expect(table()?.string == "שם\tציון\nדנה\t")
    }

    @Test func aTapOnAnotherCellGoesOnThere() async throws {
        objects.insert(.table(rows: 2, columns: 2, header: false))
        try await turn()
        try type("א")
        things.flush()
        things.tap(at: try middle(1, 1))
        try await turn()
        #expect(objects.cell?.place == .init(row: 1, column: 1))
        try type("ד")
        things.letGo()
        #expect(table()?.string == "א\t\n\tד")
    }

    @Test func aRowIsAddedWhereTheCaretIs() async throws {
        objects.insert(.table(rows: 2, columns: 2, header: false))
        try await turn()
        try type("א")
        let height = try #require(things.chosen?.element.frame.height)
        objects.perform(.rowAbove)
        try await turn()
        #expect(objects.cell?.text.string != nil && things.chosen?.element.text?.table?.rows.count == 3)
        #expect(try #require(things.chosen?.element.frame.height) > height)
        things.letGo()
        #expect(table()?.string == "\t\nא\t\n\t")
    }

    @Test func whatIsTypedInACellIsWrittenAfterThePause() async throws {
        objects.insert(.table(rows: 1, columns: 1, header: false))
        try await turn()
        try type("אבג")
        try await Task.sleep(for: .milliseconds(700))
        #expect(table()?.string == "אבג" && typing != nil)
    }

    @Test func aLineOfATableIsDragged() async throws {
        objects.insert(.table(rows: 2, columns: 2, header: false))
        things.letGo()
        try await turn()
        let element = try #require(onPage().first), old = try #require(table())
        // The table runs from the right: the end of its first column is in its middle.
        let line = CGPoint(x: element.frame.maxX - old.columns[0], y: element.frame.midY)
        things.choose(element, on: page)
        #expect(things.take(at: things.onScreen(line, of: page)))
        things.drag(to: things.onScreen(CGPoint(x: line.x - 40, y: line.y), of: page))
        things.drop()
        let new = try #require(table())
        #expect(abs(new.columns[0] - old.columns[0] - 40) < 1 && new.columns[1] == old.columns[1])
        #expect(abs(try #require(onPage().first).frame.maxX - element.frame.maxX) < 1, "the side it starts at stays")
        manager.undo()
        #expect(table() == old)
    }

    @Test func aGraphIsPutChangedAndTakenBack() async throws {
        objects.insert(.graph(GraphBody("x^2")))
        try await turn()
        #expect(onPage().first?.text?.graph == GraphBody("x^2") && onPage().first?.text?.string.contains("x^2") == true)
        let frame = try #require(onPage().first).frame
        things.type() // it is changed on a screen of its own
        #expect(objects.sheet == .graph(GraphBody("x^2")) && typing == nil)
        objects.insert(.graph(GraphBody("x^2", "x + 1")))
        try await turn()
        #expect(onPage().count == 1 && onPage().first?.text?.graph?.functions.count == 2 && onPage().first?.frame == frame)
        manager.undo()
        #expect(onPage().first?.text?.graph == GraphBody("x^2"))
        manager.undo()
        #expect(onPage().isEmpty)
    }

    @Test func thePencilDrawsABoxForANewText() async throws {
        objects.mode = .text
        let from = things.onScreen(CGPoint(x: 200, y: 300), of: page), to = things.onScreen(CGPoint(x: 420, y: 380), of: page)
        #expect(!things.take(at: from), "a finger scrolls")
        #expect(things.take(at: from, draws: true))
        things.drag(to: to)
        things.drop()
        try type("Demand")
        things.letGo()
        try await turn()
        let frame = try #require(onPage().first).frame
        #expect(abs(frame.minX - 200) < 1 && abs(frame.width - 220) < 1 && abs(frame.minY - 300) < 1)
        things.tap(at: things.onScreen(CGPoint(x: 210, y: 306), of: page))
        try type(" curve")
        things.letGo()
        try await turn()
        #expect(onPage().first?.frame.width == frame.width, "also when it is typed in again")
        things.letGo()
        #expect(things.take(at: from, draws: true))
        things.drag(to: CGPoint(x: from.x + 60, y: from.y + 40))
        things.drop(keeps: false) // something took the touch
        #expect(typing == nil && onPage().count == 1)
    }

    @Test func aFormulaIsPutOnThePageAndIntoTheTextThatIsTyped() async throws {
        objects.insert(.formula("\\frac{1}{2}"))
        things.letGo()
        try await turn()
        #expect(onPage().first?.text?.plain == "$\\frac{1}{2}$")
        manager.undo()
        #expect(onPage().isEmpty)
        objects.insert(.text)
        things.tap(at: things.onScreen(CGPoint(x: 400, y: 300), of: page))
        try type("אז ")
        objects.insert(.formula("x_1"))
        things.letGo()
        #expect(onPage().first?.text?.plain == "אז $x_1$")
        // In the file it is what was typed, so that a build without formulas shows it.
        let file = try String(contentsOf: store.directory.appending(path: "\(notebook.uuidString)/\(page.uuidString).elements.json"), encoding: .utf8)
        #expect(file.contains("$x_1$") && !file.contains(Formula.mark))
    }
}
#endif
