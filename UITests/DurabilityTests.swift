import XCTest

/// What the student wrote is there after the app was killed, whatever it was doing. Each test
/// keeps one folder of notebooks across its launches (`-uiTestDir <name>`).
final class DurabilityTests: XCTestCase {
    private let folder = "durability-\(UUID().uuidString)"

    @MainActor private func launch(_ more: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestDir", folder] + more
        app.launch()
        return app
    }

    @MainActor private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    @MainActor private func tap(_ id: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(id, in: app)
        XCTAssertTrue(target.waitForExistence(timeout: 10), "\(id) is not on screen", file: file, line: line)
        target.tap()
    }

    @MainActor private func waitForStrokes(_ count: Int, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let canvas = element("canvas", in: app)
        XCTAssertTrue(canvas.waitForExistence(timeout: 10), "no page to write on", file: file, line: line)
        let reached = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "strokes: \(count)"), object: canvas)
        XCTAssertEqual(XCTWaiter.wait(for: [reached], timeout: 10), .completed,
                       "the page says \(String(describing: canvas.value)), not \(count) strokes", file: file, line: line)
    }

    /// A new notebook with one line drawn in it by a finger.
    @MainActor private func writeALine(in app: XCUIApplication) {
        tap("library.new", in: app)
        app.buttons["מחברת ריקה"].firstMatch.tap()
        tap("newNotebook.create", in: app)
        waitForStrokes(0, in: app)
        let canvas = element("canvas", in: app)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.45)))
        waitForStrokes(1, in: app)
    }

    /// The notebook's bar saying that the notebook has this many pages ("עמוד 1 מתוך 40"). The
    /// line that counts slides as they come in says "מתוך" too, and is not this.
    @MainActor private func pageCount(_ pages: Int, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ AND label ENDSWITH %@", "עמוד", "מתוך \(pages)")).firstMatch
    }

    /// Killed a little over a second after the finger lifts, with the notebook still open.
    @MainActor func testInkSurvivesAKillMidWrite() {
        let app = launch()
        writeALine(in: app)
        Thread.sleep(forTimeInterval: 1.2)
        app.terminate()

        let again = launch()
        tap("library.notebook", in: again)
        waitForStrokes(1, in: again)
    }

    /// The student goes to the home screen at once, and the app is killed there.
    @MainActor func testInkSurvivesLeavingTheAppAtOnce() {
        let app = launch()
        writeALine(in: app)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 0.5)
        app.terminate()

        let again = launch()
        tap("library.notebook", in: again)
        waitForStrokes(1, in: again)
    }

    /// Forty slides are coming in, a few every half second, and the app is killed a second or
    /// two in. The next launch offers to go on, and then the notebook has every slide once.
    @MainActor func testImportSurvivesAKill() {
        let app = launch(["-uiTestImport", "40"])
        XCTAssertTrue(element("library.notebook", in: app).waitForExistence(timeout: 10), "the import did not start")
        Thread.sleep(forTimeInterval: 1)
        app.terminate()

        let again = launch()
        tap("library.notebook", in: again)
        XCTAssertTrue(element("canvas", in: again).waitForExistence(timeout: 10))
        XCTAssertFalse(pageCount(40, in: again).exists, "the import had finished before the app was killed")
        tap("import.action", in: again) // "להמשיך את הייבוא"
        XCTAssertTrue(pageCount(40, in: again).waitForExistence(timeout: 30), "the notebook does not have 40 pages")

        // And it stays whole: nothing is offered and nothing is added at the launch after.
        again.terminate()
        let third = launch()
        tap("library.notebook", in: third)
        XCTAssertTrue(pageCount(40, in: third).waitForExistence(timeout: 10))
        XCTAssertFalse(element("import.action", in: third).exists)
    }
}
