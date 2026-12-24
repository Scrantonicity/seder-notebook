import XCTest

/// The recordings of a notebook, from the notebook's own screen.
final class RecordingTests: XCTestCase {
    @MainActor private func launch(_ sample: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["SEDER_SAMPLE"] = sample
        app.launch()
        return app
    }

    @MainActor func testTheListOpens() {
        let app = launch("sound-list")
        XCTAssertTrue(app.buttons["recordings.choose"].waitForExistence(timeout: 15), "the list of recordings is not on the screen")
    }
}
