import XCTest

/// A notebook's page: what floats over it, and the focus that puts all of it away.
/// The app starts on a new, empty folder (`-uiTestDir`).
final class PageViewTests: XCTestCase {
    @MainActor private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    /// A new notebook, open on its first page.
    @MainActor private func openNotebook() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestDir"]
        app.launch()
        element("library.new", in: app).tap()
        XCTAssertTrue(element("canvas", in: app).waitForExistence(timeout: 5))
        return app
    }

    @MainActor func testFocusModeHidesAndRestoresChrome() {
        let app = openNotebook()
        // Over the page: the way back, the tools, undo and redo, the key for more and the pages.
        for key in ["notebook.home", "tools.ballPen", "tools.page", "tools.undo", "tools.redo", "notebook.more", "notebook.pages"] {
            XCTAssertTrue(element(key, in: app).waitForExistence(timeout: 5), "\(key) is not over the page")
        }
        XCTAssertFalse(element("notebook.focusChip", in: app).exists)

        // Four fingers tap the page: only the page is left, and one key to bring the rest back.
        element("canvas", in: app).tap(withNumberOfTaps: 1, numberOfTouches: 4)
        XCTAssertTrue(element("notebook.focusChip", in: app).waitForExistence(timeout: 5))
        XCTAssertFalse(element("notebook.home", in: app).exists)
        XCTAssertFalse(element("notebook.pages", in: app).exists)
        XCTAssertEqual(element("canvas", in: app).value as? String, "strokes: 0", "the tap left ink on the page")

        element("notebook.focusChip", in: app).tap()
        XCTAssertTrue(element("notebook.home", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(element("notebook.pages", in: app).exists)
        XCTAssertFalse(element("notebook.focusChip", in: app).exists)
    }

    @MainActor func testTheWayHomeLeadsBackToTheLibrary() {
        let app = openNotebook()
        element("notebook.home", in: app).tap()
        XCTAssertTrue(element("library.notebook", in: app).waitForExistence(timeout: 5))
    }
}
