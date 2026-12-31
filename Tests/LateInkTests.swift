#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// Ink that PencilKit has not put in the drawing yet when the app cannot wait for it any longer: the
/// pages move, or the student leaves the notebook. It is in the notebook, on its own page, once.
/// PencilKit's part is played by `Writer`.
@MainActor
struct LateInkTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: UUID
    let page: UUID, other: UUID
    let tools: ToolState
    let defaults: UserDefaults
    let view: NotebookCanvasView
    private let hand: Writer

    /// The tools whose strokes are PencilKit's to write. The ballpoint is, too, under a finger.
    nonisolated static let kinds: [ToolKind] = [.highlighter, .fountainPen, .calligraphy, .pencil, .ballPen]

    /// The ways out of a notebook: it closes, as for the library or another tab; the app is about to
    /// lose the screen; the app has lost it, and may be ended without another word.
    nonisolated enum Out: CaseIterable {
        case closes, leaves, hasLeft
    }

    init() throws {
        let made = store.create(title: "סטטיסטיקה א")
        (notebook, page) = (made.id, made.pages[0].id)
        other = try #require(store.addPage(to: made.id))
        let name = "late-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defaults.set(false, forKey: InputSettings.fingerDraws)
        tools = ToolState(defaults: defaults, notebook: made.id)
        view = Self.open(store, made.id, defaults, tools)
        hand = Writer(view.paper)
    }

    private static func open(_ store: NotebookStore, _ notebook: UUID, _ defaults: UserDefaults, _ tools: ToolState) -> NotebookCanvasView {
        let view = NotebookCanvasView(store: store, notebookID: notebook, settings: defaults)
        view.tools = tools
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        view.restedAtLift = { 0 }
        return view
    }

    private let dot = CGPoint(x: 300, y: 200)

    /// The tool is in the hand. The ballpoint is a finger's: true for that.
    private func take(_ kind: ToolKind) -> Bool {
        if kind == .ballPen {
            defaults.set(true, forKey: InputSettings.fingerDraws)
            view.showTools()
            return true
        }
        tools.tap(kind)
        (view.tools, view.tools) = (nil, tools)
        return false
    }

    /// The hand touches the page and lifts, and PencilKit still has the dot.
    private func tap(at place: CGPoint, finger: Bool) -> PKStroke {
        hand.down(place, force: 1, finger: finger)
        hand.up()
        #expect(hand.isPencilKits)
        return hand.stroke
    }

    /// What is in the files, as the next launch reads them.
    private func kept(_ page: UUID) -> [PKStroke] {
        NotebookStore(directory: store.directory).drawing(notebook: notebook, page: page).strokes
    }

    private func start(_ stroke: PKStroke) -> CGPoint { stroke.path[0].location.applying(stroke.transform) }

    private func leave(_ out: Out) {
        switch out {
        case .closes: view.close()
        case .leaves: view.leave()
        case .hasLeft: view.left()
        }
    }

    /// Whatever the canvas still had to save after a while is saved.
    private func settle(_ out: Out) async throws {
        try await Task.sleep(for: .seconds(1))
        if out != .closes { view.leave() }
    }

    // MARK: A dot that lands late

    /// The graphics stood still for longer than a tap is waited for, and the pages moved meanwhile.
    /// `drops`: PencilKit no longer adds the stroke once the drawing was set, rather than adding it where it was written.
    @Test(arguments: LateInkTests.kinds, [false, true]) func aDotThatLandsLateIsOnItsPage(_ kind: ToolKind, drops: Bool) async throws {
        let finger = take(kind), at = view.layout.slots[0].origin
        let late = tap(at: dot, finger: finger)
        try await Task.sleep(for: .milliseconds(2500))
        store.movePages([other], in: notebook, toLiveIndex: 0)
        view.reload()
        try await Task.sleep(for: .milliseconds(300))
        hand.land(late, anyway: !drops)
        try await until { view.layout.ids.first == other }
        view.leave()
        let ink = kept(page)
        #expect(ink.count == 1 && kept(other).isEmpty)
        let place = try #require(ink.first.map(start))
        #expect(abs(place.x - (dot.x - at.x)) < 1 && abs(place.y - (dot.y - at.y)) < 1)
    }

    /// Each of two dots, and a dot and the line after it.
    @Test(arguments: [false, true]) func bothOfTwoThatLandLateAreOnTheirPage(line: Bool) async throws {
        let finger = take(.ballPen), first = tap(at: dot, finger: finger)
        if line { hand.write(at: 400, finger: finger) } else { _ = tap(at: CGPoint(x: 400, y: 200), finger: finger) }
        let second = hand.stroke
        try await Task.sleep(for: .milliseconds(2500))
        store.movePages([other], in: notebook, toLiveIndex: 0)
        view.reload()
        try await Task.sleep(for: .milliseconds(300))
        hand.land(first, anyway: true)
        hand.land(second, anyway: true)
        try await until { view.layout.ids.first == other }
        view.leave()
        #expect(kept(page).count == 2 && kept(other).isEmpty)
    }

    /// The step back after it takes that dot, and leaves the line that was there before.
    @Test func aStepBackTakesTheDotThatLandedLate() async throws {
        let finger = take(.ballPen)
        hand.write(at: 500, finger: finger)
        hand.land()
        let late = tap(at: dot, finger: finger)
        try await Task.sleep(for: .milliseconds(2500))
        store.movePages([other], in: notebook, toLiveIndex: 0)
        view.reload()
        try await Task.sleep(for: .milliseconds(300))
        hand.land(late, anyway: true)
        try await until { view.layout.ids.first == other }
        view.leave()
        #expect(kept(page).count == 2)
        view.undo()
        try await until { view.paper.drawing.strokes.count == 1 }
        view.leave()
        #expect(kept(page).count == 1 && kept(page).allSatisfy { $0.path.count > 1 } && kept(other).isEmpty)
    }

    /// Ink comes from the same notebook in the other half of the screen, after the time a tap is waited for.
    @Test(arguments: [false, true]) func aDotStaysWhenInkComesFromTheOtherHalf(drops: Bool) async throws {
        let finger = take(.ballPen), half = Self.open(store, notebook, defaults, tools)
        let late = tap(at: dot, finger: finger)
        try await Task.sleep(for: .milliseconds(2500))
        let there = Writer(half.paper)
        there.write(at: 500, finger: true)
        there.land()
        half.leave()
        try await until { view.paper.drawing.strokes.contains { $0.path.count > 1 } } // the line of the other half
        hand.land(late, anyway: !drops)
        view.leave()
        #expect(kept(page).count == 2)
        half.close()
        try await settle(.leaves)
        #expect(kept(page).count == 2)
    }

    /// Were PencilKit to put a stroke in the drawing before it tells that the hand lifted, it is there once, and what
    /// comes from the other half does not wait for it.
    @Test func aStrokeThatLandsBeforeItsLiftIsThereOnceAndHoldsNothingUp() throws {
        let finger = take(.highlighter), half = Self.open(store, notebook, defaults, tools), there = Writer(half.paper)
        defer { half.close() }
        hand.write(at: 300, finger: finger) { hand in
            hand.land()
            hand.up()
        }
        there.write(at: 500, finger: finger)
        there.land()
        half.leave()
        #expect(view.paper.drawing.strokes.count == 2)
        view.leave()
        #expect(kept(page).count == 2)
    }

    // MARK: A stroke that comes when its copy is there

    private var strokes: [PKStroke] { view.paper.drawing.strokes }

    /// A tap or a line that nobody waits for any longer has its copy on the page. PencilKit brings it all the same, and may
    /// put it under that copy. It is there once, on the page and in the files.
    @Test(arguments: [false, true], [false, true]) func aStrokeThatComesWhenItsCopyIsThereIsThereOnce(line: Bool, under: Bool) async throws {
        let finger = take(.ballPen)
        hand.write(at: 500, finger: finger)
        hand.land()
        if line { hand.write(at: 300, finger: finger) } else { _ = tap(at: dot, finger: finger) }
        try await until { strokes.count == 2 }
        hand.land(anyway: true, under: under)
        #expect(strokes.count == 2)
        view.leave()
        #expect(kept(page).count == 2)
    }

    /// One step back takes it, whichever of the two stayed, and leaves what was there before; the step again brings it.
    @Test(arguments: LateInkTests.kinds, [false, true]) func aStepBackTakesTheStrokeThatCameToItsCopy(_ kind: ToolKind, under: Bool) async throws {
        let finger = take(kind)
        hand.write(at: 500, finger: finger)
        hand.land()
        hand.write(at: 300, finger: finger)
        view.left() // nobody waits
        #expect(strokes.count == 2)
        hand.land(anyway: true, under: under)
        #expect(strokes.count == 2)
        view.undo()
        try await until { strokes.count == 1 }
        #expect(abs(start(strokes[0]).x - 500) < 5)
        view.redo()
        try await until { strokes.count == 2 }
        view.leave()
        #expect(kept(page).count == 2)
        view.undo()
        try await until { strokes.count == 1 }
        view.leave()
        #expect(kept(page).count == 1)
    }

    /// Each step back takes one stroke, and each step again brings one, also when the copy of the last one had a step of its own.
    @Test(arguments: [false, true]) func theStepsBackAfterALateStrokeTakeOneEach(under: Bool) async throws {
        let finger = take(.highlighter)
        hand.write(at: 500, finger: finger)
        hand.land()
        hand.write(at: 300, finger: finger)
        view.left()
        hand.land(anyway: true, under: under)
        for _ in 1...2 {
            view.undo()
            try await until { strokes.count == 1 }
            #expect(abs(start(strokes[0]).x - 500) < 5)
            view.undo()
            try await until { strokes.isEmpty }
            view.leave()
            #expect(kept(page).isEmpty)
            view.redo()
            try await until { strokes.count == 1 }
            #expect(abs(start(strokes[0]).x - 500) < 5)
            view.redo()
            try await until { strokes.count == 2 }
            view.leave()
            #expect(kept(page).count == 2)
        }
    }

    /// A line whose copy is there, after one that was begun `before` that copy's moment, which is when that one lifted.
    private func lineAndCopy(before: TimeInterval) throws {
        let finger = take(.highlighter), steps = try #require(view.paper.undoManager as? InkSteps)
        hand.write(at: 500, finger: finger)
        let first = hand.stroke
        var moment: Date?
        hand.write(at: 300, finger: finger) { hand in
            moment = steps.coming.under
            hand.up()
        }
        let copied = try #require(moment), late = hand.stroke
        hand.land(PKStroke(ink: first.ink, path: PKStrokePath(controlPoints: first.path.map { $0 }, creationDate: copied.addingTimeInterval(-before))))
        view.left()
        hand.land(late, anyway: true)
        let dates = strokes.map(\.path.creationDate)
        try #require(dates.count == 2 && dates[1] == copied && abs(copied.timeIntervalSince(dates[0]) - before) < 0.0001)
        #expect(!steps.isBusy)
    }

    /// The step of the copy has nothing left to take, however close to its moment the line before it was begun.
    @Test(arguments: [0.0005, 0.02]) func aLineBegunJustBeforeItsCopyIsNotTakenForTheCopy(before: TimeInterval) async throws {
        try lineAndCopy(before: before)
        view.undo()
        try await until { strokes.count == 1 }
        #expect(abs(start(strokes[0]).x - 500) < 5)
        view.undo()
        try await until { strokes.isEmpty }
    }

    /// The line was erased in the other half of the screen: the step back for it does not take the one before it.
    @Test(arguments: [0.0005, 0.02]) func aStepBackForALineThatIsGoneLeavesTheOneBeforeIt(before: TimeInterval) throws {
        try lineAndCopy(before: before)
        view.paper.drawing = PKDrawing(strokes: [strokes[0]])
        view.undo()
        #expect(strokes.count == 1)
    }

    /// TEMPORARY, a measurement: how long before the copy's moment the first line was begun, and whether the second step back did nothing.
    @Test func measureTheHand() async throws {
        let finger = take(.highlighter), steps = try #require(view.paper.undoManager as? InkSteps)
        var told: [String] = []
        for _ in 1...40 {
            hand.write(at: 500, finger: finger)
            hand.land()
            let first = hand.stroke.path.creationDate
            var moment = Date.distantPast
            hand.write(at: 300, finger: finger) { hand in
                moment = steps.coming.under ?? .distantPast
                hand.up()
            }
            view.left()
            hand.land(anyway: true)
            #expect(strokes.count == 2 && !steps.isBusy)
            view.undo()
            #expect(strokes.count == 1)
            view.undo()
            told.append(String(format: "%.3f ms %@", moment.timeIntervalSince(first) * 1000, strokes.isEmpty ? "taken" : "NOTHING"))
            if !strokes.isEmpty { view.undo() }
            try #require(strokes.isEmpty)
        }
        Issue.record("measured: \(told.joined(separator: ", "))")
    }

    /// The copy of a line in dashes is many strokes. The whole line that comes late is none of them, and one step takes them all.
    @Test(arguments: [(ToolKind.highlighter, 5), (.fountainPen, 4), (.pencil, 4)] as [(kind: ToolKind, width: CGFloat)], [false, true])
    func aDashedLineWhoseCopyIsThereIsThereOnce(_ pen: (kind: ToolKind, width: CGFloat), under: Bool) async throws {
        tools.tap(pen.kind)
        (tools.style.customWidth, tools.style.line) = (pen.width, .dashed)
        (view.tools, view.tools) = (nil, tools)
        hand.write(at: 300)
        try #require(hand.isPencilKits)
        view.left()
        let dashes = strokes.count
        try #require(dashes > 1)
        hand.land(anyway: true, under: under)
        #expect(strokes.count == dashes)
        view.leave()
        #expect(kept(page).count == dashes)
        view.undo()
        try await until { strokes.isEmpty }
        view.redo()
        try await until { strokes.count == dashes }
        view.leave()
        #expect(kept(page).count == dashes)
    }

    /// The copy is put there after PencilKit made its step and before it tells of the ink: that step is the stroke's all the same.
    @Test(arguments: [false, true]) func aStrokeWhoseStepCameBeforeItsCopyIsThereOnce(under: Bool) async throws {
        hand.write(at: 300, finger: take(.highlighter))
        hand.land(anyway: true, under: under) { view.left() }
        #expect(strokes.count == 1)
        view.leave()
        #expect(kept(page).count == 1)
        view.undo()
        try await until { strokes.isEmpty }
    }

    /// Two dots at one place, written fast, are two: PencilKit brings both of them late, or one, or the second while the
    /// first is given up before there is a copy.
    @Test(arguments: ["both", "first", "second", "none", "second before the copies"]) func twoDotsAtOnePlaceAreTwo(_ comes: String) async throws {
        let finger = take(.highlighter), first = tap(at: dot, finger: finger), second = tap(at: dot, finger: finger)
        if comes == "second before the copies" { hand.land(second) }
        view.left()
        #expect(strokes.count == 2)
        if ["both", "first"].contains(comes) { hand.land(first, anyway: true, under: true) }
        if ["both", "second"].contains(comes) { hand.land(second, anyway: true, under: true) }
        #expect(strokes.count == 2)
        view.leave()
        #expect(kept(page).count == 2)
    }

    /// The same line drawn twice, as short as a dash or down the page, is two: PencilKit brings both of them late, or the first
    /// one never and the second one in time.
    @Test(arguments: [8, 120] as [CGFloat], [true, false]) func aLineOverTheSameLineIsTwo(long: CGFloat, late: Bool) async throws {
        let finger = take(.highlighter)
        func draw() -> PKStroke {
            hand.down(dot, force: 1, finger: finger)
            for i in 1...8 { hand.move(to: CGPoint(x: dot.x, y: dot.y + long * CGFloat(i) / 8), force: 1) }
            hand.up()
            return hand.stroke
        }
        let first = draw()
        if !late { view.left() }
        let second = draw()
        if late {
            view.left()
            hand.land(first, anyway: true, under: true)
            hand.land(second, anyway: true, under: true)
        } else {
            hand.land(second)
        }
        #expect(strokes.count == 2)
        view.leave()
        #expect(kept(page).count == 2)
        view.undo()
        try await until { strokes.count == 1 }
    }

    /// The other half of the screen brings a stroke that was written there at the same time, elsewhere or the very same way.
    @Test(arguments: [300, 500] as [CGFloat], [false, true]) func aStrokeOfTheOtherHalfStaysBesideTheCopy(x: CGFloat, under: Bool) async throws {
        let finger = take(.highlighter), half = Self.open(store, notebook, defaults, tools), there = Writer(half.paper)
        defer { half.close() }
        hand.write(at: 300, finger: finger) { hand in
            there.write(at: x, finger: finger)
            there.land()
            hand.up()
        }
        view.left()
        half.leave()
        try await until { strokes.count == 2 }
        hand.land(anyway: true, under: under)
        #expect(strokes.count == 2)
        #expect(strokes.contains { abs(start($0).x - x) < 5 } && strokes.contains { abs(start($0).x - 300) < 5 })
        view.leave()
        #expect(kept(page).count == 2)
    }

    /// The hand wrote on after the copy was made of what there was: all of the line stays.
    @Test func aLineThatWentOnAfterItsCopyIsAllThere() async throws {
        hand.write(at: 300, finger: take(.highlighter)) { hand in
            view.left()
            for i in 1...20 { hand.move(to: CGPoint(x: 300 + CGFloat(i) * 5, y: 320), force: 1) }
            hand.up()
        }
        hand.land(anyway: true)
        #expect(strokes.count == 2) // which of them is the whole line is not for the app to say
        #expect(strokes.contains { $0.path.contains { $0.location.x > 390 } })
    }

    /// Such a line comes while the next one is still on its way: it is not taken for that one, which is there too.
    @Test(arguments: [false, true]) func aLineItsCopyDoesNotKnowLosesNotTheNextOne(under: Bool) async throws {
        let finger = take(.highlighter)
        hand.write(at: 300, finger: finger) { hand in
            view.left()
            for i in 1...20 { hand.move(to: CGPoint(x: 300 + CGFloat(i) * 5, y: 320), force: 1) }
            hand.up()
        }
        let late = hand.stroke
        hand.write(at: 500, finger: finger)
        hand.land(late, anyway: true, under: under)
        view.leave()
        let places = kept(page).map { start($0).x + view.layout.slots[0].origin.x }
        #expect(places.filter { abs($0 - 500) < 5 }.count == 1 && places.contains { abs($0 - 300) < 5 })
    }

    /// PencilKit brings the stroke while the next one is under the hand, which it would lose were the drawing set now. So both
    /// stay, and the one under the hand is still known to be on its way: who leaves before it lands finds it.
    @Test(arguments: [false, true]) func aStrokeThatComesUnderTheNextOneHoldsNothingBack(under: Bool) async throws {
        let finger = take(.highlighter)
        hand.write(at: 300, finger: finger)
        view.left()
        let late = hand.stroke
        hand.write(at: 500, finger: finger) { hand in
            hand.land(late, anyway: true, under: under)
            hand.up()
        }
        view.leave()
        let places = kept(page).map { start($0).x + view.layout.slots[0].origin.x }
        #expect(places.contains { abs($0 - 500) < 5 } && places.contains { abs($0 - 300) < 5 })
    }

    // MARK: Leaving

    /// The stroke lifted and is not in the drawing. It is in the files at once, because the app may be
    /// ended now, and it is not there twice when PencilKit comes with it.
    @Test(arguments: LateInkTests.kinds, Out.allCases) func whoLeavesBeforeAStrokeLandsFindsIt(_ kind: ToolKind, _ out: Out) async throws {
        let finger = take(kind)
        hand.write(at: 300, finger: finger)
        #expect(hand.isPencilKits && view.paper.drawing.strokes.isEmpty)
        leave(out)
        #expect(kept(page).count == 1)
        hand.land(anyway: true)
        try await settle(out)
        #expect(kept(page).count == 1 && kept(other).isEmpty)
    }

    @Test(arguments: LateInkTests.kinds, Out.allCases) func whoLeavesWithTheHandStillDownFindsTheStroke(_ kind: ToolKind, _ out: Out) async throws {
        let finger = take(kind)
        hand.write(at: 300, finger: finger) { _ in }
        #expect(hand.isPencilKits && view.paper.drawing.strokes.isEmpty)
        leave(out)
        #expect(kept(page).count == 1)
        hand.up()
        hand.land(anyway: true)
        try await settle(out)
        #expect(kept(page).count == 1 && kept(other).isEmpty)
    }

    /// A dot is ink too.
    @Test(arguments: Out.allCases) func whoLeavesBeforeADotLandsFindsIt(_ out: Out) async throws {
        let late = tap(at: dot, finger: take(.highlighter))
        leave(out)
        #expect(kept(page).count == 1)
        hand.land(late, anyway: true)
        try await settle(out)
        #expect(kept(page).count == 1)
    }

    /// The notebook is opened again before the stroke lands: it is there to see, and stays one.
    @Test func whoComesBackBeforeItLandsFindsItOnce() async throws {
        hand.write(at: 300, finger: take(.highlighter))
        view.close()
        let again = Self.open(store, notebook, defaults, tools)
        #expect(again.paper.drawing.strokes.count == 1)
        hand.land(anyway: true)
        try await settle(.closes)
        #expect(again.paper.drawing.strokes.count == 1)
        again.close()
        #expect(kept(page).count == 1)
    }

    /// One half of the screen closes with a stroke that has not landed: the other half shows it.
    @Test func theOtherHalfHasTheStrokeOfTheOneThatClosed() async throws {
        let finger = take(.highlighter), half = Self.open(store, notebook, defaults, tools)
        hand.write(at: 300, finger: finger)
        view.close()
        try await until { half.paper.drawing.strokes.count == 1 }
        hand.land(anyway: true)
        try await settle(.closes)
        half.close()
        #expect(kept(page).count == 1)
    }

    /// The pages change after the notebook closed and before the stroke lands.
    /// A guard: a canvas that is closed and still alive saves what lands on it by itself, also with nothing done for
    /// late ink. It is for the copy the app keeps instead, which has to go to the page the stroke was written on.
    @Test(arguments: ["added", "moved", "deleted"]) func itStaysOnItsPageWhenThePagesChange(_ how: String) async throws {
        hand.write(at: 300, finger: take(.highlighter))
        view.close()
        switch how {
        case "added": store.addPage(to: notebook, after: page)
        case "moved": store.movePages([other], in: notebook, toLiveIndex: 0)
        default: store.trashPages([page], in: notebook)
        }
        hand.land(anyway: true)
        try await settle(.closes)
        #expect(kept(page).count == 1 && kept(other).isEmpty) // a page in the trash keeps its ink
    }

    /// The app came back, and a step back takes the stroke that landed meanwhile, out of the files too.
    @Test func aStepBackAfterComingBackTakesTheStroke() async throws {
        let finger = take(.highlighter)
        hand.write(at: 500, finger: finger)
        hand.land()
        hand.write(at: 300, finger: finger)
        view.left()
        #expect(kept(page).count == 2)
        hand.land(anyway: true)
        view.undo()
        try await until { view.paper.drawing.strokes.count == 1 }
        view.leave()
        #expect(kept(page).count == 1)
    }

    // MARK: Ink that never lands

    /// The hand is still down when the app, the notebook or the screen goes: the touch is taken away, and PencilKit
    /// never puts the stroke in the drawing. What the app saw of it is all there is.
    @Test(arguments: LateInkTests.kinds, Out.allCases) func aStrokeCutByLeavingStays(_ kind: ToolKind, _ out: Out) async throws {
        let finger = take(kind)
        hand.write(at: 300, finger: finger) { _ in }
        leave(out)
        #expect(kept(page).count == 1)
        hand.cancel() // after the app is told that it leaves, and before it is out of sight
        if out == .leaves { view.left() }
        #expect(kept(page).count == 1)
        try await settle(out)
        #expect(kept(page).count == 1 && kept(other).isEmpty)
    }

    /// It lifted, and the app is out of sight or the notebook closed before it was in the drawing.
    @Test(arguments: Out.allCases) func aStrokeThatLiftedAndNeverLandsStays(_ out: Out) async throws {
        hand.write(at: 300, finger: take(.highlighter))
        leave(out)
        if out == .leaves { view.left() }
        try await settle(out)
        #expect(kept(page).count == 1 && kept(other).isEmpty)
    }

    /// The app comes back to the same canvas: the stroke is there to see, the next word does not write the page
    /// without it, and the steps back take the one that was written last first.
    @Test(arguments: [false, true]) func whoComesBackFindsItAndWritesOn(lifted: Bool) async throws {
        let finger = take(.highlighter)
        hand.write(at: 300, finger: finger) { if lifted { $0.up() } }
        view.leave()
        if !lifted { hand.cancel() }
        view.left()
        #expect(view.paper.drawing.strokes.count == 1 && kept(page).count == 1)
        hand.write(at: 500, finger: finger)
        hand.land()
        view.leave()
        #expect(kept(page).count == 2)
        view.undo()
        try await until { view.paper.drawing.strokes.count == 1 }
        let there = try #require(view.paper.drawing.strokes.first.map(start))
        #expect(abs(there.x - 300) < 5)
        view.undo()
        try await until { view.paper.drawing.strokes.isEmpty }
        view.leave()
        #expect(kept(page).isEmpty)
    }

    /// The view is in a window, and `goes` as it is taken out of it.
    private func takeAway(from window: UIWindow, as goes: @escaping () -> Void = {}) {
        let going = Going()
        view.addSubview(going)
        window.addSubview(view)
        window.isHidden = false
        going.onGo = goes
        view.removeFromSuperview()
    }

    /// The canvas goes from the screen under the hand, and the notebook closes only after that. The system takes the
    /// touch away while the view goes, or, for all that is known, a moment after.
    @Test(arguments: [true, false]) func aStrokeStaysWhenItsCanvasGoesFromTheScreen(first: Bool) throws {
        let window = UIWindow(frame: view.frame)
        defer { window.isHidden = true }
        hand.write(at: 300, finger: take(.highlighter)) { _ in }
        takeAway(from: window) { if first { hand.cancel() } }
        if !first { hand.cancel() }
        view.close()
        #expect(kept(page).count == 1)
    }

    /// A palm took the touch away while nobody was leaving, and the canvas goes from the screen later.
    @Test func aStrokeThePalmTookStaysAwayWhenTheCanvasGoes() async throws {
        let window = UIWindow(frame: view.frame)
        defer { window.isHidden = true }
        hand.write(at: 300, finger: take(.highlighter)) { $0.cancel() }
        try await Task.sleep(for: .milliseconds(500))
        takeAway(from: window)
        view.close()
        #expect(kept(page).isEmpty)
    }

    /// Two lines lifted as the student left. The first lands and is saved: the second stays in the files meanwhile.
    @Test func aSaveLeavesWhatHasNotLandedInTheFiles() async throws {
        let finger = take(.highlighter)
        hand.write(at: 300, finger: finger)
        let first = hand.stroke
        hand.write(at: 500, finger: finger)
        view.leave()
        #expect(kept(page).count == 2)
        hand.land(first)
        view.flush(later: true)
        try await Task.sleep(for: .seconds(1))
        #expect(kept(page).count == 2)
    }

    /// What comes in the drawing after a dot that is still to land, and is no stroke of PencilKit's.
    nonisolated enum Between: CaseIterable {
        case rulersLine, eraser, inkOfAnotherTime
    }

    /// Something newer is in the drawing, or another tool passed over the page. The dot is not there for all that.
    @Test(arguments: Between.allCases) func aDotThatHasNotLandedStaysWhateverComesNext(_ next: Between) async throws {
        _ = tap(at: dot, finger: take(.highlighter))
        var count = 2
        switch next {
        case .rulersLine:
            view.ruler.onStamp(testInk(at: CGPoint(x: 500, y: 300)).strokes[0])
        case .eraser:
            count = 1
            tools.tap(.eraser)
            tools.style.eraser = .whole
            (view.tools, view.tools) = (nil, tools)
            hand.write(at: 600)
            try #require(hand.isPencilKits)
            view.leave()
        case .inkOfAnotherTime:
            count = 3
            let drawn = testInk(at: CGPoint(x: 500, y: 300)).strokes[0]
            let old = PKStroke(ink: drawn.ink, path: PKStrokePath(controlPoints: drawn.path.map { $0 }, creationDate: Date(timeIntervalSinceNow: -3600)))
            view.paper.change(InkChange(put: [(0, old)]), undoManager: view.paper.undoManager)
            hand.write(at: 600)
            hand.land()
        }
        if next == .eraser { #expect(kept(page).count == 1) }
        try await until { view.paper.drawing.strokes.count == count }
        view.leave()
        let ink = kept(page)
        #expect(ink.count == count && ink.contains { abs(start($0).x - dot.x) < 1 && abs(start($0).y - dot.y) < 1 })
    }

    /// PencilKit never brings a line that lifted. The pages wait for it a few seconds, and it is on its own.
    @Test func aLineThatNeverLandsIsNotWaitedForForEver() async throws {
        hand.write(at: 300, finger: take(.highlighter))
        store.movePages([other], in: notebook, toLiveIndex: 0)
        view.reload()
        try await until { view.layout.ids.first == other }
        view.leave()
        #expect(kept(page).count == 1 && kept(other).isEmpty)
    }

    /// The app's own pen puts its line in the drawing while a dot of another pen is still to land there.
    @Test func aDotStaysWhenTheNextPenWritesAtOnce() async throws {
        _ = tap(at: dot, finger: take(.highlighter))
        tools.tap(.ballPen)
        (view.tools, view.tools) = (nil, tools)
        hand.write(at: 500)
        #expect(!hand.isPencilKits)
        view.leave()
        #expect(kept(page).count == 2)
        view.undo()
        try await until { view.paper.drawing.strokes.count == 1 }
        let there = try #require(view.paper.drawing.strokes.first.map(start))
        #expect(abs(there.x - dot.x) < 1)
    }

    // MARK: What was no ink

    /// The first of two fingers that tap wrote nothing, and leaves nothing.
    @Test(arguments: Out.allCases) func twoFingersThatTapLeaveNoDot(_ out: Out) async throws {
        hand.down(dot, force: 1, finger: take(.ballPen))
        hand.join()
        hand.up()
        leave(out)
        try await settle(out)
        #expect(kept(page).isEmpty)
    }

    /// The app was told that it leaves, the touch was taken away, and the app came back without having been out of sight, as
    /// from a call: the stroke is there. It can be taken back; one that is gone cannot.
    @Test(arguments: [ToolKind.highlighter, .ballPen]) func aStrokeCutAsTheAppWasLeavingStaysWhenItComesBack(_ kind: ToolKind) async throws {
        hand.write(at: 300, finger: take(kind)) { _ in }
        view.leave()
        hand.cancel()
        view.leave()
        #expect(kept(page).count == 1)
        try await until { view.paper.drawing.strokes.count == 1 }
        view.leave()
        #expect(kept(page).count == 1)
    }

    /// The system's own swipes begin at the edge of the screen: such a touch wrote nothing.
    @Test(arguments: [true, false]) func aSwipeFromTheEdgeOfTheScreenLeavesNothing(edge: Bool) async throws {
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.addSubview(view)
        window.isHidden = false
        defer { window.isHidden = true }
        let x = window.convert(CGPoint(x: edge ? 3 : 300, y: 0), from: window.screen.coordinateSpace).x
        hand.write(at: x, finger: take(.ballPen)) { _ in }
        view.leave()
        hand.cancel()
        try await settle(.leaves)
        #expect(kept(page).count == (edge ? 0 : 1))
    }

    /// Nobody was leaving when the touch was taken away, as by a palm: also who leaves after that finds nothing.
    @Test func aStrokeTheHandLostStaysAway() async throws {
        hand.write(at: 300, finger: take(.highlighter)) { _ in }
        hand.cancel()
        view.leave()
        #expect(kept(page).isEmpty)
        view.left()
        try await settle(.hasLeft)
        #expect(view.paper.drawing.strokes.isEmpty && kept(page).isEmpty)
    }

    // MARK: What PencilKit's gesture tells

    /// PencilKit's gesture, as far as it can be told here how it ended.
    private final class Gesture: UIGestureRecognizer {
        var stage = UIGestureRecognizer.State.possible
        private var target: NSObject?, action: Selector?
        override var state: UIGestureRecognizer.State { get { stage } set { stage = newValue } }
        override func addTarget(_ target: Any, action: Selector) { (self.target, self.action) = (target as? NSObject, action) }
        func ends(_ stage: UIGestureRecognizer.State) {
            self.stage = stage
            if let action { _ = target?.perform(action, with: self) }
        }
    }

    private final class Canvas: PKCanvasView {
        var gesture: Gesture?
        override var drawingGestureRecognizer: UIGestureRecognizer { gesture ?? super.drawingGestureRecognizer }
    }

    /// `Writer` tells by itself that a stroke was drawn. Here it is the gesture the watcher follows that does.
    @Test func onlyAGestureThatEndedHasDrawn() {
        let canvas = Canvas(), gesture = Gesture(), watcher = RestWatcher(target: nil, action: nil)
        canvas.gesture = gesture
        watcher.follow(canvas)
        canvas.gesture = nil // the canvas' own work has its own
        gesture.ends(.failed)
        #expect(!watcher.isDrawn)
        gesture.ends(.ended)
        #expect(watcher.isDrawn)
    }
}
#endif
