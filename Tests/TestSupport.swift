import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// Whether the tests run in the app, as on an iPad, and not as the bare program of
/// `ci/catalyst-check.sh`: there PDFKit stops the program when it is asked for a word.
nonisolated let isInTheApp = Bundle.main.bundleIdentifier == "study.seder.notebook"

/// A fresh folder per test, so tests never share a store. Its name has a space, as the folder
/// the app keeps its notebooks under has on a device ("Application Support").
nonisolated func tempDirectory() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "Application Support \(UUID().uuidString)", directoryHint: .isDirectory)
}

/// From here a file is there and does not open, as on an iPad that was turned on and not unlocked yet.
nonisolated func doesNotOpen(_ url: URL) throws { try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path(percentEncoded: false)) }
nonisolated func opensAgain(_ url: URL) throws { try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path(percentEncoded: false)) }

/// Waits until it is so, at most ten seconds, or half a minute: a machine that runs every test at once is slow.
@MainActor func until(_ done: () -> Bool, at place: SourceLocation = #_sourceLocation) async throws {
    // By the clock: what is asked may itself take a second on a slow machine.
    let end = ContinuousClock.now + .seconds(pace > 1 ? 60 : 10)
    while !done() {
        try #require(ContinuousClock.now < end, sourceLocation: place)
        try await Task.sleep(for: .milliseconds(10))
    }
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

#if canImport(UIKit)
/// The text that is being typed on the page: it stands in the view that shows it as large as the page is.
@MainActor func typed(in things: ElementLayer) -> ElementTextView? {
    things.subviews.flatMap(\.subviews).compactMap { $0 as? ElementTextView }.first
}
#endif

/// The tools of the bar, one of each of these kinds.
@MainActor func slots(_ kinds: ToolKind...) -> [ToolSlot] { kinds.map { ToolSlot($0) } }

/// How many times longer than on the machines of an iPad's own kind a piece of work may take here.
/// The limits in the tests are for those, and are held on them. The Intel ones that share the
/// building run every test at once on two cores, and say nothing of an iPad: there the limits
/// only stop what never ends.
#if arch(x86_64)
nonisolated let pace = 50.0
#else
nonisolated let pace = 1.0
#endif
