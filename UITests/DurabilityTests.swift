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
        waitForStrokes(0, in: app)
        let canvas = element("canvas", in: app)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.45)))
        waitForStrokes(1, in: app)
    }

    /// How many pages the notebook on screen has. The page manager says it once all of them are
    /// chosen, "40 עמודים נבחרו"; the count over the page itself is there for two seconds only.
    @MainActor private func pageCount(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> Int {
        XCTAssertTrue(element("notebook.pages", in: app).waitForExistence(timeout: 10), "no notebook is open", file: file, line: line)
        if !element("strip.choose", in: app).exists { tap("notebook.pages", in: app, file: file, line: line) }
        tap("strip.choose", in: app, file: file, line: line)
        tap("manager.chooseAll", in: app, file: file, line: line)
        let chosen = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "נבחר")).firstMatch
        XCTAssertTrue(chosen.waitForExistence(timeout: 10), "the notebook has no pages", file: file, line: line)
        let count = Int(chosen.label.prefix(while: \.isNumber)) ?? 1 // "עמוד אחד נבחר"
        tap("manager.done", in: app, file: file, line: line)
        return count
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

    /// Slides are coming in, some every half second, and the app is killed in the middle. The next
    /// launch offers to go on, and then the notebook has every slide once. At that rate this many
    /// take over twenty seconds: a slow machine can need eleven from the app's opening to its end.
    @MainActor func testImportSurvivesAKill() {
        let slides = 1500
        let app = launch(["-uiTestImport", "\(slides)"])
        XCTAssertTrue(element("library.notebook", in: app).waitForExistence(timeout: 10), "the import did not start")
        Thread.sleep(forTimeInterval: 1)
        app.terminate()

        let again = launch()
        tap("library.notebook", in: again)
        XCTAssertTrue(element("canvas", in: again).waitForExistence(timeout: 10))
        XCTAssertLessThan(pageCount(in: again), slides, "the import had finished before the app was killed")
        tap("import.action", in: again) // "להמשיך את הייבוא"
        // The offer gives way to the line that counts the slides as they come in, and that line goes with the last.
        let coming = again.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'import.action' OR label BEGINSWITH %@", "מייבא עמודים")).firstMatch
        XCTAssertTrue(coming.waitForNonExistence(timeout: 120), "the slides are still coming in")
        XCTAssertEqual(pageCount(in: again), slides)

        // And it stays whole: nothing is offered and nothing is added at the launch after.
        again.terminate()
        let third = launch()
        tap("library.notebook", in: third)
        XCTAssertEqual(pageCount(in: third), slides)
        XCTAssertFalse(element("import.action", in: third).exists)
    }
}
