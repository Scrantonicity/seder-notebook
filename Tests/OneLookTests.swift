#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// A line has one look: what is under the pencil at the last moment before it lifts is what stays
/// on the page.
@MainActor
struct OneLookTests {
    let store = NotebookStore(directory: tempDirectory())
    let tools: ToolState
    let defaults: UserDefaults
    let view: NotebookCanvasView
    let hand: Writer

    init() throws {
        let notebook = store.create(title: "סטטיסטיקה א")
        let name = "look-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defaults.set(false, forKey: InputSettings.fingerDraws)
        defaults.set(true, forKey: InputSettings.pencilPresses) // it was seen to press before
        tools = ToolState(defaults: defaults, notebook: notebook.id)
        view = NotebookCanvasView(store: store, notebookID: notebook.id, settings: defaults)
        view.tools = tools
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        view.restedAtLift = { 0 }
        hand = Writer(view.paper)
    }

    nonisolated enum Hand: CaseIterable {
        case light, firm, slow
        func force(_ part: CGFloat) -> CGFloat {
            switch self {
            case .light: 0.28 + 0.2 * sin(part * .pi)
            case .firm: 1.5 + sin(part * .pi)
            case .slow: 0.5 + 0.8 * part
            }
        }
        /// Steps to one letter.
        var steps: Int { self == .slow ? 160 : 40 }
    }

    /// A letter written by hand: down, round and back up, with a corner in it.
    private func way(_ part: CGFloat, at: CGPoint, size: CGFloat) -> CGPoint {
        let turn = part * 1.6 * .pi
        return part < 0.75 ? CGPoint(x: at.x + size * (0.5 + 0.45 * cos(turn - 1)), y: at.y + size * (0.5 + 0.45 * sin(turn - 1)))
            : CGPoint(x: at.x + size * (0.5 + 0.45 * cos(1.2 * .pi - 1) + (part - 0.75) * 2), y: at.y + size * (0.5 + 0.45 * sin(1.2 * .pi - 1) + (part - 0.75) * 1.2))
    }

    func write(_ press: Hand, at: CGPoint, size: CGFloat, then lift: () throws -> Void) rethrows {
        hand.down(way(0, at: at, size: size), force: press.force(0))
        for i in 1...press.steps {
            let part = CGFloat(i) / CGFloat(press.steps)
            hand.move(to: way(part, at: at, size: size), force: press.force(part))
        }
        try lift()
    }

    /// What lies over the page in `part` of it, in the page's points: PencilKit's line while it has the
    /// pencil, in its thinnest form, and ours over it.
    func written(_ part: CGRect, scale: CGFloat) -> Picture {
        let zoom = view.paper.zoomScale, offset = view.paper.contentOffset
        return Picture(CGSize(width: part.width * zoom, height: part.height * zoom), scale: scale) { context in
            if hand.isPencilKits {
                let line = hand.stroke, width = PenPressure.size(ofWidth: PenPressure.middle((view.paper.tool as! PKInkingTool).width))
                let points = line.path.map { $0.with(location: $0.location, size: CGSize(width: width, height: width)) }
                let made = PKStroke(ink: line.ink, path: PKStrokePath(controlPoints: points, creationDate: Date()))
                PKDrawing(strokes: [made]).image(from: part, scale: scale * zoom).draw(in: CGRect(x: 0, y: 0, width: part.width * zoom, height: part.height * zoom))
            }
            context.translateBy(x: offset.x - part.minX * zoom, y: offset.y - part.minY * zoom)
            view.line.layer.render(in: context)
        }
    }

    func kept(_ part: CGRect, scale: CGFloat) -> Picture {
        let zoom = view.paper.zoomScale
        return Picture(CGSize(width: part.width * zoom, height: part.height * zoom), scale: scale) { _ in
            view.paper.drawing.image(from: part, scale: scale * zoom).draw(in: CGRect(x: 0, y: 0, width: part.width * zoom, height: part.height * zoom))
        }
    }

    nonisolated struct Case: CustomTestStringConvertible {
        var pen: CGFloat, hand: Hand, close: Bool
        var testDescription: String { "pen \(pen), \(hand)\(close ? ", as close as can be" : "")" }
        static let all = [0.3, 0.5, 1, 2].flatMap { pen in Hand.allCases.flatMap { hand in [false, true].map { Case(pen: pen, hand: hand, close: $0) } } }
    }

    /// Nothing changes when the pencil lifts: not the width of the line, not its place, not its colour.
    @Test(arguments: Case.all) func theLineStaysAsItWasUnderThePencil(_ what: Case) async throws {
        tools.setWidth(what.pen)
        (view.tools, view.tools) = (nil, tools)
        let paper = view.paper, at = CGPoint(x: 200, y: 200), size: CGFloat = what.close ? 4 : 16
        if what.close {
            paper.setZoomScale(paper.maximumZoomScale, animated: false)
            paper.contentOffset = CGPoint(x: (at.x - 10) * paper.zoomScale, y: (at.y - 10) * paper.zoomScale)
            view.layoutIfNeeded()
        }
        let part = CGRect(origin: at, size: CGSize(width: size, height: size)).insetBy(dx: what.close ? -2 : -3, dy: what.close ? -2 : -3), scale: CGFloat = what.close ? 6 : 12
        var before: Picture?
        write(what.hand, at: at, size: size) {
            before = written(part, scale: scale)
            hand.up()
        }
        // It is in the drawing in the frame of the lift, and that is what the page shows from then on.
        #expect(paper.drawing.strokes.count == 1)
        guard paper.drawing.strokes.isEmpty == false || hand.isPencilKits else { return }
        if paper.drawing.strokes.isEmpty {
            hand.land()
            try await Task.sleep(for: .seconds(1)) // whatever is still to be made of it
        }
        let after = kept(part, scale: scale), apart = before!.apart(from: after)
        print("MEASURE look, \(what.testDescription): edges \(apart) of the screen's points apart, ink before \(before!.ink), after \(after.ink)")
        #expect(apart <= 1 / 3, "\(apart) of the screen's points")
        #expect(abs(before!.colour - after.colour) < 0.02)
    }

    /// The dashes and the dots of the pen are there from the first touch on, each where it stays: they do
    /// not take the place of a whole line when the pencil lifts.
    @Test(arguments: [LineStyle.dashed, .dotted], [true, false]) func dashesStayAsTheyWereUnderThePencil(_ line: LineStyle, presses: Bool) async throws {
        defaults.set(presses, forKey: InputSettings.pencilPresses)
        tools.style.line = line
        (view.tools, view.tools) = (nil, tools)
        let paper = view.paper, at = CGPoint(x: 200, y: 200), size: CGFloat = 80
        let part = CGRect(origin: at, size: CGSize(width: size, height: size)).insetBy(dx: -6, dy: -6)
        var before: Picture?
        // The slow hand's line is long enough for its first dots to be done with before it lifts.
        write(presses ? .firm : .slow, at: at, size: size) {
            before = written(part, scale: 12)
            hand.up()
        }
        if hand.isPencilKits { hand.land() }
        try await Task.sleep(for: .seconds(1)) // whatever is still to be made of it
        let after = kept(part, scale: 12), apart = before!.apart(from: after)
        print("MEASURE look, \(line): edges \(apart) of the screen's points apart, ink before \(before!.ink), after \(after.ink)")
        #expect(paper.drawing.strokes.count > 5 && Set(paper.drawing.strokes.map(\.path.creationDate)).count == 1)
        #expect(apart <= 1 / 3, "\(apart) of the screen's points")
        #expect(abs(before!.ink - after.ink) < 0.1 * after.ink && abs(before!.colour - after.colour) < 0.02)
    }
}

extension Picture {
    /// The furthest any edge of one lies from the ink of the other, in points; no more than 6 is told apart.
    func apart(from other: Picture) -> CGFloat {
        let (a, b) = (there, other.there), high = a.count / wide, most = Int(6 * scale)
        func furthest(_ a: [Bool], _ b: [Bool]) -> Int {
            var worst = 0
            for y in 0..<high {
                for x in 0..<wide where a[y * wide + x] && !b[y * wide + x] {
                    var near = most * most
                    let reach = most
                    for dy in -reach...reach where dy * dy < near && (0..<high).contains(y + dy) {
                        for dx in -reach...reach where dy * dy + dx * dx < near && (0..<wide).contains(x + dx) && b[(y + dy) * wide + x + dx] { near = dy * dy + dx * dx }
                    }
                    worst = max(worst, near)
                }
            }
            return worst
        }
        return CGFloat(max(furthest(a, b), furthest(b, a))).squareRoot() / scale
    }

    private var there: [Bool] { stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] > 127 } }
    /// How much of it is covered, in square points.
    var ink: CGFloat { stride(from: 3, to: pixels.count, by: 4).reduce(0) { $0 + CGFloat(pixels[$1]) / 255 } / (scale * scale) }
    /// How light the ink is where it is whole.
    var colour: CGFloat {
        let whole = stride(from: 0, to: pixels.count, by: 4).filter { pixels[$0 + 3] > 250 }
        return whole.reduce(0) { $0 + CGFloat(pixels[$1]) + CGFloat(pixels[$1 + 1]) + CGFloat(pixels[$1 + 2]) } / CGFloat(max(1, whole.count)) / 765
    }
}
#endif
