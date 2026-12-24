import Foundation
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// What an audience sees on an outside screen.
@MainActor @Suite(.serialized)
struct ShowingTests {
    let store = NotebookStore(directory: .temporaryDirectory.appending(path: "showing-\(UUID().uuidString)"))
    let showing = Showing()
    let stage = AudienceView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))

    private func open(_ title: String) -> NotebookCanvasView {
        let view = NotebookCanvasView(store: store, notebookID: store.create(title: title).id)
        view.frame = CGRect(x: 0, y: 0, width: 820, height: 1000)
        view.layoutIfNeeded()
        return view
    }

    private func stroke() -> PKStroke {
        let points = (0..<20).map { step in
            PKStrokePoint(location: CGPoint(x: 100 + step * 5, y: 200), timeOffset: Double(step) / 100, size: CGSize(width: 4, height: 4),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
    }

    @Test func theAudienceSeesThePartOfThePageThatTheStudentSees() async throws {
        let view = open("כלכלה")
        defer { view.close() }
        showing.offer(view)
        #expect(view.audience == nil) // nobody to tell, so writing costs what it did
        showing.begin(on: stage)
        #expect(view.audience === stage)

        let seen = view.visible, zoom = stage.canvas.zoomScale
        #expect(stage.sheet.frame.width <= 1920.5 && stage.sheet.frame.height <= 1080.5)
        #expect(abs(stage.sheet.frame.height - 1080) < 0.5 || abs(stage.sheet.frame.width - 1920) < 0.5)
        #expect(abs(stage.canvas.contentOffset.x / zoom - seen.minX) < 0.5)
        #expect(abs(stage.canvas.contentOffset.y / zoom - seen.minY) < 0.5)
        #expect(abs(stage.canvas.bounds.width / zoom - seen.width) < 0.5)

        view.paper.drawing.strokes.append(stroke())
        try await Task.sleep(for: .milliseconds(400))
        #expect(stage.canvas.drawing.strokes.count == 1)
    }

    /// A second notebook is the student's own until they choose to show it.
    @Test func aSecondNotebookIsNotShownByItself() {
        let first = open("כלכלה"), second = open("הערות שלי")
        showing.offer(first)
        showing.begin(on: stage)
        showing.offer(second)
        #expect(showing.canvas === first)
        showing.show(second)
        #expect(showing.canvas === second)
        #expect(first.audience == nil)
        showing.closed(second)
        #expect(showing.canvas === first)
        showing.closed(first)
        #expect(showing.canvas == nil)
        #expect(stage.sheet.isHidden)
        #expect(stage.canvas.drawing.strokes.isEmpty)
        first.close()
        second.close()
    }

    @Test func anOutsideScreenThatWentLeavesNothingBehind() {
        let view = open("כלכלה")
        defer { view.close() }
        showing.offer(view)
        showing.begin(on: stage)
        showing.end()
        #expect(view.audience == nil)
        #expect(!showing.isConnected)
    }
}
