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

    /// The list is drawn in from the edge, a long press on the notebook opens it beside itself,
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

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.999, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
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
        // Undo in the first half takes back its own stroke, also when the other wrote after it, and the
        // other's stay. By its buttons: a test cannot tap a scrolled canvas with two fingers, the page is in the way.
        app.buttons.matching(identifier: "tools.undo").element(boundBy: 0).tap()
        wait(first, for: 3, "undo took more or less than one stroke")
        wait(last, for: 3, "the undo did not reach the other half")
        app.buttons.matching(identifier: "tools.redo").element(boundBy: 0).tap()
        wait(first, for: 4, "the stroke did not come again")
        wait(last, for: 4, "it did not come again in the other half")
    }

    /// A notebook that went to the trash from the library is not among the tabs of the next one that opens.
    @MainActor func testANotebookInTheTrashHasNoTab() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestDir", "-view.tabs", "YES"]
        app.launch()
        let tabs = app.descendants(matching: .any).matching(identifier: "tabs.notebook")
        for _ in 0..<3 {
            XCTAssertTrue(element("library.new", in: app).waitForExistence(timeout: 10))
            element("library.new", in: app).tap()
            XCTAssertTrue(element("canvas", in: app).waitForExistence(timeout: 10))
            draw(on: element("canvas", in: app), at: 0.3)
            wait(element("canvas", in: app), for: 1, "the stroke")
            if tabs.count < 3 { element("notebook.home", in: app).tap() }
        }
        XCTAssertEqual(tabs.count, 3)
        element("notebook.home", in: app).tap()

        let card = app.buttons["library.notebook"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.press(forDuration: 1.2)
        let trash = app.buttons["העברה לסל"].firstMatch
        XCTAssertTrue(trash.waitForExistence(timeout: 5), "the menu of the notebook did not open")
        trash.tap()
        let gone = expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: app.buttons.matching(identifier: "library.notebook"))
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 10), .completed, "the notebook did not go")
        card.tap()
        XCTAssertTrue(element("canvas", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(tabs.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(tabs.count, 2, "the notebook in the trash still has its tab")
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
