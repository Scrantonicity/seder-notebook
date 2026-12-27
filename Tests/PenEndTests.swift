#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// How a hand ends what it writes. The pencil is seen to slide on for some samples while its force
/// falls to nothing, and once more in the place where it was found to be gone. All of it in the
/// points of the screen, down a straight line, unless the line turns.
nonisolated struct Ending: Sendable, CustomTestStringConvertible {
    var name: String
    /// Samples in a second.
    var rate = 240.0
    /// The speed from one 240th of a second to the next, from a little before the end on.
    var pace: CGFloat = 1
    /// In how many samples the force falls to nothing, and how far from the last of them the touch ends.
    var falls = 4
    var beyond: CGFloat = 1
    /// After how many frames the force of a sample is known. What is not known at the lift never is.
    var late = 0
    /// The line turns back up at the end of the letter, and goes on for a while.
    var turns = false
    var length: CGFloat = 26
    var speed: CGFloat = 250
    var testDescription: String { "\(name), \(Int(rate)) a second" }

    struct Sample { var place: CGPoint, time: TimeInterval, force: CGFloat }

    /// All the places the pencil tells, how many of them are of the letter itself, and where it is gone.
    var samples: (all: [Sample], firm: Int, end: CGPoint) {
        let step = 1 / rate, slower = pow(pace, 240 / rate)
        var (all, y, speed) = ([Sample(place: .zero, time: 0, force: 0.4)], CGFloat(0), speed)
        func add(_ force: CGFloat) { all.append(Sample(place: CGPoint(x: 0, y: y), time: Double(all.count) * step, force: force)) }
        while y < length {
            if length - y < 6, speed > 40 { speed *= slower }
            y += speed * step
            add(min(1, 0.4 + CGFloat(all.count) * 0.15 * 240 / rate))
        }
        if turns {
            for _ in 0..<Int(rate / 20) {
                y -= speed * step
                add(1)
            }
        }
        let firm = all.count, way: CGFloat = turns ? -1 : 1
        for i in 0..<falls {
            speed *= slower
            y += way * speed * step
            add(1 - CGFloat(i + 1) / CGFloat(falls + 1))
        }
        return (all, firm, CGPoint(x: 0, y: y + way * beyond))
    }

    static let all: [Ending] = [120.0, 240].flatMap { rate in [
        Ending(name: "slows and lifts", rate: rate, pace: 0.85, falls: 4, beyond: 1),
        Ending(name: "slows, lifts slowly", rate: rate, pace: 0.85, falls: 8, beyond: 1),
        Ending(name: "lifts as it goes", rate: rate, falls: 3, beyond: 2),
        Ending(name: "lifts as it goes, slowly", rate: rate, falls: 6, beyond: 3),
        Ending(name: "speeds off", rate: rate, pace: 1.08, falls: 4, beyond: 6),
        Ending(name: "the force is told late", rate: rate, falls: 4, beyond: 3, late: 3),
        Ending(name: "slows, and the force is told late", rate: rate, pace: 0.85, falls: 6, beyond: 2, late: 3),
        Ending(name: "turns sharply", rate: rate, falls: 4, beyond: 1, turns: true),
    ] }
}

/// The end of a letter: what the pencil leaves behind as it goes off the glass, and how far ahead of it
/// the line is drawn.
@MainActor
struct PenEndTests {
    let store = NotebookStore(directory: tempDirectory())
    let tools: ToolState
    let defaults: UserDefaults
    let view: NotebookCanvasView
    let hand: Writer
    private var zoom: CGFloat { view.paper.zoomScale }
    private var pen: CGFloat { tools.style.width(of: .ballPen) }

    init() throws {
        let notebook = store.create(title: "סטטיסטיקה א")
        let name = "end-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defaults.set(false, forKey: InputSettings.fingerDraws)
        defaults.set(true, forKey: InputSettings.pencilPresses)
        tools = ToolState(defaults: defaults, notebook: notebook.id)
        view = NotebookCanvasView(store: store, notebookID: notebook.id, settings: defaults)
        view.tools = tools
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        view.restedAtLift = { 0 }
        hand = Writer(view.paper)
    }

    /// The lowest place the line under the pencil is drawn to, on the page.
    private var lowest: CGFloat {
        func under(_ layer: CALayer) -> [CGFloat] {
            let own = (layer as? CAShapeLayer)?.path.map { $0.isEmpty ? [] : [$0.boundingBoxOfPath.maxY] } ?? []
            return own + (layer.sublayers ?? []).flatMap(under)
        }
        return under(view.line.layer).max() ?? -.infinity
    }

    /// What one ending left, in the points of the screen.
    struct Left {
        /// How far the ink goes past the last place of the letter itself, and past the last place the pencil told; how wide it is there.
        var tail: CGFloat = 0, added: CGFloat = 0, width: CGFloat = 0
        /// How far the line under the pencil went past where the pencil was a sixtieth of a second later, at most, and for how many frames by more than half a point.
        var ahead: CGFloat = 0, frames = 0
        /// How far the end of the line moved when the pencil lifted.
        var jump: CGFloat = 0
        var stroke: PKStroke?
    }

    /// The pencil writes `samples` from `at` on, in frames of a 120th of a second.
    @discardableResult
    func write(_ samples: [Ending.Sample], firm: Int, end: CGPoint, late: Int = 0, rate: Double, at: CGPoint, gone: Double? = nil) -> Left {
        let zoom = zoom, begun = ProcessInfo.processInfo.systemUptime, half = PenPressure.width(force: 1, pen: pen) / 2
        func on(_ place: CGPoint) -> CGPoint { CGPoint(x: at.x + place.x / zoom, y: at.y + place.y / zoom) }
        func pencil(_ sample: Ending.Sample, _ i: Int) -> Pencil {
            let new = Pencil()
            (new.at, new.press, new.seconds, new.stage, new.index) = (on(sample.place), sample.force, begun + sample.time, .moved, 100 + i)
            return new
        }
        var left = Left(), told: [(touch: Pencil, frame: Int)] = [], known = samples[0].force, next = 1, frame = 0
        hand.down(on(samples[0].place), force: samples[0].force, at: begun)
        while next < samples.count {
            frame += 1
            let last = max(next, min(samples.count - 1, Int((Double(frame) / 120 * rate).rounded())))
            let new = (next...last).map { i in
                let touch = pencil(samples[i], i)
                if late > 0 { (touch.press, touch.isGuess) = (known, true) }
                return touch
            }
            told += new.map { ($0, frame) }
            // As far as the system looks ahead, at the speed of the last two places.
            let (a, b) = (samples[last - 1].place, samples[last].place)
            let guess = (1...max(1, Int(rate / 60))).map { i in
                let place = CGPoint(x: b.x + (b.x - a.x) * CGFloat(i), y: b.y + (b.y - a.y) * CGFloat(i))
                return pencil(.init(place: place, time: samples[last].time + Double(i) / rate, force: new.last!.press), 0)
            }
            hand.go(new, guess: guess)
            next = last + 1
            if late > 0 {
                let now = told.filter { $0.touch.isGuess && $0.frame <= frame - late }.map(\.touch)
                for touch in now {
                    (touch.isGuess, touch.press) = (false, samples[touch.index - 100].force)
                    known = touch.press
                }
                hand.tells(now)
            }
            // The rest of the way: where the pencil is by the time this can be seen.
            let there = samples.prefix { $0.time <= samples[last].time + 1.0 / 60 + 1e-6 }.map(\.place.y).max()!
            let past = (lowest - half - on(CGPoint(x: 0, y: there)).y) * zoom
            left.ahead = max(left.ahead, past)
            if past > 0.5 { left.frames += 1 }
        }
        let before = lowest
        hand.up(at: on(end), after: gone ?? 1 / rate)
        guard let stroke = view.paper.drawing.strokes.last, let last = stroke.path.last else { return left }
        left.stroke = stroke
        let up: CGFloat = end.y < samples.last!.place.y ? -1 : 1
        left.tail = up * (last.location.y - on(samples[firm - 1].place).y) * zoom
        left.added = up * (last.location.y - on(samples.last!.place).y) * zoom
        left.width = PenPressure.width(ofSize: last.size.width) * zoom
        left.jump = up > 0 ? (last.location.y + PenPressure.width(ofSize: last.size.width) / 2 - before) * zoom : 0
        return left
    }

    @discardableResult
    func write(_ ending: Ending, at: CGPoint = CGPoint(x: 200, y: 200)) -> Left {
        let (all, firm, end) = ending.samples
        return write(all, firm: firm, end: end, late: ending.late, rate: ending.rate, at: at)
    }

    private func said(_ number: CGFloat) -> String { String(format: "%.1f", number) }

    /// What the pencil does as it goes off the glass is no writing: nothing is added when it is gone, and
    /// the line is closed where the hand let go.
    @Test(arguments: Ending.all) func theLineEndsWhereTheHandLetGo(_ ending: Ending) throws {
        let left = write(ending), (all, firm, _) = ending.samples
        try #require(left.stroke != nil)
        // The last place where the hand still pressed four tenths of what it did.
        let pressed = all.lastIndex { $0.force >= 0.4 }!, most = abs(all[pressed].place.y - all[firm - 1].place.y)
        let slid = abs(all.last!.place.y - all[firm - 1].place.y), own = PenPressure.width(force: 1, pen: pen) * zoom
        print("MEASURE end, \(ending.testDescription): the pencil slid \(said(slid)) and was gone \(said(ending.beyond)) on; ink \(said(left.tail)) past the letter, \(said(left.added)) past the last place, \(said(left.width)) wide of \(said(own)); it moved \(said(left.jump)) at the lift")
        #expect(left.added < 0.05, "\(left.added) was added by the lift")
        // A force that is not known yet is taken to fall evenly until the lift, which is right within two samples.
        #expect(left.tail <= most + (ending.late > 0 ? 2.5 : 0.1), "\(left.tail) past the letter, where the hand pressed for \(most)")
    }

    /// Where the pencil was found to be gone: a frame or two after its last place, to the side or back, the
    /// way the hand goes next.
    nonisolated struct Gone: Sendable, CustomTestStringConvertible {
        var far: CGFloat, back: Bool, frames: Int, tall: CGFloat
        var testDescription: String { "\(far) points \(back ? "back" : "aside"), \(frames) frames later, a letter of \(tall)" }
        static let all = [5.0, 8, 12].flatMap { far in [false, true].flatMap { back in [1, 2].flatMap { frames in [30.0, 50].map { Gone(far: far, back: back, frames: frames, tall: $0) } } } }
    }

    /// The hand is on its way to the next letter when the pencil is found to be gone. No ink goes there with it.
    @Test(arguments: Gone.all) func theWayToTheNextLetterIsNoInk(_ gone: Gone) throws {
        let at = CGPoint(x: 200, y: 200), all = (0...24).map { i in
            Ending.Sample(place: CGPoint(x: 0, y: gone.tall * CGFloat(i) / 24), time: Double(i) / 240, force: min(1, 0.4 + CGFloat(i) * 0.15))
        }
        let end = CGPoint(x: gone.back ? -gone.far * 0.6 : -gone.far, y: gone.tall - (gone.back ? gone.far * 0.8 : 0))
        let stroke = try #require(write(all, firm: all.count, end: end, rate: 240, at: at, gone: Double(gone.frames) / 60).stroke)
        let last = stroke.path.last!.location, apart = hypot((last.x - at.x) * zoom, (last.y - at.y) * zoom - gone.tall)
        print("MEASURE gone, \(gone.testDescription): \(said(apart)) of ink past the last place")
        #expect(apart < 0.1, "\(apart) of ink to where the pencil was gone")
    }

    /// The line is drawn ahead of the pencil only as far as the hand goes there.
    @Test(arguments: Ending.all) func theLineIsNotDrawnWhereTheHandDoesNotGo(_ ending: Ending) {
        let left = write(ending)
        print("MEASURE ahead, \(ending.testDescription): \(said(left.ahead)) past where the pencil went, for \(left.frames) frames")
        #expect(left.ahead <= 1 && left.frames <= 1, "\(left.ahead) for \(left.frames) frames")
    }

    // MARK: What is written stays whole

    /// Small and fast marks: places in the points of the screen, 240 a second, with their forces.
    nonisolated enum Mark: String, CaseIterable {
        case dot, slidDot, comma, yod, tick, fastTick, flick
        var samples: (all: [Ending.Sample], end: CGPoint) {
            func along(_ count: Int, _ way: (CGFloat) -> CGPoint, _ force: (CGFloat) -> CGFloat) -> [Ending.Sample] {
                (0..<count).map { i in
                    let part = CGFloat(i) / CGFloat(count - 1)
                    return .init(place: way(part), time: Double(i) / 240, force: force(part))
                }
            }
            func arch(_ part: CGFloat) -> CGFloat { 0.2 + 0.8 * sin(part * .pi) }
            switch self {
            case .dot: return (along(8, { CGPoint(x: 0, y: 0.3 * $0) }, arch), CGPoint(x: 0, y: 0.5))
            case .slidDot: return (along(12, { CGPoint(x: 0, y: 0.3 * $0) }, arch), CGPoint(x: -1, y: 4))
            case .comma: return (along(14, { CGPoint(x: -4 * $0 * $0, y: 8 * $0) }, arch), CGPoint(x: -4.4, y: 8.4))
            case .yod: return (along(16, { CGPoint(x: 3 * sin($0 * 2), y: 10 * $0) }, arch), CGPoint(x: 2.6, y: 10.5))
            case .tick: return (along(3, { CGPoint(x: 0, y: 20 * $0) }, { 0.5 + 0.3 * $0 }), CGPoint(x: 0, y: 31))
            case .fastTick: return (along(6, { CGPoint(x: 10 * $0, y: 40 * $0 * $0) }, { 0.5 + 0.6 * $0 }), CGPoint(x: 11.5, y: 52))
            // A letter that ends in a swing of the hand: its force falls all along it.
            case .flick:
                let down = along(20, { CGPoint(x: 0, y: 24 * $0) }, { min(1, 0.4 + 3 * $0) })
                let up = along(17, { CGPoint(x: 22 * $0, y: 24 + 20 * $0) }, { 1 - 0.9 * $0 }).dropFirst().enumerated()
                    .map { Ending.Sample(place: $1.place, time: Double(20 + $0) / 240, force: $1.force) }
                return (down + up, CGPoint(x: 23.5, y: 45))
            }
        }
    }

    /// A dot, a comma, a letter of one short line, a fast tick and a swing of the hand are written whole.
    @Test(arguments: Mark.allCases) func whatIsWrittenStaysWhole(_ mark: Mark) throws {
        let (all, end) = mark.samples, at = CGPoint(x: 200, y: 200)
        let stroke = try #require(write(all, firm: all.count, end: end, rate: 240, at: at).stroke)
        let last = stroke.path.last!, ink = CGPoint(x: (last.location.x - at.x) * zoom, y: (last.location.y - at.y) * zoom)
        let widths = stroke.path.map { PenPressure.width(ofSize: $0.size.width) * zoom }
        let whole = hypot(all.last!.place.x, all.last!.place.y), short = hypot(all.last!.place.x - ink.x, all.last!.place.y - ink.y)
        print("MEASURE mark, \(mark.rawValue): ends \(said(short)) from the last place it told, \(said(whole)) from its begin; \(said(widths.min()!)) to \(said(widths.max()!)) wide")
        #expect(view.paper.drawing.strokes.count == 1 && widths.min()! > 0.3)
        switch mark {
        case .dot, .slidDot: #expect(stroke.path.allSatisfy { hypot($0.location.x - at.x, $0.location.y - at.y) * zoom < 1 }, "a dot with a tail")
        case .tick: #expect(ink.y >= 20) // so short a touch is written to where it ended
        case .fastTick: #expect(ink.y >= 40 - 0.01)
        default: #expect(short < 0.1)
        }
    }

    // MARK: Frames

    /// However often the pencil tells of itself in a frame, the line is drawn once in it; and without the
    /// frames of a pencil that writes, at once.
    @Test func theLineIsDrawnOnceInAFrame() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 300)), line = PressureLine()
        window.addSubview(line)
        window.isHidden = false
        line.layoutIfNeeded()
        var drawn = 0
        line.redraw = { _ in drawn += 1 }
        line.told()
        line.told()
        #expect(drawn == 2)
        guard #available(iOS 18, *) else { return }
        line.keepUp(true)
        for _ in 0..<5 { line.told() }
        #expect(drawn == 2)
        line.layoutIfNeeded()
        #expect(drawn == 3)
        line.told()
        line.keepUp(false) // it lifted: the whole stroke is drawn by itself
        line.layoutIfNeeded()
        #expect(drawn == 3)
    }

    /// A pencil that stops and tells no more takes the line back to where it is.
    @Test func whatWasDrawnAheadGoesWhenThePencilStands() async throws {
        guard #available(iOS 18, *) else { return }
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene), line = PressureLine(), canvas = PKCanvasView()
        window.addSubview(line)
        window.isHidden = false
        var ahead: [Bool] = []
        line.redraw = { ahead.append($0) }
        line.keepUp(true)
        let steps = (0..<3).map { HeldFigure.Step(place: CGPoint(x: 10 * $0, y: 0), time: Double($0) / 100, force: 1, azimuth: 0, altitude: 1) }
        line.go(Array(steps.prefix(2)), ahead: [steps[2]], with: Nib(PKInkingTool(.pen, color: .black, width: 3)), smoothing: .off, on: canvas)
        for _ in 0..<100 where ahead.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        line.keepUp(false)
        #expect(ahead == [false])
        withExtendedLifetime(window) {}
    }

    // MARK: Which pen writes

    /// The three pens of a build on trial, one after the other on the same page.
    @Test func eachPenIsTheOneThatWasChosen() throws {
        let ending = Ending.all.first { $0.name == "speeds off" && $0.rate == 240 }!
        defaults.set(PenChoice.before.rawValue, forKey: PenChoice.key)
        #expect(write(ending).added > 5) // as it was: on to where the pencil was lost
        defaults.set(PenChoice.now.rawValue, forKey: PenChoice.key)
        #expect(write(ending, at: CGPoint(x: 260, y: 200)).added < 0.05)
        #expect(view.paper.drawing.strokes.count == 2 && view.ownPen != nil)
        defaults.set(PenChoice.system.rawValue, forKey: PenChoice.key)
        NotebookCanvasView.whoWritesChanged()
        #expect(view.ownPen == nil && view.paper.drawingGestureRecognizer.isEnabled)
        write(ending, at: CGPoint(x: 320, y: 200))
        #expect(hand.isPencilKits && view.paper.drawing.strokes.count == 2)
        // A build that everyone has does not ask, whatever was chosen before.
        #expect(PenChoice.chosen(in: defaults, isAsked: false) == .now)
    }

    // MARK: To look at

    /// The ends of letters as the page draws them, large, in the log: `base64 -d` makes the picture. Red is
    /// where the letter itself ended; the last row is PencilKit's own pen on the same places, as far as it is known.
    @Test func theEndsAsTheyAreDrawn() throws {
        let endings = Ending.all.filter { $0.rate == 240 }, every: CGFloat = 26
        for (i, ending) in endings.enumerated() { write(ending, at: CGPoint(x: 60 + CGFloat(i) * every, y: 60)) }
        for (i, mark) in Mark.allCases.enumerated() {
            let (all, end) = mark.samples
            write(all, firm: all.count, end: end, rate: 240, at: CGPoint(x: 60 + CGFloat(i) * every, y: 105))
        }
        let ours = view.paper.drawing.strokes
        // PencilKit's pen as measured: from a force of 0.5 to one of 2 it grows by a little over a half.
        func theirs(_ samples: [Ending.Sample], at: CGPoint) -> PKStroke {
            let own = PenPressure.middle(pen), points = samples.map { sample in
                let size = PenPressure.size(ofWidth: own * (1 + 0.31 * (sample.force - 1.1)))
                return PKStrokePoint(location: CGPoint(x: at.x + sample.place.x / zoom, y: at.y + sample.place.y / zoom), timeOffset: sample.time,
                                     size: CGSize(width: size, height: size), opacity: 1, force: sample.force, azimuth: 0, altitude: 1)
            }
            return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date()))
        }
        let model = endings.enumerated().map { theirs($1.samples.all, at: CGPoint(x: 60 + CGFloat($0) * every, y: 145)) }
        let part = CGRect(x: 45, y: 52, width: every * 8 + 10, height: 140)
        let picture = PKDrawing(strokes: ours + model).image(from: part, scale: 7)
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (7, true)
        let image = UIGraphicsImageRenderer(size: part.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: part.size))
            picture.draw(in: CGRect(origin: .zero, size: part.size))
            UIColor.red.setFill()
            for (i, ending) in endings.enumerated() {
                let (all, firm, _) = ending.samples
                for y in [60, 145] as [CGFloat] {
                    context.fill(CGRect(x: CGFloat(i) * every + 60 - part.minX - 6, y: y - part.minY + all[firm - 1].place.y / zoom - 0.1, width: 4, height: 0.2))
                }
            }
        }
        print("PICTURE ends \(image.pngData()!.base64EncodedString())")
        #expect(ours.count == endings.count + Mark.allCases.count)
    }
}
#endif
