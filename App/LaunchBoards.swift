import PencilKit
import SwiftUI

/// The boards of the pictures: one with things and writing on every side of where it began, one
/// that is spread too far for a screen, and an empty one.
extension Launch {
    /// "board" is all of it on the screen, "board-half" the same in a window half an iPad wide;
    /// "board-away" a part with nothing on it, "board-lines" and "board-plain" the other grounds,
    /// "board-joined" a box that a tap at the side of another put there. "board-spread" is the wide
    /// one, "board-new" the empty one, and "board-row" a new notebook, whose row offers a board.
    static func seedBoard(_ store: NotebookStore, for screen: String) -> UUID? {
        func made(_ title: String, _ make: () -> Notebook) -> Notebook {
            store.liveNotebooks.first { $0.title == title } ?? make()
        }
        switch screen {
        case "board-new": return made("לוח ריק") { store.createBoard(title: "לוח ריק") }.id
        case "board-row": return made("מחברת חדשה") { store.create(title: "מחברת חדשה") }.id
        case "board-spread":
            return made("כל הסמסטר") {
                let board = store.createBoard(title: "כל הסמסטר")
                let ink = [CGPoint(x: -9000, y: -5000), CGPoint(x: 9000, y: 6000), CGPoint(x: 1500, y: 0)].flatMap { place in
                    (0..<6).flatMap { scribble(from: CGPoint(x: place.x, y: place.y + CGFloat($0) * 420), length: 2600, height: 130, width: 18) }
                }
                store.save(PKDrawing(strokes: ink), notebook: board.id, page: board.pages[0].id)
                return board
            }.id
        default:
            let board = made("שיווק · מפת הפרק") {
                let board = store.createBoard(title: "שיווק · מפת הפרק")
                store.save(map, notebook: board.id, page: board.pages[0].id)
                let ink = [CGPoint(x: 1290, y: 260), CGPoint(x: 1290, y: 300), CGPoint(x: -230, y: 820), CGPoint(x: -230, y: 860), CGPoint(x: -230, y: 900),
                           CGPoint(x: 520, y: 90), CGPoint(x: 520, y: 130)].flatMap { scribble(from: $0, length: 260, width: 2.8) }
                store.save(PKDrawing(strokes: ink), notebook: board.id, page: board.pages[0].id)
                return board
            }
            let ground: Paper = switch screen { case "board-lines": .lined; case "board-plain": .blank; default: .dotted }
            store.setPaper(ground, color: .white, pages: nil, in: board.id)
            return board.id
        }
    }

    /// What is done on the board before its picture.
    static func showBoard(_ screen: String, on view: NotebookCanvasView, page: UUID) async {
        switch screen {
        case "board-away": view.go(to: CGPoint(x: Board.middle.x + 6000, y: Board.middle.y), zoom: Board.full)
        case "board-lines", "board-plain": view.go(to: CGPoint(x: Board.middle.x + 390, y: Board.middle.y + 540), zoom: Board.full * 0.75)
        case "board-spread":
            // It is said for a moment only, and nobody knows when the picture is taken.
            for _ in 0..<5 {
                view.showAllAsked()
                try? await Task.sleep(for: .seconds(3))
            }
        case "board-joined":
            guard let box = view.things.elements(on: page).first(where: { $0.letters?.string == "הפצה" }) else { return }
            view.go(to: CGPoint(x: Board.middle.x + 390, y: Board.middle.y + 900), zoom: Board.full)
            view.things.choose(box, on: page)
            _ = view.things.addJoined(at: .init(page: page, at: CGPoint(x: box.frame.midX, y: box.frame.maxY)))
        default: break
        }
    }

    /// A subject in the middle and what belongs to it around, joined by lines of every way.
    private static var map: [PageElement] {
        func box(_ form: ShapeBody.Form, _ x: CGFloat, _ y: CGFloat, _ colour: Int, _ words: String, z: Int) -> PageElement {
            let own = ToolKind.penColours[colour]
            var thing = PageElement(frame: CGRect(x: x, y: y, width: 190, height: 110),
                                    kind: .shape(ShapeBody(form: form, colour: own, width: 2.5, fill: Array(own.prefix(3)) + [0.2])), z: z)
            var letters = TextBody(string: words, size: 20)
            letters.alignment = .middle
            thing.letters = letters
            return thing
        }
        func line(_ from: PageElement, _ side: ShapeBody.Side, _ to: PageElement, _ other: ShapeBody.Side, _ route: ShapeBody.Route, z: Int) -> PageElement {
            var body = ShapeBody(form: .line, colour: TextBody.black, width: 2)
            body.route = route
            body.end.head = .arrow
            (body.start.hold, body.end.hold) = (PageElements.hold(side, of: from), PageElements.hold(other, of: to))
            let laid = body.laid(from: PageElements.holdPoint(side, of: from), to: PageElements.holdPoint(other, of: to))
            return PageElement(frame: laid.frame, kind: .shape(laid.body), z: z)
        }
        let middle = box(.ellipse, 290, 480, 1, "שיווק", z: 0)
        let market = box(.rectangle, 720, 230, 3, "מחקר שוק", z: 1)
        let people = box(.diamond, 720, 600, 2, "קהל יעד", z: 2)
        let thing = box(.rectangle, -180, 230, 1, "מוצר", z: 3)
        let price = box(.polygon, -180, 620, 3, "מחיר", z: 4)
        let ways = box(.rectangle, 290, 820, 2, "הפצה", z: 5)
        var why = line(middle, .right, people, .left, .curved, z: 7)
        why.letters = TextBody(string: "למי?", size: 18)
        let note = TextBody(string: "למבחן: ארבעת המרכיבים, ודוגמה לכל אחד", note: .yellow)
        let list = TextBody(string: "☑ לקרוא פרק 2\n☐ לסכם את ההרצאה\n☐ לבחור מותג לעבודה", size: 18)
        return [middle, market, people, thing, price, ways,
                line(middle, .right, market, .left, .elbow, z: 6), why,
                line(middle, .left, thing, .right, .elbow, z: 8),
                line(middle, .left, price, .right, .curved, z: 9),
                line(middle, .bottom, ways, .top, .straight, z: 10),
                PageElement(frame: CGRect(x: -480, y: 180, width: 200, height: 200), kind: .text(note), z: 11, angle: -4),
                PageElement(frame: CGRect(x: 990, y: 590, width: 300, height: 130), kind: .text(list), z: 12)]
    }
}
