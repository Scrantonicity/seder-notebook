#if canImport(UIKit)
import Darwin
import PDFKit
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// The memory the system counts as the app's, in megabytes.
nonisolated func footprint() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let told = withUnsafeMutablePointer(to: &info) { info in
        info.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(task_self_trap(), task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    return told == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
}

/// Looks at the main thread from beside it, and writes down where it is each time it has not
/// answered for a while.
nonisolated final class StackWatch: @unchecked Sendable {
    private let main: thread_t, stack: ClosedRange<UInt>, lock = NSLock()
    private var beat = ContinuousClock.now, on = true, seen: [[UInt]] = []

    /// On the main thread.
    init() {
        main = mach_thread_self()
        let top = UInt(bitPattern: pthread_get_stackaddr_np(pthread_self()))
        stack = (top - UInt(pthread_get_stacksize_np(pthread_self())))...(top - 16)
        Thread { [self] in
            while lock.withLock({ on }) {
                usleep(8000)
                if lock.withLock({ ContinuousClock.now - beat > .milliseconds(50) }) {
                    let places = look()
                    lock.withLock { seen.append(places) }
                }
            }
        }.start()
    }

    func answered() { lock.withLock { beat = .now } }

    /// While the thread is held nothing may ask for memory: it may hold the lock of that.
    private func look() -> [UInt] {
        withUnsafeTemporaryAllocation(of: UInt.self, capacity: 200) { places in
            var count = 0
            guard thread_suspend(main) == KERN_SUCCESS else { return [] }
            #if arch(x86_64)
            var state = x86_thread_state64_t()
            var size = mach_msg_type_number_t(MemoryLayout<x86_thread_state64_t>.size / 4)
            let told = withUnsafeMutablePointer(to: &state) { $0.withMemoryRebound(to: natural_t.self, capacity: Int(size)) { thread_get_state(main, x86_THREAD_STATE64, $0, &size) } }
            var (at, frame) = (UInt(state.__rip), UInt(state.__rbp))
            #else
            var state = arm_thread_state64_t()
            var size = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / 4)
            let told = withUnsafeMutablePointer(to: &state) { $0.withMemoryRebound(to: natural_t.self, capacity: Int(size)) { thread_get_state(main, ARM_THREAD_STATE64, $0, &size) } }
            var (at, frame) = (UInt(state.__pc), UInt(state.__fp))
            #endif
            while told == KERN_SUCCESS, count < 200 {
                places[count] = at
                count += 1
                guard stack.contains(frame), frame % 8 == 0, let link = UnsafePointer<UInt>(bitPattern: frame), link[0] > frame else { break }
                (at, frame) = (link[1], link[0])
            }
            thread_resume(main)
            return Array(places[0..<count])
        }
    }

    /// The places seen most, each with how often: the app's own that led there, and where the system was.
    /// Many times at one instruction that waits for nothing is a machine that gave the thread no time.
    func stop() -> [String] {
        let seen = lock.withLock { on = false; return self.seen }
        var often: [String: [UInt]] = [:]
        for places in seen {
            var mine: [String] = [], system: [String] = []
            for place in places {
                var info = Dl_info()
                guard dladdr(UnsafeRawPointer(bitPattern: place), &info) != 0, let file = info.dli_fname, let name = info.dli_sname else { continue }
                if String(cString: file).contains("SederNotebook") { mine.append(String(cString: name)) } else if mine.isEmpty { system.append(String(cString: name)) }
            }
            // What the thread was in, and then how the app came there.
            let inner = system.count > 6 ? system.prefix(3) + ["..."] + system.suffix(3) : system
            let names = inner.map { String($0.prefix(70)) } + mine.prefix(6)
            often[names.joined(separator: " < "), default: []].append(places.first ?? 0)
        }
        return often.sorted { $0.value.count > $1.value.count }.prefix(6).map { "\($0.value.count) times, at \(Set($0.value).count) instructions, \($0.key)" }
    }
}

/// Asks for a turn on the main thread every few milliseconds, and keeps the longest it had to
/// wait: for as long the screen stood still. What other tests do meanwhile counts too, so the
/// number says something only of a run with one suite.
@MainActor final class MainThreadWatch {
    private(set) var longest = 0.0
    private var task: Task<Void, Never>?
    let stack = StackWatch()
    private let (work, fetched) = (MainThreadWatch.work, MainThreadWatch.fetched)

    /// How long the main thread worked until now, in milliseconds. The rest of a wait is a machine that gave it no time.
    private static var work: Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1_000_000 }
    /// How many pages of memory were fetched from the disk until now.
    private static var fetched: Int {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return usage.ru_majflt
    }
    /// What the thread itself did of the time since the watch began.
    var own: String { "\(Int(Self.work - work)) ms of work, \(Self.fetched - fetched) pages fetched" }

    init() {
        // From here, and not from the task's first turn: work that begins at once would be missed.
        var last = ContinuousClock.now
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(4))
                let now = ContinuousClock.now
                guard let self else { return }
                longest = max(longest, (now - last) / .milliseconds(1) - 4)
                stack.answered()
                last = now
            }
        }
    }

    func stop() async -> Double {
        try? await Task.sleep(for: .milliseconds(30)) // it has seen what was just done
        task?.cancel()
        await task?.value // its last turn: a thread that was still busy is no thread that was free
        return longest
    }
}

/// A book of five hundred pages, a tenth of them scanned.
@MainActor
struct LargeFileTests {
    static let count = 500
    /// How long each step held the main thread, in milliseconds.
    private final class Held { var all: [String: Double] = [:] }
    private let held = Held()

    /// Text on every page, and on every tenth a picture of a sheet of paper as a scanner makes it.
    private static func book() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "book-\(UUID().uuidString).pdf")
        let sheet = CGSize(width: 1240, height: 1754), page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (1, true)
        // The grain of the paper, which is what makes a scan weigh what it does.
        var random = SystemRandomNumberGenerator()
        let grain = (0..<Int(sheet.width * sheet.height)).map { _ in UInt8.random(in: 205...255, using: &random) }
        let paper = try #require(CGDataProvider(data: Data(grain) as CFData).flatMap {
            CGImage(width: Int(sheet.width), height: Int(sheet.height), bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: Int(sheet.width),
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: $0, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        })
        try UIGraphicsPDFRenderer(bounds: page).writePDF(to: url) { context in
            for number in 1...count {
                autoreleasepool {
                    context.beginPage()
                    if number % 10 == 0 {
                        let scan = UIGraphicsImageRenderer(size: sheet, format: format).jpegData(withCompressionQuality: 0.7) { _ in
                            UIImage(cgImage: paper).draw(in: CGRect(origin: .zero, size: sheet))
                            for line in 0..<40 { "\(number).\(line) a line of a scanned page, as long as the sheet is wide".draw(at: CGPoint(x: 90, y: 90 + 40 * line), withAttributes: [.font: UIFont.systemFont(ofSize: 28)]) }
                        }
                        UIImage(data: scan)?.draw(in: page)
                    } else {
                        for line in 0..<40 { "\(number).\(line) a line of a printed page, as long as the page is wide".draw(at: CGPoint(x: 45, y: 40 + 19 * line), withAttributes: [.font: UIFont.systemFont(ofSize: 13)]) }
                    }
                }
            }
        }
        return url
    }

    private func step<T>(_ name: String, _ work: () async throws -> T) async rethrows -> T {
        let watch = MainThreadWatch(), start = ContinuousClock.now
        let made = try await work()
        let took = (ContinuousClock.now - start) / .milliseconds(1), own = watch.own, longest = await watch.stop()
        held.all[name] = longest
        for place in watch.stack.stop() { print("PLACE \(name): \(place)") }
        try? await Task.sleep(for: .milliseconds(500)) // what the step let go of is given back
        print("MEASURE large file, \(name): \(Int(took)) ms in all, the main thread held \(Int(longest)) ms at the longest, \(own), \(Int(footprint())) MB after")
        return made
    }

    private func timed<T>(_ name: String, _ work: () throws -> T) rethrows -> T {
        let start = ContinuousClock.now
        defer { print("MEASURE large file, of it \(name): \(((ContinuousClock.now - start) / .milliseconds(1)).formatted(.number.precision(.fractionLength(1)))) ms") }
        return try work()
    }

    /// What the steps are made of, each by itself.
    private func parts(of notebook: Notebook, from file: URL, in store: NotebookStore) throws {
        let copy = tempDirectory()
        defer { try? FileManager.default.removeItem(at: copy) }
        try timed("the file's copy") { _ = try NotebookStore(directory: copy).keepSource(file, in: UUID(), name: "a.pdf") }
        let document = try timed("opening the PDF") { try PDFImportJob.open(file) }
        timed("the pages of five hundred slides") { for i in 0..<Self.count { _ = PDFImportJob.page(forSlide: i, of: document, source: "a", margin: .none) } }
        timed("one writing of the list of pages") { store.update(notebook) }
        timed("reading the ink of every page") { for page in notebook.pages { _ = store.drawing(notebook: notebook.id, page: page.id) } }
        let layout = timed("laying the pages out") { NotebookLayout(pages: notebook.pages) }
        timed("finding the place of every page") { for page in notebook.pages { _ = layout.frame(of: page.id) } }
        for index in [0, 9, 19, 19] {
            let page = notebook.pages[index]
            timed("drawing page \(index + 1) on the screen's own thread") {
                _ = UIGraphicsImageRenderer(size: page.size).image {
                    PageImage.drawBackground(page, source: store.sourceDocument(notebook: notebook.id, source: page.background!.source), elements: [], media: nil, in: $0.cgContext)
                }
            }
        }
    }

    private func open(_ notebook: UUID, in store: NotebookStore, on window: UIWindow) throws -> NotebookCanvasView {
        let view = timed("making the canvas") { NotebookCanvasView(store: store, notebookID: notebook) }
        view.frame = window.bounds
        timed("its place in the window") {
            window.addSubview(view)
            view.layoutIfNeeded()
        }
        return view
    }

    /// The pages in view and beside it have their pictures.
    private func drawn(_ view: NotebookCanvasView) async throws {
        func find(_ view: UIView) -> PageUnderlay? { view as? PageUnderlay ?? view.subviews.lazy.compactMap(find).first }
        let underlay = try #require(find(view))
        try await Task.sleep(for: .milliseconds(50))
        try await until { underlay.making.isEmpty }
    }

    @Test func fiveHundredPagesComeInOpenAndTakeInk() async throws {
        let dir = tempDirectory(), file = try Self.book()
        defer { for url in [dir, file] { try? FileManager.default.removeItem(at: url) } }
        let scene = try #require(UIApplication.shared.connectedScenes.first { $0 is UIWindowScene } as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1180, height: 820)
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1))
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        print("MEASURE large file: \(Self.count) pages, \(size / 1_048_576) MB on disk, \(Int(footprint())) MB of memory before")

        let store = NotebookStore(directory: dir)
        let options = ImportOptions(title: "Book", margin: .none, blankAfterEach: false)
        let job = try await step("import") {
            let name = try await NotebookStore.sourceName(of: file)
            let job = try timed("the first page") { try store.importPDF(at: file, name: name, options: options) }
            await job.task?.value
            return job
        }
        let id = job.notebookID
        #expect(job.state == .finished(skipped: 0))
        let pages = try #require(store.notebook(id)).livePages
        try #require(pages.count == Self.count)
        #expect(pages.map(\.background?.pageIndex) == Array(0..<Self.count)) // each once, in the order of the file

        try parts(of: #require(store.notebook(id)), from: file, in: store)

        // What the first notebook of a run costs, however long it is.
        let short = store.create(title: "One page").id
        try await step("open a notebook of one page") {
            let view = try open(short, in: store, on: window)
            try await drawn(view)
            view.close()
            view.removeFromSuperview()
        }
        var view: NotebookCanvasView? = try await step("open") {
            let view = try open(id, in: store, on: window)
            try await drawn(view)
            return view
        }
        let far = pages[399]
        try await step("go to page 400") {
            timed("the scroll itself") { view!.scroll(to: far.id, animated: false) }
            try await drawn(view!)
        }
        #expect(view!.current == far.id)
        try await step("write and save") {
            let canvas = view!.canvas
            let top = try #require(NotebookLayout(pages: store.notebook(id)!.livePages).origin(of: far.id))
            var ink = canvas.drawing
            ink.append(testInk(at: CGPoint(x: 200, y: top.y + 300)))
            canvas.drawing = ink
            view!.canvasViewDrawingDidChange(canvas)
            try await until { store.saveState != .saving && !store.drawing(notebook: id, page: far.id).strokes.isEmpty }
        }
        for lap in 1...3 {
            try await step("forty more pages, lap \(lap)") {
                for page in pages[(lap * 40)..<(lap * 40 + 40)] {
                    view!.scroll(to: page.id, animated: false)
                    try await drawn(view!)
                }
            }
        }
        view!.scroll(to: far.id, animated: false)
        await step("close") {
            view!.close()
            view!.removeFromSuperview()
            view = nil
        }
        try await Task.sleep(for: .seconds(2))
        print("MEASURE large file, closed for two seconds: \(Int(footprint())) MB")

        // As an app that starts now finds it.
        let fresh = try await step("start again") { NotebookStore(directory: dir) }
        let again = try await step("open again") {
            let view = try open(id, in: fresh, on: window)
            try await drawn(view)
            return view
        }
        #expect(again.current == far.id)
        #expect(again.canvas.drawing.strokes.count == 1)
        #expect(fresh.drawing(notebook: id, page: far.id).strokes.count == 1)
        again.close()
        again.removeFromSuperview()
        for (name, longest) in held.all { #expect(longest < 100 * pace, "\(name)") }
    }
}
#endif
