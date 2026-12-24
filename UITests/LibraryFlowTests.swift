import XCTest

/// The ways through the library and a notebook's pages, driven as a student would.
/// The app starts on a new, empty folder (`-uiTestDir`), lets a finger draw, and tells the
/// number of strokes on its canvas.
final class LibraryFlowTests: XCTestCase {
    @MainActor private func launch(_ settings: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = settings + ["-uiTestDir"] // last: what follows it would name its folder
        app.launch()
        return app
    }

    @MainActor private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    @MainActor private func tap(_ id: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(id, in: app)
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(id) is not on screen", file: file, line: line)
        target.tap()
    }

    @MainActor private func waitFor(_ id: String, value: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(id, in: app)
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(id) is not on screen", file: file, line: line)
        let reached = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: target)
        XCTAssertEqual(XCTWaiter.wait(for: [reached], timeout: 5), .completed,
                       "\(id) says \(String(describing: target.value)), not \(value)", file: file, line: line)
    }

    /// From the empty library: "חדש" makes a notebook and opens it.
    @MainActor private func createNotebook(in app: XCUIApplication) {
        tap("library.new", in: app)
        XCTAssertTrue(element("canvas", in: app).waitForExistence(timeout: 5))
    }

    /// What stands behind the key for more, by its name.
    @MainActor private func more(_ name: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        tap("notebook.more", in: app)
        let row = app.buttons[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "\(name) is not behind the key for more", file: file, line: line)
        row.tap()
    }

    /// The page strip, then "בחירה": every page with its number and its paper.
    @MainActor private func openManager(in app: XCUIApplication) {
        if !element("strip.choose", in: app).exists { tap("notebook.pages", in: app) }
        tap("strip.choose", in: app)
    }

    /// A row of the side bar; in a narrow window the side bar is opened first.
    @MainActor private func openSideBar(_ row: String, in app: XCUIApplication) {
        if !element("sideBar.\(row)", in: app).exists { tap("library.sideBar", in: app) }
        tap("sideBar.\(row)", in: app)
    }

    @MainActor func testCreateWriteAddPageTrashRestore() {
        let app = launch()
        createNotebook(in: app)

        // One line with a finger is one stroke.
        let canvas = element("canvas", in: app)
        waitFor("canvas", value: "strokes: 0", in: app)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.45)))
        waitFor("canvas", value: "strokes: 1", in: app)

        // A second page, seen in the strip.
        more("עמוד חדש", in: app)
        tap("notebook.pages", in: app)
        XCTAssertTrue(element("strip.page.2", in: app).waitForExistence(timeout: 5))

        // To the trash through the page manager.
        openManager(in: app)
        tap("manager.page.2", in: app)
        tap("manager.trash", in: app)
        tap("manager.done", in: app)
        XCTAssertFalse(element("strip.page.2", in: app).waitForExistence(timeout: 2))

        // Back in the library the trash holds it; "שחזור" puts it back.
        tap("notebook.home", in: app) // the way back, at the top corner
        openSideBar("settings", in: app)
        for _ in 0..<6 where !element("settings.trash", in: app).isHittable { app.swipeUp() }
        tap("settings.trash", in: app)
        tap("trash.restore", in: app)
        XCTAssertFalse(element("trash.restore", in: app).waitForExistence(timeout: 2))
        openSideBar("all", in: app)
        tap("library.notebook", in: app)
        tap("notebook.pages", in: app)
        XCTAssertTrue(element("strip.page.2", in: app).waitForExistence(timeout: 5))
        waitFor("canvas", value: "strokes: 1", in: app)
    }

    /// Apple's tray floats over every screen. While the page manager is open it is put away, or
    /// it would lie on the keys at the bottom.
    @MainActor func testApplesTrayLeavesThePageManagersKeysFree() {
        let app = launch("-input.systemTools", "YES")
        createNotebook(in: app)
        more("עמוד חדש", in: app)
        openManager(in: app)
        tap("manager.page.2", in: app)
        tap("manager.trash", in: app)
        XCTAssertFalse(element("manager.page.2", in: app).waitForExistence(timeout: 2))
    }

    @MainActor func testReorderInPageManager() {
        let app = launch()
        createNotebook(in: app)
        more("עמוד חדש", in: app)
        more("עמוד חדש", in: app)

        // The third page, which is the one on screen, gets squared paper to tell it by.
        more("נייר", in: app)
        tap("paper.grid", in: app)
        app.otherElements["PopoverDismissRegion"].firstMatch.tap()

        openManager(in: app)
        waitFor("manager.page.3", value: "משבצות", in: app)
        waitFor("manager.page.1", value: "שורות", in: app)

        // Dragged onto the first page, it takes its place and the others move on. Held there for as
        // long as a slow machine needs to show where the page will land: a hand lets go when it sees that.
        element("manager.page.3", in: app).press(forDuration: 1, thenDragTo: element("manager.page.1", in: app),
                                               withVelocity: .slow, thenHoldForDuration: 3)
        waitFor("manager.page.1", value: "משבצות", in: app)
        waitFor("manager.page.2", value: "שורות", in: app)
        waitFor("manager.page.3", value: "שורות", in: app)

        // One step back.
        tap("manager.undo", in: app)
        waitFor("manager.page.3", value: "משבצות", in: app)
        waitFor("manager.page.1", value: "שורות", in: app)
    }

    @MainActor func testPaperForThisPageOnly() {
        let app = launch()
        createNotebook(in: app)
        more("עמוד חדש", in: app) // the new page is the one on screen

        more("נייר", in: app)
        tap("paper.dotted", in: app)
        app.otherElements["PopoverDismissRegion"].firstMatch.tap()

        openManager(in: app)
        waitFor("manager.page.2", value: "נקודות", in: app)
        waitFor("manager.page.1", value: "שורות", in: app) // the other page stays as it was
        tap("manager.done", in: app)

        // "החל על כל הדפים" is the way to change them all.
        more("נייר", in: app)
        tap("paper.allPages", in: app)
        app.otherElements["PopoverDismissRegion"].firstMatch.tap()
        openManager(in: app)
        waitFor("manager.page.1", value: "נקודות", in: app)
    }
}
