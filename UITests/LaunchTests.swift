import XCTest

/// How long the student waits. The numbers are recorded with the test run, not judged: a
/// simulator on a shared machine is not an iPad, and the target (a page to write on within a
/// second of the tap on the icon) is checked on a device.
final class LaunchTests: XCTestCase {
    private let folder = "launch-\(UUID().uuidString)"

    @MainActor private func notebookApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestDir", folder]
        return app
    }

    @MainActor private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    /// A library with one notebook in it, as a student's is from the second launch on.
    @MainActor private func makeANotebook() {
        continueAfterFailure = false
        let app = notebookApp()
        app.launch()
        XCTAssertTrue(element("library.new", in: app).waitForExistence(timeout: 10))
        element("library.new", in: app).tap()
        app.buttons["מחברת ריקה"].firstMatch.tap()
        element("newNotebook.create", in: app).tap()
        XCTAssertTrue(element("canvas", in: app).waitForExistence(timeout: 10))
        element("notebook.home", in: app).tap()
        XCTAssertTrue(element("library.notebook", in: app).waitForExistence(timeout: 10))
        app.terminate()
    }

    /// From the tap on the icon until the library answers a touch.
    @MainActor func testLaunchToTheLibrary() {
        makeANotebook()
        let app = notebookApp()
        measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)]) {
            app.launch()
        }
    }

    /// From the tap on the icon, through the tap on the notebook, until its page is there to
    /// write on. The time the test takes to find and tap the notebook is in the number.
    @MainActor func testLaunchToWritablePage() {
        makeANotebook()
        let app = notebookApp()
        measure(metrics: [XCTClockMetric()]) {
            app.launch()
            element("library.notebook", in: app).tap()
            XCTAssertTrue(element("canvas", in: app).waitForExistence(timeout: 10))
        }
    }
}
