import XCTest
import UIKit

/// What PencilKit shows under the hand is what stays on the page when the hand lifts, in every ink that
/// it writes itself. The line is its own, made by a touch, and what is looked at is the screen.
final class LiftTests: XCTestCase {
    /// The screen, again and again, on a thread of its own: the test waits while its finger is down.
    private final class Film: @unchecked Sendable {
        private let lock = NSLock()
        private var (frames, runs): ([(at: Date, picture: Data)], Bool) = ([], true)

        func start() {
            Thread.detachNewThread { [self] in
                while lock.withLock({ runs }) {
                    autoreleasepool {
                        let at = Date()
                        // By name: the compiler has the screen on the main thread, which is the one that waits.
                        let screen = (NSClassFromString("XCUIScreen") as? NSObject.Type)?.perform(NSSelectorFromString("mainScreen"))?.takeUnretainedValue() as? NSObject
                        let shot = screen?.perform(NSSelectorFromString("screenshot"))?.takeUnretainedValue() as? NSObject
                        if let picture = shot?.value(forKey: "PNGRepresentation") as? Data { lock.withLock { frames.append((at, picture)) } }
                    }
                }
            }
        }

        func stop() -> [(at: Date, picture: Data)] { lock.withLock { runs = false; return frames } }
    }

    /// The ink in a part of a picture, in its pixels: how far it goes from the left, how thick it is on
    /// the first half of the way, and how dark.
    private struct Ink {
        var long = 0, thick = 0.0, dark = 0.0

        init?(_ png: Data, in part: CGRect) {
            guard let whole = UIImage(data: png)?.cgImage, let cut = whole.cropping(to: part) else { return nil }
            let (w, h) = (cut.width, cut.height)
            var pixels = [UInt8](repeating: 0, count: w * h * 4)
            CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(cut, in: CGRect(x: 0, y: 0, width: w, height: h))
            // The paper is what most of it is.
            func value(_ x: Int, _ y: Int) -> Double { let i = (y * w + x) * 4; return Double(pixels[i]) + Double(pixels[i + 1]) + Double(pixels[i + 2]) }
            let paper = value(0, 0)
            var columns = [Double](repeating: 0, count: w)
            for x in 0..<w { for y in 0..<h { let ink = max(0, paper - value(x, y)); dark = max(dark, ink); columns[x] += ink } }
            guard dark > 30 else { return }
            let inked = columns.indices.filter { columns[$0] > dark / 2 }
            long = (inked.last ?? 0) - (inked.first ?? 0)
            let first = (inked.first ?? 0) + 40, half = min(w, first + long / 2)
            if half > first { thick = columns[first..<half].reduce(0, +) / dark / Double(half - first) }
        }
    }

    // The paper's own line is 100 dark and any of these inks is over 200: a page with nothing on it is no line.

    /// The line that stays is what the last picture shows, whatever was seen before it. Nil when that is no line.
    private static func stayed(_ looks: [(Double, Ink)]) -> Ink? { looks.last.flatMap { $0.1.dark > 200 ? $0.1 : nil } }

    /// The same line under the finger, which rests at the end for four seconds: the line is all there, and it has not lifted.
    private static func under(_ looks: [(Double, Ink)], _ whole: Ink) -> Ink? {
        looks.last { $0.0 < -1.5 && $0.1.dark > 200 && $0.1.long > whole.long * 9 / 10 }?.1
    }

    /// As the app keeps its choices: a value in JSON, given at the launch as the bytes it is.
    private func kept(_ key: String, _ value: Any) throws -> [String] {
        let bytes = try JSONSerialization.data(withJSONObject: ["value": value])
        return ["-\(key)", "<" + bytes.map { String(format: "%02x", $0) }.joined() + ">"]
    }

    @MainActor private func look(_ tool: String, _ style: [String: Any] = [:]) throws {
        continueAfterFailure = false
        let app = XCUIApplication(), bar = ["ballPen", "fountainPen", "calligraphy", "pencil", "highlighter"]
        app.launchArguments = try ["-uiTestDir"] + kept("tools.bar", bar) + kept("tools.hold", ["on": false]) + kept("tools.styles", [tool: style])
        app.launch()
        app.descendants(matching: .any)["library.new"].firstMatch.tap()
        let canvas = app.descendants(matching: .any)["canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        for name in bar.filter({ $0 != tool }).prefix(1) + [tool] { app.descendants(matching: .any)["tools.\(name)"].firstMatch.tap() }
        sleep(2)
        func at(_ x: Double, _ y: Double) -> XCUICoordinate { canvas.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        let (from, to) = (at(0.3, 0.42).screenPoint, at(0.7, 0.45).screenPoint)
        let film = Film()
        film.start()
        at(0.3, 0.42).press(forDuration: 0.05, thenDragTo: at(0.7, 0.45), withVelocity: 250, thenHoldForDuration: 4)
        let lifted = Date()
        sleep(8) // a slow machine shows the line seconds after the finger
        let frames = film.stop(), scale = UIScreen.main.scale
        let part = CGRect(x: from.x - 20, y: from.y - 30, width: to.x - from.x + 40, height: to.y - from.y + 60).applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        let looks = frames.compactMap { frame in Ink(frame.picture, in: part).map { (frame.at.timeIntervalSince(lifted), $0) } }
        let words = looks.map { String(format: "%.2f s: %d long, %.2f thick, %.0f dark", $0, $1.long, $1.thick, $1.dark) }
        print("MEASURE lift, \(tool) \(style), scale \(scale):\n" + words.joined(separator: "\n"))
        let note = XCTAttachment(string: words.joined(separator: "\n"))
        (note.name, note.lifetime) = ("\(tool) \(style)", .keepAlways)
        add(note)
        for (name, frame) in [("under the finger", frames.last { $0.at.timeIntervalSince(lifted) < -1.5 }), ("after it", frames.last)] {
            guard let frame, let picture = UIImage(data: frame.picture) else { continue }
            let kept = XCTAttachment(image: picture)
            (kept.name, kept.lifetime) = ("\(tool) \(name)", .keepAlways)
            add(kept)
        }
        let last = try XCTUnwrap(frames.last)
        XCTAssertNotNil(Ink(last.picture, in: part), "the last picture cannot be read")
        XCTAssertGreaterThan(last.at.timeIntervalSince(lifted), 3, "no picture of the page after the finger")
        let whole = try XCTUnwrap(Self.stayed(looks), "the line is not on the page at the end")
        let before = try XCTUnwrap(Self.under(looks, whole), "no picture of the whole line under the finger")
        XCTAssertGreaterThan(whole.long, 100)
        XCTAssertEqual(before.thick, whole.thick, accuracy: max(1, 0.1 * whole.thick), "the line changed when the finger lifted")
        XCTAssertEqual(before.dark, whole.dark, accuracy: 40, "its colour changed when the finger lifted")
    }

    @MainActor func testTheFountainPen() throws { try look("fountainPen") }
    @MainActor func testTheCalligraphyPen() throws { try look("calligraphy") }
    @MainActor func testThePencil() throws { try look("pencil") }
    @MainActor func testTheHighlighter() throws { try look("highlighter") }
}
