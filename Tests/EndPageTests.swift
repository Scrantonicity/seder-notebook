#if canImport(UIKit)
import CoreGraphics
import Foundation
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// The empty page that always waits after the last one.
@MainActor struct EndPageTests {
    private let directory = tempDirectory()
    private let store: NotebookStore
    private let notebook: UUID

    init() {
        store = NotebookStore(directory: directory)
        notebook = store.create(title: "מבוא").id
    }

    private var pages: [Page] { store.notebook(notebook)?.livePages ?? [] }

    /// What the next start of the app reads.
    private func again() throws -> Notebook { try #require(NotebookStore(directory: directory).notebook(notebook)) }

    private func open() throws -> (view: NotebookCanvasView, canvas: PKCanvasView) {
        let view = NotebookCanvasView(store: store, notebookID: notebook)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        return (view, try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first))
    }

    private func turnOfTheRunLoop() async throws { try await Task.sleep(for: .milliseconds(60)) }

    @Test func scrollingDownAlwaysFindsAnotherPage() async throws {
        let (view, canvas) = try open()
        try await turnOfTheRunLoop()
        #expect(pages.count > 1, "the page after the first is there before anyone scrolls")
        for _ in 0..<12 {
            canvas.contentOffset.y = canvas.contentSize.height - canvas.bounds.height
            view.scrollViewDidScroll(canvas)
            let at = canvas.contentOffset.y
            try await turnOfTheRunLoop()
            #expect(canvas.contentOffset.y == at, "a page that is added does not move what is on screen")
            #expect(canvas.contentSize.height - canvas.bounds.height > at)
        }
        #expect(pages.count > 10)
        #expect(store.notebook(notebook)?.ownPages.count == 1, "none of them counts until something is on it")
        view.close()
        #expect(pages.count == 1)
        #expect(try again().pages.count == 1)
    }

    @Test func aPageThatIsWrittenOnStaysWithTheEmptyOnesBeforeIt() async throws {
        let (view, canvas) = try open()
        canvas.contentOffset.y = canvas.contentSize.height
        view.scrollViewDidScroll(canvas)
        try await turnOfTheRunLoop()
        let third = try #require(pages.dropFirst(2).first)
        #expect(store.save(testInk(), notebook: notebook, page: third.id))
        #expect(store.notebook(notebook)?.ownPages.map(\.id) == pages.prefix(3).map(\.id))
        view.close()
        #expect(pages.count == 3)
        let kept = try again()
        #expect(kept.pages.map(\.id) == pages.map(\.id))
        #expect(NotebookStore(directory: directory).drawing(notebook: notebook, page: third.id).strokes.count == 1)
    }

    @Test func aStrokeOnTheEmptyPageIsKeptWhenTheNotebookIsClosedAtOnce() async throws {
        let (view, canvas) = try open()
        try await turnOfTheRunLoop()
        let second = try #require(view.layout.frame(of: pages[1].id))
        canvas.drawing = testInk(at: CGPoint(x: 100, y: second.minY + 100))
        view.canvasViewDrawingDidChange(canvas)
        view.close()
        #expect(pages.count == 2)
        #expect(store.drawing(notebook: notebook, page: pages[1].id).strokes.count == 1)
    }

    @Test func askingForAPageGivesTheOneThatWaits() throws {
        store.addWaitingPage(to: notebook)
        let waiting = pages[1].id
        #expect(store.addPage(to: notebook, after: pages[0].id) == waiting)
        #expect(pages.count == 2 && !pages[1].isWaiting)
        store.dropWaitingPages(in: notebook)
        #expect(pages.count == 2, "a page the student asked for is theirs, empty or not")
        store.addWaitingPage(to: notebook)
        #expect(store.addPage(to: notebook) == pages[2].id)
        #expect(store.notebook(notebook)?.ownPages.count == 3)
    }

    @Test func aMarkedPageAndTheOnlyPageStay() throws {
        store.addWaitingPage(to: notebook)
        store.setBookmark(true, page: pages[1].id, in: notebook)
        store.dropWaitingPages(in: notebook)
        #expect(pages.count == 2)
        store.trashPages([pages[0].id], in: notebook)
        store.setBookmark(false, page: pages[0].id, in: notebook)
        store.dropWaitingPages(in: notebook)
        #expect(pages.count == 1 && !pages[0].isWaiting)
    }

    @Test func thePageAfterTheLastIsTurnedToAsWell() async throws {
        let view = NotebookCanvasView(store: store, notebookID: notebook)
        view.onePage = true
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        view.reload()
        try await turnOfTheRunLoop()
        #expect(view.neighbour(1) != nil)
        view.show(pages[1].id)
        try await turnOfTheRunLoop()
        #expect(view.neighbour(1) != nil)
    }
}
#endif
