#if canImport(UIKit)
import PencilKit
import SwiftUI
import Testing
import UIKit
@testable import SederNotebook

/// The trash asked for inside an open notebook: what was just written goes with it and comes back
/// with it, and a recording that is under way in it is kept.
@MainActor
struct TrashFromInsideTests {
    let dir = tempDirectory()
    let store: NotebookStore
    let ear = FakeMicrophone()
    let desk: SoundDesk
    let notebook: UUID, page: UUID

    init() throws {
        store = NotebookStore(directory: dir)
        let made = store.create(title: "סטטיסטיקה א")
        (notebook, page) = (made.id, try #require(made.pages.first?.id))
        desk = SoundDesk(store: store, microphone: ear.microphone, speaker: FakeSpeaker().speaker, settings: UserDefaults(suiteName: "trash-\(UUID().uuidString)")!)
    }

    private func canvas(_ id: UUID? = nil) -> (view: NotebookCanvasView, handle: CanvasHandle) {
        _ = macTestHostHasBundleID
        let view = NotebookCanvasView(store: store, notebookID: id ?? notebook), handle = CanvasHandle()
        view.frame = CGRect(x: 0, y: 0, width: 590, height: 750)
        view.layoutIfNeeded()
        handle.view = view
        return (view, handle)
    }

    /// A stroke that ended a moment ago: on the canvas, and not on disk yet.
    private func write(on view: NotebookCanvasView, at y: CGFloat) {
        var drawing = view.paper.drawing
        drawing.append(testInk(at: CGPoint(x: 100, y: y)))
        view.paper.drawing = drawing
        view.canvasViewDrawingDidChange(view.paper)
    }

    /// As the next run of the app reads it.
    private func strokesOnDisk() -> Int { NotebookStore(directory: dir).drawing(notebook: notebook, page: page).strokes.count }

    @Test func theLastStrokeIsOnDiskInTheTrashAndAfterTheWayBack() {
        let (view, handle) = canvas()
        write(on: view, at: 100)
        #expect(strokesOnDisk() == 0)
        NotebookView.trash(notebook, canvas: handle, sound: desk, in: store)
        #expect(store.liveNotebooks.isEmpty)
        #expect(strokesOnDisk() == 1)
        #expect(store.lastTrashed == .notebook(notebook)) // the line that offers it back

        view.leave() // the canvas goes after the notebook did
        store.undoTrash()
        #expect(store.liveNotebooks.map(\.id) == [notebook])
        #expect(strokesOnDisk() == 1)
        #expect(store.lastError == nil)
    }

    /// The same notebook in both halves, with a stroke in each that is not on disk yet.
    @Test func whatWasWrittenInTheOtherHalfGoesWithItToo() {
        let (first, handle) = canvas(), (second, _) = canvas()
        write(on: first, at: 100)
        write(on: second, at: 300)
        #expect(strokesOnDisk() == 0)
        NotebookView.trash(notebook, canvas: handle, sound: nil, in: store)
        #expect(strokesOnDisk() == 2) // by the trash itself: going away writes too
        first.leave()
        second.leave()
        store.undoTrash()
        #expect(strokesOnDisk() == 2)
    }

    @Test func aRecordingInItEndsAndIsKept() async throws {
        await desk.recorder.start(in: notebook)
        ear.hear(seconds: 2)
        NotebookView.trash(notebook, canvas: canvas().handle, sound: desk, in: store)
        #expect(!desk.recorder.isOn)
        store.undoTrash()
        let again = RecordingShelf(store: NotebookStore(directory: dir))
        again.open(notebook)
        let recording = try #require(again.book(notebook).live.first)
        #expect(recording.running == nil)
        #expect(abs(recording.seconds - 2) < 0.05)
    }

    /// The lecture is recorded in one half, and the other half's notebook goes.
    @Test func aRecordingInTheOtherNotebookGoesOn() async {
        let other = store.create(title: "מבוא לכלכלה").id
        await desk.recorder.start(in: other)
        NotebookView.trash(notebook, canvas: canvas().handle, sound: desk, in: store)
        #expect(desk.recorder.isOn)
        #expect(desk.recorder.notebook == other)
        desk.recorder.stop()
    }

    @Test func whatIsHeardFromItFallsSilent() async throws {
        await desk.recorder.start(in: notebook)
        ear.hear(seconds: 2)
        desk.recorder.stop()
        await desk.player.open(try #require(desk.shelf.book(notebook).live.first?.id), in: notebook)
        #expect(desk.player.notebook == notebook)
        NotebookView.trash(notebook, canvas: canvas().handle, sound: desk, in: store)
        #expect(desk.player.recording == nil)
    }

    /// The last notebook goes, and its pages are on the screen until the library has come over them.
    @Test func thePagesAreSeenUntilTheLibraryComes() async throws {
        _ = macTestHostHasBundleID
        let desk = Opened({ var open = OpenNotebooks(); open.open(notebook); return open }())
        let screen = window(of: desk)
        defer { screen.isHidden = true }
        try await until { canvases(in: screen).count == 1 }
        // In both halves: what the window has open does reach the screen.
        desk.open.open(notebook, on: .left)
        try await until { canvases(in: screen).count == 2 }

        store.trashNotebook(notebook)
        desk.open.keep(only: [])
        try await until { desk.drawn == 0 }
        screen.rootViewController?.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        #expect(desk.open.shown.isEmpty)
        #expect(canvases(in: screen).count == 2)
    }

    private func window(of desk: Opened) -> UIWindow {
        let screen = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first.map(UIWindow.init(windowScene:)) ?? UIWindow()
        screen.frame = CGRect(x: 0, y: 0, width: 1180, height: 820)
        screen.rootViewController = UIHostingController(rootView: Shown(desk: desk).presented(with: store, Thumbnails(store: store)))
        screen.isHidden = false
        return screen
    }

    @MainActor @Observable final class Opened {
        var open: OpenNotebooks
        /// The library has not come over the notebooks yet.
        var stands = true
        /// How many notebooks were open when the screen was drawn last.
        @ObservationIgnored var drawn = 0
        init(_ open: OpenNotebooks) { self.open = open }
    }

    private struct Shown: View {
        @Bindable var desk: Opened
        var body: some View {
            desk.drawn = desk.open.sides.count
            return Group { if desk.stands { SplitNotebooks(open: $desk.open, finding: "", newNotebook: {}) } }
        }
    }

    private func canvases(in view: UIView) -> [NotebookCanvasView] {
        view.subviews.flatMap { ($0 as? NotebookCanvasView).map { [$0] } ?? canvases(in: $0) }
    }

    /// A board that nothing is on goes for good as it is left; one in the trash is offered back.
    @Test func anEmptyBoardInTheTrashComesBack() {
        let board = store.createBoard(title: "לוח").id
        NotebookView.trash(board, canvas: canvas(board).handle, sound: nil, in: store)
        store.dropEmptyBoard(board)
        store.undoTrash()
        #expect(store.liveNotebooks.contains { $0.id == board })
    }

    /// The line in the library is tapped while the board's screen is still on its way out.
    @Test func anEmptyBoardThatWasTakenBackOutlivesItsScreen() async throws {
        _ = macTestHostHasBundleID
        let board = store.createBoard(title: "לוח").id
        let desk = Opened({ var open = OpenNotebooks(); open.open(board); return open }())
        let screen = window(of: desk)
        defer { screen.isHidden = true }
        try await until { canvases(in: screen).count == 1 }

        store.trashNotebook(board)
        desk.open.keep(only: [])
        try await until { desk.drawn == 0 }
        screen.rootViewController?.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        #expect(canvases(in: screen).count == 1)
        store.undoTrash()
        desk.stands = false
        try await until { canvases(in: screen).isEmpty }
        try await Task.sleep(for: .milliseconds(200))
        #expect(store.liveNotebooks.contains { $0.id == board })
    }

    /// An empty board in both halves: closing one does not take it from under the other.
    @Test func anEmptyBoardStaysWhileTheOtherHalfShowsIt() async throws {
        _ = macTestHostHasBundleID
        let board = store.createBoard(title: "לוח").id
        let desk = Opened({ var open = OpenNotebooks(); open.open(board); open.open(board, on: .left); return open }())
        let screen = window(of: desk)
        defer { screen.isHidden = true }
        try await until { canvases(in: screen).count == 2 }

        desk.open.close(try #require(desk.open.here).id)
        try await until { canvases(in: screen).count == 1 }
        try await Task.sleep(for: .milliseconds(200))
        #expect(store.notebook(board) != nil)
        // Left there too, with nothing on it, it goes as before.
        desk.open.open(notebook)
        try await until { store.notebook(board) == nil }
    }
}
#endif
