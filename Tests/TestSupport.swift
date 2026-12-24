import Foundation
import PencilKit
@testable import SederNotebook

/// A fresh folder per test, so tests never share a store. Its name has a space, as the folder
/// the app keeps its notebooks under has on a device ("Application Support").
nonisolated func tempDirectory() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "Application Support \(UUID().uuidString)", directoryHint: .isDirectory)
}

/// A drawing with one pen stroke, from `origin` to `end` (200 across and 40 down when nil).
@MainActor func testInk(at origin: CGPoint = CGPoint(x: 100, y: 100), to end: CGPoint? = nil) -> PKDrawing {
    _ = macTestHostHasBundleID
    let points = [origin, end ?? CGPoint(x: origin.x + 200, y: origin.y + 40)].enumerated().map { i, p in
        PKStrokePoint(location: p, timeOffset: Double(i) / 10, size: CGSize(width: 3, height: 3),
                      opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
    }
    return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black),
                                        path: PKStrokePath(controlPoints: points, creationDate: .now))])
}

/// A level stroke, from one distance off the page's left side to another.
@MainActor func testInk(at left: CGFloat, to right: CGFloat) -> PKDrawing {
    testInk(at: CGPoint(x: left, y: 100), to: CGPoint(x: right, y: 100))
}

/// The tools of the bar, one of each of these kinds.
@MainActor func slots(_ kinds: ToolKind...) -> [ToolSlot] { kinds.map { ToolSlot($0) } }

/// How many times longer than on the machines of an iPad's own kind a piece of work may take here.
/// The limits in the tests are for those; the Intel ones that share the building are far slower,
/// and no iPad is one.
#if arch(x86_64)
nonisolated let pace = 3.0
#else
nonisolated let pace = 1.0
#endif
