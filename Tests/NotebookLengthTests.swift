#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// What a notebook asks of the screen's own thread, by how many pages it has.
@MainActor @Suite(.serialized)
struct NotebookLengthTests {
    private let store = NotebookStore(directory: tempDirectory())
    private let box = PageElement(frame: CGRect(x: 100, y: 100, width: 160, height: 100), kind: .shape(ShapeBody(form: .rectangle)))

    private func open(_ id: UUID) -> NotebookCanvasView {
        let view = NotebookCanvasView(store: store, notebookID: id)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 820)
        view.layoutIfNeeded()
        return view
    }

    /// The first notebook of a run opens without a question to the system about what was copied.
    @Test func aNotebookOpensWithoutTheClipboard() async throws {
        let id = store.create(title: "First").id
        for round in 1...3 {
            let watch = StackWatch(), start = ContinuousClock.now
            let view = open(id)
            let took = (ContinuousClock.now - start) / .milliseconds(1)
            print("MEASURE first notebook, opening \(round): \(Int(took)) ms")
            for place in watch.stop() { print("PLACE first notebook, opening \(round): \(place)") }
            let kept = try #require(Mirror(reflecting: view.things).children.first { $0.label?.hasSuffix("pasteboard") == true }).value
            #expect("\(kept)" == "nil")
            view.close()
        }
    }

    /// What is on the screen is read aloud at once, however long the notebook.
    @Test(arguments: [1, 300, 1500]) func whatIsOnTheScreenIsReadAtOnce(count: Int) throws {
        var notebook = store.create(title: "A term")
        notebook.pages += (1..<count).map { _ in notebook.pages[0].copy() }
        store.update(notebook)
        let page = notebook.pages[count / 2].id
        #expect(store.save([box], notebook: notebook.id, page: page))
        let view = open(notebook.id)
        view.scroll(to: page, animated: false)
        #expect(view.things.accessibilityElements?.count == 1)
        let took = (1...5).map { _ in ContinuousClock().measure { _ = view.things.accessibilityElements } / .milliseconds(1) }
        print("MEASURE read aloud, \(count) pages: \(took.map { $0.formatted(.number.precision(.fractionLength(1))) }.joined(separator: ", ")) ms")
        #expect(took.min()! < 16 * pace)
        view.close()
    }

    /// A board goes in every direction from its middle, and what lies left of it or above is read as well.
    @Test func whatLiesLeftOfABoardsMiddleIsRead() {
        let board = store.createBoard(title: "Board"), page = board.pages[0].id
        var far = box
        far.frame.origin = CGPoint(x: -6000, y: -5000)
        #expect(store.save([far], notebook: board.id, page: page))
        let view = open(board.id)
        #expect(view.visible.maxX < Board.middle.x)
        #expect(view.things.accessibilityElements?.count == 1)
        view.close()
    }
}
#endif
