#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// The student zoomed in and went to another app. The place they looked at, and how large, is
/// there when they come back: through the sizes the screen passes on the way, after the app was
/// closed, and on a screen that was turned.
@MainActor
struct SightTests {
    let store = NotebookStore(directory: tempDirectory())
    static let side = CGSize(width: 1180, height: 750), up = CGSize(width: 820, height: 1110)

    private func notebook() -> (id: UUID, pages: [UUID]) {
        let made = store.create(title: "סטטיסטיקה א")
        let pages = [made.pages[0].id] + (0..<2).compactMap { _ in store.addPage(to: made.id) }
        for page in pages { store.save(testInk(), notebook: made.id, page: page) }
        return (made.id, pages)
    }

    private func open(_ notebook: UUID, at page: UUID? = nil, sight: Sight? = nil, onePage: Bool = false,
                      size: CGSize = side) throws -> (view: NotebookCanvasView, canvas: PKCanvasView) {
        let view = NotebookCanvasView(store: store, notebookID: notebook, startAt: page, sight: sight)
        view.onePage = onePage
        view.reload()
        resize(view, size)
        return (view, try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first))
    }

    private func resize(_ view: NotebookCanvasView, _ size: CGSize) {
        view.frame = CGRect(origin: .zero, size: size)
        view.layoutIfNeeded()
    }

    /// The student moves the page with two fingers and lets go.
    private func look(_ view: NotebookCanvasView, _ canvas: PKCanvasView, zoom: CGFloat, at offset: CGPoint) {
        view.scrollViewWillBeginZooming(canvas, with: nil)
        view.zoom(to: zoom)
        view.scrollViewWillBeginDragging(canvas)
        canvas.contentOffset = offset
    }

    private func expect(_ canvas: PKCanvasView, zoom: CGFloat, at offset: CGPoint, _ comment: Comment, at place: SourceLocation = #_sourceLocation) {
        #expect(abs(canvas.zoomScale - zoom) < 0.0005, comment, sourceLocation: place)
        #expect(abs(canvas.contentOffset.x - offset.x) < 0.5 && abs(canvas.contentOffset.y - offset.y) < 0.5,
                "\(comment): \(canvas.contentOffset), was \(offset)", sourceLocation: place)
    }

    /// What is in the middle of the screen, in the space of the notebook.
    private func middle(_ canvas: PKCanvasView) -> CGPoint {
        CGPoint(x: canvas.bounds.midX / canvas.zoomScale, y: canvas.bounds.midY / canvas.zoomScale)
    }

    @Test(arguments: [false, true]) func theSizesTheScreenPassesOnTheWayToAnotherAppLeaveTheZoom(onePage: Bool) throws {
        let (view, canvas) = try open(notebook().id, onePage: onePage)
        look(view, canvas, zoom: 3, at: CGPoint(x: 1900, y: 1200))
        let zoom = canvas.zoomScale, there = canvas.contentOffset
        #expect(zoom > 4 && there.x == 1900)
        // Turned and back; half the screen and a third; the same width with less height.
        for way in [[Self.up], [CGSize(width: 590, height: 750), CGSize(width: 375, height: 750)], [CGSize(width: 1180, height: 400)],
                    [Self.up, CGSize(width: 820, height: 1180), CGSize(width: 1180, height: 820)]] {
            for size in way { resize(view, size) }
            resize(view, Self.side)
            expect(canvas, zoom: zoom, at: there, "\(way)")
        }
        // At the bottom corner a smaller screen has nothing further on to show.
        let end = CGPoint(x: canvas.contentSize.width - 1180, y: canvas.contentSize.height - 750)
        canvas.contentOffset = end
        for size in [Self.up, CGSize(width: 1180, height: 1000), Self.side] { resize(view, size) }
        expect(canvas, zoom: zoom, at: end, "at the corner")
        // And a page that is as wide as the screen stays where it was scrolled to.
        look(view, canvas, zoom: 1, at: CGPoint(x: 0, y: 600))
        let wide = canvas.zoomScale
        for size in [Self.up, Self.side] { resize(view, size) }
        expect(canvas, zoom: wide, at: CGPoint(x: 0, y: 600), "as wide as the screen")
    }

    @Test func aTurnedScreenKeepsTheZoomOfThePageAndTheMiddle() throws {
        let (view, canvas) = try open(notebook().id)
        look(view, canvas, zoom: 2.5, at: CGPoint(x: 1000, y: 3000))
        let before = middle(canvas)
        resize(view, Self.up)
        #expect(abs(canvas.zoomScale / (820 / 768) - 2.5) < 0.001)
        #expect(abs(middle(canvas).x - before.x) < 0.5 && abs(middle(canvas).y - before.y) < 0.5)
        // From where the student went on to, not from where the screen was turned.
        canvas.contentOffset.y += 500
        let next = middle(canvas)
        resize(view, Self.side)
        #expect(abs(canvas.zoomScale / (1180 / 768) - 2.5) < 0.001)
        #expect(abs(middle(canvas).x - next.x) < 0.5 && abs(middle(canvas).y - next.y) < 0.5)
    }

    @Test(arguments: [false, true]) func aNotebookIsPutBackWhereItWasAfterTheAppWasClosed(onePage: Bool) async throws {
        let (id, pages) = notebook()
        let (view, canvas) = try open(id, at: pages[1], onePage: onePage)
        var kept: Sight?
        view.onSight = { kept = $0 }
        // Not touched: it opens as a notebook does.
        view.leave()
        try await Task.sleep(for: .milliseconds(30))
        #expect(kept == nil)

        look(view, canvas, zoom: 3, at: CGPoint(x: 1700, y: onePage ? 1500 : 6500))
        let zoom = canvas.zoomScale, there = canvas.contentOffset
        view.leave()
        resize(view, Self.up) // the picture the system takes
        view.leave()
        try await until { kept != nil }
        let sight = try JSONDecoder().decode(Sight.self, from: JSONEncoder().encode(try #require(kept)))

        // The screen finds its size in steps while the notebook opens.
        let (again, paper) = try open(id, at: pages[1], sight: sight, onePage: onePage, size: CGSize(width: 1180, height: 820))
        resize(again, Self.side)
        expect(paper, zoom: zoom, at: there, "opened again")
        #expect(again.currentPage == view.currentPage)
        // Closed again before anything was touched.
        kept = nil
        again.onSight = { kept = $0 }
        again.close()
        try await until { kept != nil }
        #expect(kept == sight)

        // Without what the window kept, from the library: the page, as wide as the screen.
        let (fresh, whole) = try open(id, at: pages[1], onePage: onePage)
        #expect(abs(whole.zoomScale - 1180 / 768) < 0.001 && whole.contentOffset.x == 0 && fresh.currentPage == pages[1])
    }

    /// The page that was looked at is gone, or another was asked for.
    @Test func aPlaceThatIsNoLongerThereOpensAsUsual() throws {
        let (id, pages) = notebook()
        let (view, canvas) = try open(id, at: pages[1], sight: Sight(page: UUID(), zoom: 3, x: 400, y: 500))
        #expect(abs(canvas.zoomScale - 1180 / 768) < 0.001 && view.currentPage == pages[1])

        let asked = NotebookCanvasView(store: store, notebookID: id, startAt: pages[0], sight: Sight(page: pages[0], zoom: 3, x: 400, y: 500))
        asked.scroll(to: pages[2], animated: false)
        resize(asked, Self.side)
        #expect(asked.currentPage == pages[2])
    }

    @Test func aBoardStaysWhereItWas() async throws {
        let board = store.createBoard(title: "לוח").id
        let page = try #require(store.notebook(board)?.livePages.first?.id)
        store.save(testInk(), notebook: board, page: page)
        let (view, canvas) = try open(board)
        var kept: Sight?
        view.onSight = { kept = $0 }
        look(view, canvas, zoom: 1.5, at: CGPoint(x: canvas.contentOffset.x + 310, y: canvas.contentOffset.y + 220))
        let zoom = canvas.zoomScale, there = canvas.contentOffset
        for size in [Self.up, CGSize(width: 375, height: 750), Self.side] { resize(view, size) }
        expect(canvas, zoom: zoom, at: there, "there and back")
        view.leave()
        try await until { kept != nil }
        let (_, again) = try open(board, sight: kept)
        expect(again, zoom: zoom, at: there, "opened again")
    }
}
#endif
