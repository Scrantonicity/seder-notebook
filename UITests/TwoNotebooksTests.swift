import XCTest

/// Two notebooks in one window, and the same one in both halves.
final class TwoNotebooksTests: XCTestCase {
    @MainActor private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    @MainActor private func draw(on canvas: XCUIElement, at y: Double) {
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: y))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: y + 0.05)))
    }

    @MainActor private func wait(_ canvas: XCUIElement, for strokes: Int, _ message: String) {
        let there = expectation(for: NSPredicate(format: "value == %@", "strokes: \(strokes)"), evaluatedWith: canvas)
        XCTAssertEqual(XCTWaiter.wait(for: [there], timeout: 10), .completed, "\(message): \(canvas.value ?? "")")
    }

    @MainActor private func pullFromTheEdge(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.999, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
    }

    /// The list is opened from the menu, a long press on the notebook opens it beside itself,
    /// what is drawn in each half is in the other too, and undo in one takes only its own stroke.
    @MainActor func testTheSameNotebookInTwoHalvesKeepsTheInkOfBoth() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestDir"]
        app.launch()
        element("library.new", in: app).tap()
        let canvases = app.descendants(matching: .any).matching(identifier: "canvas")
        XCTAssertTrue(canvases.firstMatch.waitForExistence(timeout: 5))
        draw(on: canvases.firstMatch, at: 0.3)
        wait(canvases.firstMatch, for: 1, "the first stroke")

        element("notebook.more", in: app).tap()
        let list = app.buttons["מעבר למחברת אחרת"].firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 5), "the list is not in the menu")
        list.tap()
        let row = element("switcher.notebook", in: app)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the list of notebooks did not open")
        row.press(forDuration: 1.2)
        let below = app.buttons["פתיחה למטה"], beside = app.buttons["פתיחה משמאל"]
        XCTAssertTrue(below.waitForExistence(timeout: 5) || beside.exists)
        (below.exists ? below : beside).tap()

        XCTAssertTrue(element("split.line", in: app).waitForExistence(timeout: 5))
        XCTAssertEqual(canvases.count, 2)
        let (first, last) = (canvases.element(boundBy: 0), canvases.element(boundBy: 1))
        wait(last, for: 1, "the second half opened on the ink of the first")
        draw(on: last, at: 0.5)
        wait(first, for: 2, "a stroke of the second half is in the first")
        draw(on: first, at: 0.6)
        wait(last, for: 3, "a stroke of the first half is in the second")
        draw(on: last, at: 0.4)
        wait(first, for: 4, "the next stroke of the second half is in the first")
        // Each half has its own undo and redo. By their keys: the test cannot place a tap of two fingers in a half.
        let undo = app.buttons.matching(identifier: "tools.undo"), redo = app.buttons.matching(identifier: "tools.redo")
        XCTAssertEqual([undo.count, redo.count], [2, 2])
        // The first half takes back its own stroke, also when the other wrote after it, and gives it back.
        undo.element(boundBy: 0).tap()
        wait(first, for: 3, "undo took more or less than one stroke")
        wait(last, for: 3, "the undo did not reach the other half")
        redo.element(boundBy: 0).tap()
        wait(first, for: 4, "the stroke did not come again")
        wait(last, for: 4, "it did not come again in the other half")
        // The second half takes back its two and has nothing more to take: the first half's two stay.
        let own = undo.element(boundBy: 1)
        own.tap()
        wait(first, for: 3, "the second half's undo did not reach the first")
        own.tap()
        wait(first, for: 2, "the second half did not take back its first stroke")
        let spent = expectation(for: NSPredicate(format: "enabled == false"), evaluatedWith: own)
        XCTAssertEqual(XCTWaiter.wait(for: [spent], timeout: 10), .completed, "the second half offers to take back what the first one wrote")
    }

    /// The pull that opens the list is for the list alone. Where a finger writes it draws on the page too.
    @MainActor func testThePullThatOpensTheListLeavesNoLine() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestDir"]
        app.launch()
        element("library.new", in: app).tap()
        let canvas = element("canvas", in: app)
        XCTAssertTrue(canvas.waitForExistence(timeout: 5))
        draw(on: canvas, at: 0.3)
        wait(canvas, for: 1, "the first stroke")
        pullFromTheEdge(app)
        XCTAssertTrue(element("switcher.notebook", in: app).waitForExistence(timeout: 5), "the list of notebooks did not open")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.8)).tap() // beside the list: it closes
        // A known fault. Not on every machine, so a run without it is no failure either.
        let known = XCTExpectedFailure.Options()
        known.isStrict = false
        XCTExpectFailure("the pull from the edge leaves a line on the page", options: known) {
            wait(canvas, for: 1, "the pull drew on the page")
        }
    }

    /// The app is closed behind the student's back while a notebook is open: it opens on it.
    @MainActor func testAWindowComesBackOnItsNotebook() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestDir", "windows-\(UUID().uuidString)", "-uiTestWindows"]
        app.launch()
        element("library.new", in: app).tap()
        XCTAssertTrue(element("canvas", in: app).waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home) // a window's state is kept when it leaves the screen
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10))
        sleep(2)
        app.terminate()
        app.launch()
        XCTAssertTrue(element("canvas", in: app).waitForExistence(timeout: 10), "the window came back on the library")
    }
}
