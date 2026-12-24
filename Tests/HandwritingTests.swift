import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

struct HandwritingTests {
    private func piece(_ words: String, _ x: CGFloat, _ y: CGFloat, sure: Float = 1) -> Handwriting.Piece {
        Handwriting.Piece(words: words, frame: CGRect(x: x, y: y, width: 0.2, height: 0.05), sure: sure)
    }

    @Test func piecesAreReadLineUnderLineFromTheLeft() {
        let read = Handwriting.reading(of: [piece("curve", 0.6, 0.31), piece("demand", 0.3, 0.3), piece("and", 0.1, 0.5), piece("The", 0.1, 0.29)])
        #expect(read == Handwriting.Reading(words: "The demand curve\nand", isSure: true))
    }

    @Test func aGuessIsSaid() {
        #expect(!Handwriting.reading(of: [piece("clear", 0.1, 0.1), piece("maybe", 0.1, 0.3, sure: 0.3)]).isSure)
        #expect(Handwriting.reading(of: []) == Handwriting.Reading())
    }
}

#if canImport(UIKit)
import PencilKit
import UIKit

/// Handwriting that is read and becomes typed: on the real canvas, with its real history.
@MainActor
struct HandwritingOnThePageTests {
    let store = NotebookStore(directory: tempDirectory())
    let page: UUID
    let notebook: UUID
    let manager = UndoManager()
    let view: NotebookCanvasView
    let canvas: PKCanvasView
    let handle = CanvasHandle()

    init() throws {
        let made = store.create(title: "כלכלה")
        (notebook, page) = (made.id, made.pages[0].id)
        store.save(PKDrawing(strokes: Launch.writing("HELLO", at: CGPoint(x: 100, y: 200)) + Launch.writing("LET", at: CGPoint(x: 100, y: 500))), notebook: notebook, page: page)
        let name = "handwriting-\(UUID().uuidString)"
        let settings = try #require(UserDefaults(suiteName: name))
        settings.removePersistentDomain(forName: name)
        view = NotebookCanvasView(store: store, notebookID: notebook, settings: settings)
        canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first)
        view.history = { [manager] _ in manager }
        view.handle = handle
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
    }

    @Test func aPartOfThePageIsMarkedAndOnlyItIsTaken() throws {
        let ink = try #require(view.things.writing())
        #expect(ink.page == page && ink.strokes.count == 13)
        let upper = ink.strokes(in: CGRect(x: 0, y: 0, width: 1, height: 0.5))
        #expect(upper.count == 8)
        #expect(ink.strokes(in: nil).count == 13 && ink.strokes(in: CGRect(x: 0, y: 0.45, width: 1, height: 0.1)).isEmpty)
        #expect(HandwritingSheet.part(from: CGPoint(x: 90, y: -20), to: CGPoint(x: 10, y: 50), of: CGSize(width: 100, height: 100)) == CGRect(x: 0.1, y: 0, width: 0.8, height: 0.5))
    }

    @Test func typedLettersTakeThePlaceOfTheWritingInOneStep() async throws {
        let ink = try #require(view.things.writing()), before = canvas.drawing.strokes.count
        let upper = ink.strokes(in: CGRect(x: 0, y: 0, width: 1, height: 0.5))
        view.things.put(TextBody(string: "HELLO"), for: upper, on: page)
        let made = try #require(store.elements(notebook: notebook, page: page).first)
        #expect(made.text?.string == "HELLO" && canvas.drawing.strokes.count == before - upper.count)
        #expect(abs(made.frame.minX - 98) < 6 && abs(made.frame.minY - 198) < 6)
        try await Task.sleep(for: .milliseconds(30))

        manager.undo()
        #expect(store.elements(notebook: notebook, page: page).isEmpty && canvas.drawing.strokes.count == before)
        #expect(canvas.drawing.strokes.map(\.path.creationDate) == ink.strokes.map(\.path.creationDate))
        #expect(!manager.canUndo)
        manager.redo()
        #expect(store.elements(notebook: notebook, page: page) == [made] && canvas.drawing.strokes.count == before - upper.count)
    }

    @Test func writingThatChangedMeanwhileStays() throws {
        let ink = try #require(view.things.writing())
        canvas.drawing = PKDrawing(strokes: canvas.drawing.strokes.dropLast())
        view.things.put(TextBody(string: "HELLO LET"), for: ink.strokes, on: page)
        #expect(canvas.drawing.strokes.count == 12)
        #expect(store.elements(notebook: notebook, page: page).count == 1)
    }

    /// The simulator has no reader of its own on every machine.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SIMULATOR_UDID"] == nil))
    func theSystemReadsEnglish() async throws {
        let ink = try #require(view.things.writing())
        let picture = ink.picture(of: ink.strokes, onWhite: true)
        leave(picture, as: "handwriting-read")
        let read = await Handwriting.read(try #require(picture.cgImage), prose: true)
        #expect(read.words.uppercased() == "HELLO\nLET")
    }
}
#endif
