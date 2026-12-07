import Foundation
import PencilKit

/// A fresh folder per test, so tests never share a store.
func tempDirectory() -> URL {
    FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
}

/// A drawing with one pen stroke, starting at `origin`.
@MainActor func testInk(at origin: CGPoint = CGPoint(x: 100, y: 100)) -> PKDrawing {
    _ = macTestHostHasBundleID
    let points = [origin, CGPoint(x: origin.x + 200, y: origin.y + 40)].enumerated().map { i, p in
        PKStrokePoint(location: p, timeOffset: Double(i) / 10, size: CGSize(width: 3, height: 3),
                      opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
    }
    return PKDrawing(strokes: [PKStroke(ink: PKInk(.pen, color: .black),
                                        path: PKStrokePath(controlPoints: points, creationDate: .now))])
}
