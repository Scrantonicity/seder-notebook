#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// How long the screen stands still in a notebook of one page, of three hundred and of fifteen hundred:
/// as it opens, as its pages go by, as it is written on meanwhile and as it closes.
@MainActor @Suite(.serialized)
struct LongStopsTests {
    /// A page of handwriting: a hundred and fifty short lines of thirty points.
    private static let page: PKDrawing = {
        PKDrawing(strokes: (0..<150).map { number in
            let from = CGPoint(x: CGFloat(60 + number % 15 * 42), y: CGFloat(90 + number / 15 * 60))
            let points = (0..<30).map { at in
                PKStrokePoint(location: CGPoint(x: from.x + CGFloat(at), y: from.y + 9 * sin(CGFloat(at) / 3 + CGFloat(number))), timeOffset: Double(at) / 120,
                              size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .init(timeIntervalSince1970: Double(number))))
        })
    }()

    private final class Said { var held: [String: [Double]] = [:] }

    private func step<T>(_ name: String, _ said: Said, _ work: () async throws -> T) async rethrows -> T {
        let watch = MainThreadWatch(), start = ContinuousClock.now
        let made = try await work()
        let took = (ContinuousClock.now - start) / .milliseconds(1), own = watch.own, longest = await watch.stop()
        let places = watch.stack.stop()
        said.held[name, default: []].append(longest)
        print("MEASURE \(name): held \(Int(longest)) ms of \(Int(took)), \(own), \(Int(footprint())) MB")
        for place in places.prefix(3) { print("PLACE \(name): \(place)") }
        return made
    }

    private func drawn(_ view: NotebookCanvasView) async throws {
        func find(_ view: UIView) -> PageUnderlay? { view as? PageUnderlay ?? view.subviews.lazy.compactMap(find).first }
        let underlay = try #require(find(view))
        try await Task.sleep(for: .milliseconds(30))
        try await until { underlay.making.isEmpty }
    }

    private func term(in dir: URL, count: Int, written: Int) async throws -> (id: UUID, pages: [Page]) {
        let store = NotebookStore(directory: dir)
        var notebook = store.create(title: "A term")
        notebook.pages += (1..<count).map { _ in notebook.pages[0].copy() }
        store.update(notebook)
        let id = notebook.id, pages = try #require(store.notebook(id)).livePages
        try #require(pages.count == count)
        for page in pages.prefix(written) { store.save(Self.page, notebook: id, page: page.id) }
        try await until { store.saveState != .saving }
        try await Task.sleep(for: .seconds(1))
        return (id, pages)
    }

    /// The files of these pages, read on every core at once.
    nonisolated private static func together(_ files: [(id: UUID, url: URL)]) -> [UUID: PKDrawing] {
        let lock = NSLock()
        nonisolated(unsafe) var all: [UUID: PKDrawing] = [:]
        DispatchQueue.concurrentPerform(iterations: files.count) { at in
            guard let data = try? Data.opened(at: files[at].url), let ink = PKDrawing.read(data) else { return }
            lock.withLock { all[files[at].id] = ink }
        }
        return all
    }

    /// Part by part, what opening three hundred written pages waits for.
    @Test func whatAnOpeningIsMadeOf() async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (id, pages) = try await term(in: dir, count: 300, written: 300)
        let layout = NotebookLayout(pages: pages), canvas = PKCanvasView(frame: CGRect(x: 0, y: 0, width: 1180, height: 820))
        for _ in 1...3 {
            let store = NotebookStore(directory: dir), clock = ContinuousClock()
            var (ink, same, all, ledger) = ([UUID: PKDrawing](), [UUID: PKDrawing](), PKDrawing(), InkLedger(layout: layout))
            let files = pages.map { ($0.id, store.files(notebook: id, page: $0.id).url(.ink)) }
            let one = clock.measure { ink = store.drawings(notebook: id, pages: layout.ids) }
            let many = clock.measure { same = Self.together(files) }
            let merge = clock.measure { all = StrokeSplitter.merge(ink, layout: layout) }
            let put = clock.measure { canvas.drawing = all }
            let known = clock.measure { ledger = InkLedger(ink, layout: layout, canvas: canvas.drawing) }
            #expect(ledger.isLong && same.count == ink.count && same.allSatisfy { $0.value.strokes.count == ink[$0.key]?.strokes.count })
            let parts = [("read one by one", one), ("read on \(ProcessInfo.processInfo.activeProcessorCount) cores", many), ("joined", merge), ("put on the canvas", put), ("known again", known)]
            print("MEASURE an opening: " + parts.map { "\($0) \(Int($1 / .milliseconds(1)))" }.joined(separator: ", ") + " ms")
        }
    }

    @Test(arguments: [(1, 1), (300, 300), (1500, 300)]) func howLongTheScreenStandsStill(count: Int, written: Int) async throws {
        let dir = tempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let scene = try #require(UIApplication.shared.connectedScenes.first { $0 is UIWindowScene } as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1180, height: 820)
        window.isHidden = false
        defer { window.isHidden = true }
        let (id, pages) = try await term(in: dir, count: count, written: written)

        let said = Said(), name = "\(count) pages"
        for _ in 1...3 {
            let fresh = NotebookStore(directory: dir)
            var view: NotebookCanvasView? = try await step("\(name), opens", said) {
                let clock = ContinuousClock.now
                let view = NotebookCanvasView(store: fresh, notebookID: id, startAt: pages[0].id)
                let made = ContinuousClock.now
                view.frame = window.bounds
                window.addSubview(view)
                view.layoutIfNeeded()
                print("MEASURE \(name), the canvas is made in \(Int((made - clock) / .milliseconds(1))) ms and laid out in \(Int((ContinuousClock.now - made) / .milliseconds(1)))")
                try await drawn(view)
                return view
            }
            let canvas = view!.canvas
            try await Task.sleep(for: .milliseconds(500))
            // As a finger does it: a little at a time, through ten pages.
            try await step("\(name), ten pages go by", said) {
                let end = min(canvas.contentSize.height - 820, canvas.contentOffset.y + 12_000)
                var inApp = Duration.zero, most = Duration.zero, moves = 0
                while canvas.contentOffset.y < end {
                    let start = ContinuousClock.now
                    canvas.contentOffset.y += 80
                    let took = ContinuousClock.now - start
                    (inApp, most, moves) = (inApp + took, max(most, took), moves + 1)
                    try await Task.sleep(for: .milliseconds(12))
                }
                if moves > 0 { print("MEASURE \(name), a move of the page: \((inApp / .milliseconds(1) / Double(moves)).formatted(.number.precision(.fractionLength(2)))) ms, \(Int(most / .milliseconds(1))) at the most") }
            }
            try await step("\(name), forty pages in leaps", said) {
                for page in pages.dropFirst(60).prefix(40) {
                    view!.scroll(to: page.id, animated: false)
                    try await drawn(view!)
                }
            }
            try await step("\(name), a line, a scroll and its save", said) {
                let place = view!.visible
                canvas.drawing = canvas.drawing.appending(testInk(at: CGPoint(x: 200, y: place.midY)))
                view!.canvasViewDrawingDidChange(canvas)
                for _ in 0..<60 {
                    canvas.contentOffset.y += 20
                    try await Task.sleep(for: .milliseconds(12))
                }
                try await Task.sleep(for: .seconds(3))
                try await until { fresh.saveState != .saving }
            }
            await step("\(name), closes", said) {
                view!.close()
                view!.removeFromSuperview()
                view = nil
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        for (name, all) in said.held.sorted(by: { $0.key < $1.key }) { print("MEASURE SUM \(name): \(all.map { "\(Int($0))" }.joined(separator: ", ")) ms") }
    }
}
#endif
