import PencilKit
import SwiftUI

/// The pictures of typing: straight on the page and over its end, lists, a loop round typed lines,
/// a box with marks in it, and a table with ink in its cells. The letters are typed, not laid
/// there, so that a picture shows what typing does.
extension Launch {
    private static let typedLines = """
    מבוא לסוציולוגיה
    חברה היא קבוצה גדולה של אנשים שחיים יחד ומחזיקים במוסדות משותפים.
    לקרוא את פרק 2
    לסכם את ההרצאה
    נורמות
    תפקידים
    The term role comes from the theatre.
    """

    static func seedTyping(_ store: NotebookStore, for screen: String) -> UUID? {
        let notebook = store.create(title: "סוציולוגיה · הרצאה 2"), page = notebook.pages[0].id
        switch screen {
        case "typed-box", "typed-night":
            var text = TextBody(string: "נורמה היא כלל התנהגות\nשרוב החברים בקבוצה מצפים לו.", size: 24, rightToLeft: true)
            for (words, colour) in zip(["כלל התנהגות", "מצפים"], TextLook.behinds) {
                text.take(text.dressed((text.string as NSString).range(of: words)) { $0.behind = colour.parts })
            }
            var boxed = text
            boxed.changeGround { ($0.colour, $0.square) = ([0.86, 0.92, 0.98, 1], true) }
            store.save([PageElement(frame: CGRect(x: 330, y: 90, width: 370, height: 90), kind: .text(text)),
                        PageElement(frame: CGRect(x: 330, y: 240, width: 370, height: 110), kind: .text(boxed), z: 1)],
                       notebook: notebook.id, page: page)
            if screen == "typed-night" { store.setNight(true, in: notebook.id) }
        case "typed-table":
            var table = TableBody(rows: 4, columns: 3, width: 600, like: TextBody(string: "", size: 18))
            for (row, cells) in [["מושג", "הגדרה", "דוגמה"], ["נורמה", "כלל התנהגות", ""], ["תפקיד", "מה שמצפים ממי שממלא אותו", ""], ["סטטוס", "מקום בחברה", ""]].enumerated() {
                for (column, cell) in cells.enumerated() { table[.init(row: row, column: column)].string = cell }
            }
            store.save([PageElement(frame: CGRect(x: 80, y: 100, width: 600, height: 200), kind: .text(TextBody(.table(table), size: 18)))],
                       notebook: notebook.id, page: page)
            store.save(PKDrawing(strokes: writing("THE", at: CGPoint(x: 110, y: 143), size: 18) + writing("COT", at: CGPoint(x: 110, y: 178), size: 18)),
                       notebook: notebook.id, page: page)
        default: break
        }
        return notebook.id
    }

    static func showTyping(_ screen: String, _ view: NotebookCanvasView, _ objects: PageObjects, _ tools: ToolState, on page: UUID) async {
        if ["typed-box", "typed-table"].contains(screen), let element = view.things.elements(on: page).last {
            view.things.choose(element, on: page)
            return view.things.perform(.edit)
        }
        guard screen != "typed-night" else { return }
        objects.mode = .text
        try? await Task.sleep(for: .milliseconds(600)) // the caret comes with the tool
        guard screen != "typed-start", let text = view.things.openText else { return }
        guard screen != "typed-over" else {
            return text.insertText((1...9).map { "\($0). \(typedLines)" }.joined(separator: "\n"))
        }
        text.insertText(typedLines)
        func lines(_ first: String, _ last: String, _ make: () -> Void) {
            let letters = text.textStorage.string as NSString, from = letters.range(of: first)
            text.selectedRange = NSRange(location: from.location, length: NSMaxRange(letters.range(of: last)) - from.location)
            make()
        }
        lines("מבוא", "לסוציולוגיה") { text.setStyle(.title) }
        lines("לקרוא", "ההרצאה") { text.makeList(.checks) }
        lines("נורמות", "תפקידים") { text.makeList(.bullets) }
        lines("תפקידים", "תפקידים") { text.indent(by: 1) }
        guard screen == "typed-lasso" else { return }
        view.things.letGo()
        objects.mode = .ink
        guard let own = view.things.elements(on: page).first, let body = own.text else { return }
        let rows = TextLayout(body, width: own.frame.width).rows.map { $0.box.offsetBy(dx: own.frame.minX, dy: own.frame.minY) }
        guard rows.count > 4 else { return }
        let (top, bottom) = (rows[rows.count - 5].midY - 4, rows[rows.count - 4].midY + 4)
        tools.tap(.lasso)
        view.lasso.take([CGPoint(x: 0, y: top), CGPoint(x: 760, y: top), CGPoint(x: 760, y: bottom), CGPoint(x: 0, y: bottom)], on: page)
    }
}
