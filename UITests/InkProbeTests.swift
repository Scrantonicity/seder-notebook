import XCTest

final class InkProbeTests: XCTestCase {
    @MainActor private func go(opening: Bool) {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestDir", "probe-\(UUID().uuidString)"] + (opening ? ["-uiTestOpening"] : [])
        app.launch()
        func tap(_ id: String) {
            let e = app.descendants(matching: .any)[id].firstMatch
            XCTAssertTrue(e.waitForExistence(timeout: 30), id)
            e.tap()
        }
        if opening { tap("opening.begin"); tap("opening.skip") } else { tap("library.new") }
        let canvas = app.descendants(matching: .any)["canvas"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 30))
        func write(_ y: Double) {
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: y))
                .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: y + 0.08)))
        }
        var lost = false
        for (n, y) in [(1, 0.3), (2, 0.42), (3, 0.54)] {
            write(y)
            let there = expectation(for: NSPredicate(format: "value == %@", "strokes: \(n)"), evaluatedWith: canvas)
            if XCTWaiter.wait(for: [there], timeout: 10) != .completed {
                lost = true
                print("PROBE after line \(n): \(canvas.value ?? "") :: \(canvas.label)")
            }
        }
        print("PROBE \(lost ? "LOST" : "ok") end: \(canvas.value ?? "") :: \(canvas.label)")
        if lost {
            tap("notebook.home"); tap("library.notebook")
            sleep(3)
            print("PROBE opened again: \(canvas.value ?? "")")
            XCTFail("a line was lost")
        }
    }

    @MainActor func testOpening() { go(opening: true) }
    @MainActor func testPlain() { go(opening: false) }
}
