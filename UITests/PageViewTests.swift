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

    /// A page that was made larger says how much, and a touch on that makes it as wide as the screen again.
    @MainActor func testTheSizeOfThePageLeadsBackToTheWidth() {
        let app = openNotebook()
        let canvas = element("canvas", in: app), size = element("counter.size", in: app)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4))
            .press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.45)))
        XCTAssertFalse(size.exists, "a size was said of a page as wide as the screen")
        for _ in 0..<3 where !size.exists {
            canvas.pinch(withScale: 1.6, velocity: 1)
            _ = size.waitForExistence(timeout: 2)
        }
        XCTAssertTrue(size.label.contains("%"), "the size is not said: \(size.label)")
        let picture = XCTAttachment(screenshot: app.screenshot())
        (picture.name, picture.lifetime) = ("page-size", .keepAlways)
        add(picture)
        size.tap()
        XCTAssertTrue(size.waitForNonExistence(timeout: 5), "the page stayed larger")
        XCTAssertEqual(canvas.value as? String, "strokes: 1", "the pinch or the key left ink on the page")
    }

    @MainActor func testTheWayHomeLeadsBackToTheLibrary() {
        let app = openNotebook()
        element("notebook.home", in: app).tap()
        XCTAssertTrue(element("library.notebook", in: app).waitForExistence(timeout: 5))
    }
}
