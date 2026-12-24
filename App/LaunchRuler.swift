import PencilKit
import SwiftUI

/// The pictures of the ruler, of measuring to scale, of the arc around the pencil's tip and of the
/// bar at a side.
extension Launch {
    /// A plan of a room, five metres along its lower wall: its length, its area, and a line that
    /// is told in centimetres.
    static func seedRuler(_ store: NotebookStore) -> UUID? {
        let title = "מדידות · תוכנית חדר"
        if let made = store.liveNotebooks.first(where: { $0.title == title }) { return made.id }
        let notebook = store.create(title: title, paper: .grid)
        guard let scale = Measure(points: 400, are: 5, .metre) else { return nil }
        store.setScale(scale, in: notebook.id)
        func line(_ from: CGPoint, _ to: CGPoint, _ unit: MeasureUnit, z: Int) -> PageElement {
            var body = ShapeBody(form: .line, colour: ToolKind.penColours[2], width: 2.5)
            body.measure = scale
            body.measure?.unit = unit
            let laid = body.laid(from: from, to: to)
            return PageElement(frame: laid.frame, kind: .shape(laid.body), z: z)
        }
        var area = ShapeBody(form: .rectangle, colour: ToolKind.penColours[1], width: 2.5,
                             fill: Array(ToolKind.penColours[1].prefix(3)) + [Measure.ground])
        area.measure = scale
        store.save([PageElement(frame: CGRect(x: 150, y: 170, width: 400, height: 300), kind: .shape(area), z: 0),
                    line(CGPoint(x: 150, y: 520), CGPoint(x: 550, y: 520), .metre, z: 1),
                    line(CGPoint(x: 600, y: 470), CGPoint(x: 600, y: 230), .centimetre, z: 2)],
                   notebook: notebook.id, page: notebook.pages[0].id)
        return notebook.id
    }

    /// The screen of one of those pictures. Places are on the screen.
    static func showRuler(_ screen: String, on page: UUID?, _ canvas: CanvasHandle, _ tools: ToolState, open: Binding<ToolBarOpen>) {
        guard let view = canvas.view else { return }
        switch screen {
        case "ruler-on", "ruler-angle":
            view.toggleRuler()
            let middle = view.ruler.shown?.middle ?? .zero
            // Two fingers a quarter of a right angle apart from where they came down.
            view.ruler.down(1, at: CGPoint(x: middle.x - 150, y: middle.y), time: 0)
            view.ruler.down(2, at: CGPoint(x: middle.x + 150, y: middle.y), time: 0)
            view.ruler.move(2, to: CGPoint(x: middle.x + 130, y: middle.y - 75))
            view.ruler.up(1, time: 1)
            view.ruler.up(2, time: 1)
            if screen == "ruler-angle" {
                view.ruler.perform(.measure)
                view.ruler.perform(.complete)
            }
        case "ruler-measure", "ruler-measure-half":
            guard let page, let line = view.things.elements(on: page).last(where: { $0.shape?.measure != nil }) else { return }
            canvas.measures.begin(.length, with: tools)
            view.things.choose(line, on: page)
        case "ruler-hover":
            tools.tap(.eraser)
            tools.style.eraser = .whole
            view.hover.show(at: CGPoint(x: view.bounds.midX, y: view.bounds.midY), angle: 0, asOnTheIPad: true)
        case "ruler-arc":
            tools.tap(.highlighter)
            view.pencilAsked(.palette, at: CGPoint(x: view.bounds.midX, y: view.bounds.midY))
        // "ruler-bar-right", "ruler-bar-left-half": the bar at a side (`prepareSample`); "ruler-bar-page": its second page.
        case "ruler-bar-page": open.wrappedValue.turn(of: 2)
        case "ruler-bar-right", "ruler-bar-left-half", "ruler-order":
            if let second = tools.copy(ToolSlot(.ballPen)) {
                tools.tap(second)
                tools.chooseColour(3)
            }
        default: break
        }
    }
}
