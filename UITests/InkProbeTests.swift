import XCTest

final class InkProbeTests: XCTestCase {
    /// The first line after a launch, many times.
    @MainActor private func go(_ way: String) {
        continueAfterFailure = true
        var late = 0
        for round in 1...35 {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTestDir", "probe-\(UUID().uuidString)"] + (way == "opening" ? ["-uiTestOpening"] : way == "bare" ? ["-bareCanvas"] : [])
            app.launch()
            func tap(_ id: String) {
                let e = app.descendants(matching: .any)[id].firstMatch
                XCTAssertTrue(e.waitForExistence(timeout: 30), id)
                e.tap()
            }
            if way == "opening" { tap("opening.begin"); tap("opening.skip") }
            if way == "plain" { tap("library.new") }
            let canvas = app.descendants(matching: .any).matching(identifier: "canvas").firstMatch
            XCTAssertTrue(canvas.waitForExistence(timeout: 30))
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
                .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.38)))
            let there = expectation(for: NSPredicate(format: "value == %@", "strokes: 1"), evaluatedWith: canvas)
            if XCTWaiter.wait(for: [there], timeout: 5) == .completed {
                print("PROBE \(way) \(round) ok end: \(canvas.value ?? "") :: \(canvas.label)")
            } else {
                late += 1
                print("PROBE \(way) \(round) LATE after 5: \(canvas.value ?? "") :: \(canvas.label)")
                sleep(35)
                print("PROBE \(way) \(round) LATE after 40: \(canvas.value ?? "") :: \(canvas.label)")
            }
        }
        print("PROBE \(way) late \(late) of 35")
    }

    @MainActor func testOpening() { go("opening") }
    @MainActor func testPlain() { go("plain") }
    @MainActor func testBare() { go("bare") }
}
