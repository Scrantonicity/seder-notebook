#if canImport(UIKit)
import AVFoundation
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// Ink and the recording it was written in.
@MainActor
struct InkMomentsTests {
    let dir = tempDirectory()
    let store: NotebookStore
    let desk: SoundDesk
    let notebook: UUID
    /// Two A4 pages; the second starts at 1110.
    let pages: [UUID]
    let began = Date.now.addingTimeInterval(-3600)
    let sound = UUID(), recording = UUID()
    let ear = FakeMicrophone()

    init() {
        store = NotebookStore(directory: dir)
        let created = store.create(title: "מחברת")
        notebook = created.id
        pages = [created.pages[0].id, store.addPage(to: created.id)].compactMap { $0 }
        desk = SoundDesk(store: store, microphone: ear.microphone, speaker: .silent(), settings: UserDefaults(suiteName: "ink-\(UUID().uuidString)")!)
        let (sound, recording, began) = (sound, recording, began)
        desk.shelf.change(notebook) { book in
            book.sounds = [.init(id: sound, file: "a.aac", seconds: 100)]
            book.spans = [.init(sound: sound, at: began, seconds: 100)]
            book.recordings = [.init(id: recording, title: "הרצאה", made: began, clips: [.init(sound: sound, from: 0, to: 100)])]
        }
    }

    /// A line written at second `second` of the recording, for two seconds.
    private func ink(at origin: CGPoint, second: Double) -> PKStroke {
        let points = (0...4).map { i in
            PKStrokePoint(location: CGPoint(x: origin.x + Double(i) * 50, y: origin.y), timeOffset: Double(i) / 2, size: CGSize(width: 3, height: 3),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: began.addingTimeInterval(second)))
    }

    private func open() throws -> (view: NotebookCanvasView, canvas: PKCanvasView) {
        _ = macTestHostHasBundleID
        store.save(PKDrawing(strokes: [ink(at: CGPoint(x: 100, y: 100), second: 10), ink(at: CGPoint(x: 100, y: 300), second: 50),
                                       ink(at: CGPoint(x: 100, y: 500), second: 500)]), notebook: notebook, page: pages[0])
        store.save(PKDrawing(strokes: [ink(at: CGPoint(x: 100, y: 200), second: 30)]), notebook: notebook, page: pages[1])
        let view = NotebookCanvasView(store: store, notebookID: notebook)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        return (view, try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first))
    }

    /// The veil, once it has read the ink.
    private func veil(on view: NotebookCanvasView, marks count: Int) async throws -> InkVeil {
        let veil = view.veil ?? InkVeil(desk: desk, notebook: notebook)
        if view.veil == nil { view.veil = veil }
        for _ in 0..<300 where veil.marks.count != count { try await Task.sleep(for: .milliseconds(10)) }
        #expect(veil.marks.count == count)
        return veil
    }

    @Test func inkOfEveryPageHasItsMomentAndInkFromAnotherHourHasNone() async throws {
        let (view, canvas) = try open()
        await desk.play(recording, in: notebook, at: 20, playing: false)
        let veil = try await veil(on: view, marks: 3)
        #expect(veil.marks.map { $0.second.rounded() } == [10, 30, 50])
        #expect(veil.marks.map(\.page) == [pages[0], pages[1], pages[0]])
        // Only the first page is on screen, with the ink of seconds 10 and 50.
        #expect(veil.waiting == 1)
        await desk.player.seek(to: 60)
        #expect(veil.waiting == 0)
        await desk.player.seek(to: 0)
        #expect(veil.waiting == 2)
        // On the second page is the ink of second 30.
        canvas.contentOffset.y = 1110 * canvas.zoomScale
        view.layoutIfNeeded()
        #expect(veil.waiting == 1)
        await desk.player.seek(to: 33)
        #expect(veil.waiting == 0)
    }

    @Test func aTapOnInkGoesToItsMomentAlsoOnAnotherPage() async throws {
        let (view, _) = try open()
        await desk.play(recording, in: notebook, at: 0, playing: false)
        let veil = try await veil(on: view, marks: 3)
        let second = try #require(veil.mark(at: CGPoint(x: 150, y: 1110 + 205)))
        #expect(second.page == pages[1])
        veil.go(to: second)
        for _ in 0..<100 where desk.player.second < 30 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(abs(desk.player.second - 30) < 1)
        #expect(veil.mark(at: CGPoint(x: 150, y: 500)) == nil, "written when nothing was recorded")
        #expect(veil.mark(at: CGPoint(x: 150, y: 700)) == nil, "no ink")
    }

    /// The moments stay right when the recording is cut in pieces, and what was cut away has none.
    @Test func aTrimAndASplitKeepTheMomentsRight() async throws {
        let (view, _) = try open()
        await desk.play(recording, in: notebook, at: 0, playing: false)
        let veil = try await veil(on: view, marks: 3)
        desk.shelf.arrange(notebook) { $0.trim(recording, from: 20, to: 100) }
        await desk.player.reload()
        veil.refresh(after: .zero)
        _ = try await self.veil(on: view, marks: 2)
        #expect(veil.marks.map { $0.second.rounded() } == [10, 30])

        var other: UUID?
        desk.shelf.arrange(notebook) { other = $0.split(recording, at: 25) }
        await desk.player.reload()
        veil.refresh(after: .zero)
        for _ in 0..<300 where Set(veil.marks.map(\.recording)).count != 2 { try await Task.sleep(for: .milliseconds(10)) }
        let halves = Dictionary(uniqueKeysWithValues: veil.marks.map { ($0.recording, $0.second.rounded()) })
        #expect(halves == [recording: 10, try #require(other): 5])
        // A tap on ink of the other half opens that half.
        veil.go(to: try #require(veil.mark(at: CGPoint(x: 150, y: 300))))
        for _ in 0..<100 where desk.player.recording != other { try await Task.sleep(for: .milliseconds(10)) }
        #expect(desk.player.recording == other)
    }

    /// The tie is the stroke's own time, so a move of its page, a copy of the notebook and a
    /// stroke cut in two all keep it.
    @Test func aMovedPageAndACopiedNotebookKeepTheTie() async throws {
        store.save(PKDrawing(strokes: [ink(at: CGPoint(x: 100, y: 100), second: 10)]), notebook: notebook, page: pages[0])
        try FileManager.default.createDirectory(at: desk.shelf.folder(notebook), withIntermediateDirectories: true)
        try Data([1]).write(to: desk.shelf.folder(notebook).appending(path: "a.aac"))
        store.movePages([pages[0]], in: notebook, toLiveIndex: 2)
        let copy = try #require(store.duplicateNotebook(notebook))
        desk.shelf.open(copy)
        #expect(desk.shelf.book(copy) == desk.shelf.book(notebook))
        #expect(FileManager.default.fileExists(atPath: desk.shelf.folder(copy).appending(path: "a.aac").path(percentEncoded: false)))
        let moved = try #require(store.notebook(copy)?.livePages.last)
        let stroke = try #require(store.drawing(notebook: copy, page: moved.id).strokes.first)
        #expect(desk.shelf.book(copy).map.moment(at: stroke.path.creationDate)?.second.rounded() == 10)
    }

    /// The veil lies over the ink and never in it: what is on disk is the same with it.
    @Test func theVeilChangesNoInk() async throws {
        let (view, canvas) = try open()
        let before = canvas.drawing.dataRepresentation()
        await desk.play(recording, in: notebook, at: 0, playing: false)
        let veil = try await veil(on: view, marks: 3)
        #expect(!veil.isUserInteractionEnabled)
        view.flush()
        #expect(canvas.drawing.dataRepresentation() == before)
        view.veil = nil
        #expect(veil.superview == nil)
        #expect(canvas.gestureRecognizers?.contains { ($0 as? UITapGestureRecognizer)?.delegate === veil } != true)
    }

    /// The pen's speed: what the app does for each stroke, with nothing on, while a recording
    /// runs, and while one plays over the ink. What is added is held to a hundredth of the time
    /// between two pictures on the fastest screen.
    @Test func thePenIsAsFastWhileRecordingAndPlaying() async throws {
        let (view, canvas) = try open()
        let clock = ContinuousClock()
        func each(_ turn: Int, between: () -> Void) -> Double {
            var spent = Duration.zero
            for i in 0..<150 {
                var drawing = canvas.drawing
                drawing.strokes.append(ink(at: CGPoint(x: 100 + Double(i % 10) * 20, y: 520 + Double(turn * 150 + i)), second: 1000 + Double(i)))
                canvas.drawing = drawing
                between()
                spent += clock.measure { view.canvasViewDrawingDidChange(canvas) }
            }
            return 150 / (spent / .seconds(1))
        }
        _ = each(0) {} // the first strokes pay for what is read once
        let plain = each(1) {}
        await desk.record(in: notebook)
        let recording = each(2) { ear.hear(seconds: 0.1); desk.recorder.look() }
        desk.recorder.stop()
        await desk.play(self.recording, in: notebook, at: 0)
        _ = try await veil(on: view, marks: 3)
        let playing = each(3) { desk.player.look() }
        view.veil = nil
        desk.player.close()
        let after = each(4) {} // the drawing grew: what that costs is not the recording's
        print("strokes a second: \(Int(plain)) with nothing on, \(Int(recording)) recording, \(Int(playing)) playing, \(Int(after)) with nothing on again")
        #expect(1 / recording - 1 / plain < pace / 12_000)
        #expect(1 / playing - 1 / plain < pace / 12_000)
        view.flush()
    }
}

/// Sound files brought in and given out.
@MainActor
struct SoundFilesTests {
    let store = NotebookStore(directory: tempDirectory())
    let shelf: RecordingShelf
    let notebook: UUID
    let outside = tempDirectory()

    init() throws {
        shelf = RecordingShelf(store: store)
        notebook = store.create(title: "מחברת").id
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
    }

    private func file(_ name: String, seconds: Int) throws -> URL {
        let url = outside.appending(path: name)
        let writer = try SoundWriter(url: url, rate: 48_000)
        for part in 0..<seconds * 10 { writer.write(tone(from: part * 4800, frames: 4800)) }
        writer.close()
        return url
    }

    @Test func aSoundFileBecomesARecordingAndABrokenOneIsNamed() async throws {
        let good = try file("הרצאה 4.aac", seconds: 3)
        let bad = outside.appending(path: "לא קול.mp3")
        try Data("text".utf8).write(to: bad)
        let failed = await shelf.bring([good, bad], into: notebook)
        #expect(failed == ["לא קול.mp3"])
        let book = shelf.book(notebook)
        #expect(book.live.map(\.title) == ["הרצאה 4"])
        #expect(abs((book.live.first?.seconds ?? 0) - 3) < 0.2)
        #expect(book.sounds.first?.imported == true)
        #expect(try FileManager.default.contentsOfDirectory(atPath: shelf.folder(notebook).path(percentEncoded: false)).sorted()
            == [try #require(book.sounds.first).file, "recordings.json"].sorted(), "nothing half done is left")
    }

    @Test func recordingsAreGivenOutAsTheyWereCut() async throws {
        _ = await shelf.bring([try file("א.aac", seconds: 4), try file("א.aac", seconds: 4)], into: notebook)
        let first = try #require(shelf.book(notebook).live.first?.id)
        shelf.arrange(notebook) { $0.trim(first, from: 1, to: 3) }
        let files = try await shelf.files(of: shelf.book(notebook).live, in: notebook)
        #expect(files.map(\.lastPathComponent) == ["א.m4a", "א 2.m4a"])
        let lengths = try await [AVURLAsset(url: files[0]).load(.duration).seconds, AVURLAsset(url: files[1]).load(.duration).seconds]
        #expect(abs(lengths[0] - 2) < 0.2 && abs(lengths[1] - 4) < 0.2, "\(lengths)")
    }

    @Test func aLineOfTimeIsFinerTheFartherTheFingerIs() {
        #expect([0, 60, 120, 400].map { PlayerTime.pace(away: $0) } == [1, 0.5, 0.25, 0.1])
        #expect([0, 42, 724, 3723].map { soundTime($0) } == ["0:00", "0:42", "12:04", "1:02:03"])
    }
}
#endif
