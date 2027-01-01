import XCTest

/// The screens with the iPad on its side, as it lies on a desk. A test can turn the iPad, which
/// the script that takes the pictures of a pull request cannot. Each screen is kept as a picture.
final class SidewaysTests: XCTestCase {
    @MainActor func testTheScreensWithTheIPadOnItsSide() {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for screen in ["library", "list", "notebook", "strip", "manager", "tools-top", "tools-ballPen", "tools-half", "settings", "export", "import",
                       "things", "things-picture", "things-text", "find", "contents", "one-page", "paper", "new",
                       "sound-player", "sound-list", "sound-words", "window", "window-half", "platform-course", "platform-home"] {
            let app = XCUIApplication()
            app.launchEnvironment["SEDER_SAMPLE"] = screen
            if screen.hasPrefix("platform") { app.launchEnvironment["SEDER_FAILED"] = "files" }
            app.launch()
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10), screen)
            sleep(4) // the sample opens its notebook and its sheet by itself
            XCTAssertGreaterThan(window.frame.width, window.frame.height, "\(screen) is not on its side")
            let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            picture.name = "sideways-\(screen)"
            picture.lifetime = .keepAlways
            add(picture)
            app.terminate()
        }
    }
}
