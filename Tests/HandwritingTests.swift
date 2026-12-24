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
        store.save(PKDrawing(strokes: Self.word("HELLO", at: CGPoint(x: 100, y: 200)) + Self.word("LET", at: CGPoint(x: 100, y: 500))), notebook: notebook, page: page)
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

    /// Letters of straight lines, each stroke of them a stroke of the pen.
    private static func word(_ letters: String, at start: CGPoint) -> [PKStroke] {
        let shapes: [Character: [[(CGFloat, CGFloat)]]] = [
            "H": [[(0, 0), (0, 1)], [(0.6, 0), (0.6, 1)], [(0, 0.5), (0.6, 0.5)]],
            "E": [[(0.6, 0), (0, 0), (0, 1), (0.6, 1)], [(0, 0.5), (0.5, 0.5)]],
            "L": [[(0, 0), (0, 1), (0.6, 1)]],
            "T": [[(0, 0), (0.7, 0)], [(0.35, 0), (0.35, 1)]],
            "O": [(0...24).map { (0.35 + 0.35 * cos(CGFloat($0) / 12 * .pi), 0.5 + 0.5 * sin(CGFloat($0) / 12 * .pi)) }],
        ]
        var strokes: [PKStroke] = []
        for (i, letter) in letters.enumerated() {
            for (j, line) in (shapes[letter] ?? []).enumerated() {
                let corners = line.map { CGPoint(x: start.x + (CGFloat(i) + $0.0) * 50, y: start.y + $0.1 * 50) }
                // Each side in many points: a path through its corners alone would round them.
                let points = zip(corners, corners.dropFirst()).flatMap { a, b in
                    (0...8).map { CGPoint(x: a.x + (b.x - a.x) * CGFloat($0) / 8, y: a.y + (b.y - a.y) * CGFloat($0) / 8) }
                }
                let path = points.enumerated().map {
                    PKStrokePoint(location: $1, timeOffset: Double($0) / 60, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
                }
                strokes.append(PKStroke(ink: PKInk(.pen, color: .blue), path: PKStrokePath(controlPoints: path, creationDate: Date(timeIntervalSince1970: Double(start.y) + Double(i * 10 + j)))))
            }
        }
        return strokes
    }

    @Test func aPartOfThePageIsMarkedAndOnlyItIsTaken() throws {
        let ink = try #require(view.things.writing())
        #expect(ink.page == page && ink.strokes.count == 14)
        let upper = ink.strokes(in: CGRect(x: 0, y: 0, width: 1, height: 0.5))
        #expect(upper.count == 10)
        #expect(ink.strokes(in: nil).count == 14 && ink.strokes(in: CGRect(x: 0, y: 0.45, width: 1, height: 0.1)).isEmpty)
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
        #expect(canvas.drawing.strokes.count == 13)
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
