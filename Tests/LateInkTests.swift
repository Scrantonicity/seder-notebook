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
        let set = hand.timesSet
        try await Task.sleep(for: .milliseconds(2500))
        store.movePages([other], in: notebook, toLiveIndex: 0)
        view.reload()
        try await Task.sleep(for: .milliseconds(300))
        if !drops || hand.timesSet == set { hand.land(late) }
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
        hand.land(first)
        hand.land(second)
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
        hand.land(late)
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
        let late = tap(at: dot, finger: finger), set = hand.timesSet
        try await Task.sleep(for: .milliseconds(2500))
        let there = Writer(half.paper)
        there.write(at: 500, finger: true)
        there.land()
        half.leave()
        try await until { view.paper.drawing.strokes.contains { $0.path.count > 1 } } // the line of the other half
        if !drops || hand.timesSet == set { hand.land(late) }
        view.leave()
        #expect(kept(page).count == 2)
        half.close()
        try await settle(.leaves)
        #expect(kept(page).count == 2)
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
        hand.land()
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
        hand.land()
        try await settle(out)
        #expect(kept(page).count == 1 && kept(other).isEmpty)
    }

    /// A dot is ink too.
    @Test(arguments: Out.allCases) func whoLeavesBeforeADotLandsFindsIt(_ out: Out) async throws {
        let late = tap(at: dot, finger: take(.highlighter))
        leave(out)
        #expect(kept(page).count == 1)
        hand.land(late)
        try await settle(out)
        #expect(kept(page).count == 1)
    }

    /// The notebook is opened again before the stroke lands: it is there to see, and stays one.
    @Test func whoComesBackBeforeItLandsFindsItOnce() async throws {
        hand.write(at: 300, finger: take(.highlighter))
        view.close()
        let again = Self.open(store, notebook, defaults, tools)
        #expect(again.paper.drawing.strokes.count == 1)
        hand.land()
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
        hand.land()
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
        hand.land()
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
        hand.land()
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

    /// The canvas goes from the screen under the hand, and the notebook closes only after that.
    @Test func aStrokeStaysWhenItsCanvasGoesFromTheScreen() throws {
        let window = UIWindow(frame: view.frame)
        window.addSubview(view)
        window.isHidden = false
        defer { window.isHidden = true }
        hand.write(at: 300, finger: take(.highlighter)) { _ in }
        view.removeFromSuperview()
        hand.cancel()
        view.close()
        #expect(kept(page).count == 1)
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

    /// A finger whose touch the system took for itself, once the app is back: PencilKit gave it up.
    @Test func aTouchTheSystemTookLeavesNothing() async throws {
        hand.write(at: 300, finger: take(.ballPen)) { _ in }
        view.leave()
        hand.cancel()
        try await settle(.leaves)
        #expect(kept(page).isEmpty)
    }

    /// Nobody was leaving when the touch was taken away, as by a palm: also who leaves after that finds nothing. Nor
    /// does a stroke come back that was taken away as the app lost the screen, once the app had it again without it.
    @Test(arguments: [false, true]) func aStrokeTheHandLostStaysAway(leaving: Bool) async throws {
        hand.write(at: 300, finger: take(.highlighter)) { _ in }
        if leaving { view.leave() }
        hand.cancel()
        view.leave()
        #expect(kept(page).isEmpty)
        view.left()
        try await settle(.hasLeft)
        #expect(view.paper.drawing.strokes.isEmpty && kept(page).isEmpty)
    }
}
#endif
