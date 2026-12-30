#if canImport(UIKit)
import PencilKit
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
        NotebookView.trash(notebook, canvas: handle, sound: nil, in: store)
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

    /// A board that nothing is on goes for good as it is left; one in the trash is offered back.
    @Test func anEmptyBoardInTheTrashComesBack() {
        let board = store.createBoard(title: "לוח").id
        NotebookView.trash(board, canvas: canvas(board).handle, sound: nil, in: store)
        store.dropEmptyBoard(board)
        store.undoTrash()
        #expect(store.liveNotebooks.contains { $0.id == board })
    }
}
#endif
