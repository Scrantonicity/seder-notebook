#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// Pictures and what is like them on the real canvas: each act is one step to take back.
@MainActor
struct MediaLayerTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: UUID
    let page: UUID
    let manager = UndoManager()
    let view: NotebookCanvasView
    let canvas: PKCanvasView
    let handle = CanvasHandle()

    var things: ElementLayer { view.things }
    var objects: PageObjects { handle.objects }

    init() throws {
        let made = store.create(title: "פיזיקה")
        (notebook, page) = (made.id, made.pages[0].id)
        let name = "media-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        view = NotebookCanvasView(store: store, notebookID: notebook, settings: defaults)
        canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first)
        view.history = { [manager] _ in manager }
        view.handle = handle
        view.things.pasteboard = .withUniqueName()
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
    }

    /// The step of the event that just passed closes, and the screen around has heard of it.
    private func turn() async throws { try await Task.sleep(for: .milliseconds(30)) }

    private func until(_ done: () -> Bool) async throws {
        for _ in 0..<400 where !done() { try await Task.sleep(for: .milliseconds(20)) }
        #expect(done())
    }

    private func onPage() -> [PageElement] { store.elements(notebook: notebook, page: page) }

    /// A picture on the page of what `draw` draws on white, and chosen.
    @discardableResult
    private func picture(_ frame: CGRect, angle: CGFloat = 0, _ draw: @escaping (CGContext) -> Void) throws -> PageElement {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let data = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 200), format: format).pngData {
            UIColor.white.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
            draw($0.cgContext)
        }
        let file = try store.addPicture(PictureFile(data), notebook: notebook)
        let element = PageElement(frame: frame, kind: .picture(PictureBody(file: file)), angle: angle)
        things.put([element], on: page)
        return element
    }

    @Test func aPictureBecomesInkInItsPlace() async throws {
        try picture(CGRect(x: 100, y: 200, width: 400, height: 200)) {
            $0.setLineWidth(5)
            $0.move(to: CGPoint(x: 40, y: 50))
            $0.addLine(to: CGPoint(x: 360, y: 50))
            $0.strokePath()
        }
        try await turn()
        objects.perform(.toInk)
        try await until { !canvas.drawing.strokes.isEmpty }
        let origin = try #require(view.layout.frame(of: page)?.origin), box = canvas.drawing.bounds.offsetBy(dx: -origin.x, dy: -origin.y)
        #expect(canvas.drawing.strokes.count == 1 && onPage().isEmpty)
        #expect(abs(box.midX - 300) < 6 && abs(box.midY - 250) < 6 && (305...345).contains(box.width))
        try await turn()
        manager.undo()
        #expect(canvas.drawing.strokes.isEmpty && onPage().count == 1)
        manager.redo()
        #expect(canvas.drawing.strokes.count == 1 && onPage().isEmpty)
    }

    @Test func aPictureWithNoLinesStays() async throws {
        try picture(CGRect(x: 100, y: 200, width: 400, height: 200)) { _ in }
        objects.perform(.toInk)
        try await until { objects.trouble != nil }
        #expect(onPage().count == 1 && canvas.drawing.strokes.isEmpty)
    }
}
#endif
