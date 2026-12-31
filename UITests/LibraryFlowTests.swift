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

    /// A file that is closed with a password says so where the student is: in the library, over the
    /// notebook it was asked into, and, when another app sent it, before that notebook comes back.
    @MainActor func testALockedFileSaysWhyWhereTheStudentIs() {
        continueAfterFailure = false
        for (screen, close) in [("import-refused", "הבנתי"), ("import-refused-here", "סגירה"), ("import-refused-sent", "הבנתי")] {
            let app = XCUIApplication()
            app.launchEnvironment["SEDER_SAMPLE"] = screen
            app.launchArguments = ["-uiTestDir"]
            app.launch()
            let alert = app.alerts.firstMatch
            XCTAssertTrue(alert.waitForExistence(timeout: 30), "\(screen): nothing was said")
            let why = alert.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "יש סיסמה על הקובץ")).firstMatch
            XCTAssertTrue(why.exists, "\(screen): \(alert.debugDescription)")
            alert.buttons[close].tap()
            XCTAssertTrue(alert.waitForNonExistence(timeout: 5), "\(screen): the message stayed")
            if screen == "import-refused" {
                XCTAssertFalse(element("canvas", in: app).exists, screen)
            } else {
                XCTAssertTrue(element("canvas", in: app).waitForExistence(timeout: 10), "\(screen): the notebook did not come back")
            }
            app.terminate()
        }
    }

    /// A folder comes in: a notebook for each file, and then what came in, what was here and what stayed out.
    @MainActor func testAFolderComesInAndTheEndSaysWhatCameOfIt() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SEDER_SAMPLE"] = "import-folder"
        app.launchArguments = ["-uiTestDir"]
        app.launch()
        let start = element("import.start", in: app)
        XCTAssertTrue(start.waitForExistence(timeout: 30), "the files were not asked about")
        start.tap()
        XCTAssertTrue(element("import.done", in: app).waitForExistence(timeout: 30), "nothing was said at the end")
        for words in ["שתי מחברות נכנסו", "מחברת אחת כבר הייתה כאן", "ונכנס פעם אחת", "קובץ אחד לא נכנס", "מבחן.docx"] {
            XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch.exists, "\(words): \(app.debugDescription)")
        }
        tap("import.done", in: app)
        XCTAssertTrue(element("import.end", in: app).waitForNonExistence(timeout: 5), "the sheet stayed")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "הרצאה 2")).firstMatch.waitForExistence(timeout: 5), "the notebooks are not on screen")
    }

    /// An empty library begins with the card that brings notebooks, also with the iPad on its side, and it goes with the first notebook.
    @MainActor func testAnEmptyLibraryBeginsWithBringingNotebooks() {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launch()
        XCTAssertTrue(element("library.bring", in: app).waitForExistence(timeout: 10))
        for id in ["library.bring", "library.new", "home.board", "home.record"] { XCTAssertTrue(element(id, in: app).isHittable, id) }
        XCTAssertLessThan(element("library.bring", in: app).frame.maxY, element("library.new", in: app).frame.minY)
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "sideways-empty-library"
        picture.lifetime = .keepAlways
        add(picture)
        createNotebook(in: app)
        XCTAssertFalse(element("library.bring", in: app).exists)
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

    /// Takes a tool in hand: from the box, or from behind the box's arrow.
    @MainActor private func take(_ tool: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<4 where !element("tools.\(tool)", in: app).waitForExistence(timeout: 2) { tap("tools.page", in: app, file: file, line: line) }
        tap("tools.\(tool)", in: app, file: file, line: line)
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

    /// The learning platform, in a build that was given no address of one: nothing on the screen leads to it.
    @MainActor func testABuildWithNoAddressSaysNothingOfThePlatform() {
        let app = launch()
        openSideBar("settings", in: app)
        XCTAssertTrue(element("settings.lessons", in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(element("settings.seder", in: app).exists)
        XCTAssertFalse(app.staticTexts["Seder"].exists)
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
        app.buttons["library.notebook"].firstMatch.tap() // its key: the mark behind it has the same name
        tap("notebook.pages", in: app)
        XCTAssertTrue(element("strip.page.2", in: app).waitForExistence(timeout: 5))
        waitFor("canvas", value: "strokes: 1", in: app)
    }

    /// Another page always waits past the last one. Scrolled to, it is not a page of the notebook
    /// yet; a line written on it makes it one, and it is there when the notebook is opened again.
    @MainActor func testThePageThatWaitsPastTheEndBecomesAPageOnceWrittenOn() {
        let app = launch()
        createNotebook(in: app)
        tap("notebook.pages", in: app)
        XCTAssertTrue(element("strip.page.1", in: app).waitForExistence(timeout: 5))
        let canvas = element("canvas", in: app)
        func write() {
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.25))
                .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.35)))
        }
        waitFor("canvas", value: "strokes: 0", in: app)
        write()
        waitFor("canvas", value: "strokes: 1", in: app)

        // Here a finger writes, so the page is moved with the hand: up by more than the whole of the
        // first page. The finger rests before it lifts, so that the page does not run on.
        take("hand", in: app)
        for _ in 0..<2 {
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                .press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)),
                       withVelocity: .slow, thenHoldForDuration: 0.5)
        }
        waitFor("canvas", value: "strokes: 1", in: app)
        XCTAssertFalse(element("strip.page.2", in: app).waitForExistence(timeout: 2), "a page that nothing is on is counted")

        take("ballPen", in: app)
        write()
        waitFor("canvas", value: "strokes: 2", in: app)
        XCTAssertTrue(element("strip.page.2", in: app).waitForExistence(timeout: 5), "the page that was written on is not in the strip")
        XCTAssertFalse(element("strip.page.3", in: app).exists, "the page that waits after it is counted too")

        tap("notebook.home", in: app)
        tap("library.notebook", in: app)
        waitFor("canvas", value: "strokes: 2", in: app)
        tap("notebook.pages", in: app)
        XCTAssertTrue(element("strip.page.2", in: app).waitForExistence(timeout: 5), "the page is gone once the notebook was closed")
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
        // Pressed long enough for the page to lift before the hand moves, there too.
        element("manager.page.3", in: app).press(forDuration: 3, thenDragTo: element("manager.page.1", in: app),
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

    /// Everything as files for other apps: from the library's settings to the system's choice of a folder.
    @MainActor func testEverythingIsTakenOutFromTheSettings() {
        let app = launch()
        createNotebook(in: app)
        tap("notebook.home", in: app)
        openSideBar("settings", in: app)
        tap("settings.takeOut", in: app)
        let pick = element("takeOut.pick", in: app)
        XCTAssertTrue(pick.waitForExistence(timeout: 5))
        let sum = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "מחברת אחת, עמוד אחד")).firstMatch
        XCTAssertTrue(sum.waitForExistence(timeout: 5), "how much there is, is not said")
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: pick)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed, "a place cannot be chosen")
        pick.tap()
        // The system's own screen covers the key. What is in it is the system's, and its words change.
        let covered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == false"), object: pick)
        XCTAssertEqual(XCTWaiter.wait(for: [covered], timeout: 15), .completed, "the choice of a folder did not open")
    }

    /// Locked notebooks go out only after the password: a wrong one opens nothing, the right one goes on to the choice of a folder.
    @MainActor func testLockedNotebooksGoOutOnlyWithThePassword() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SEDER_SAMPLE"] = "settings"
        app.launchEnvironment["SEDER_TAKE_OUT"] = "start"
        app.launchArguments = ["-uiTestDir"]
        app.launch()
        let pick = element("takeOut.pick", in: app), row = app.switches["takeOut.locked"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30), "nothing is said of the locked notebooks")
        let key = row.switches.firstMatch
        (key.exists ? key : row).tap()
        let on = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: row)
        // On a slow machine one look at the switch takes over four seconds.
        XCTAssertEqual(XCTWaiter.wait(for: [on], timeout: 30), .completed, "the switch did not turn")
        pick.tap()
        let password = app.secureTextFields["lock.password"].firstMatch
        XCTAssertTrue(password.waitForExistence(timeout: 10), "the password was not asked for")
        password.tap()
        password.typeText("9999\n")
        XCTAssertTrue(element("lock.wrong", in: app).waitForExistence(timeout: 10), "a wrong password was taken")
        password.tap()
        password.typeText("1234\n")
        XCTAssertTrue(password.waitForNonExistence(timeout: 10), "the right password was not taken")
        let covered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == false"), object: pick)
        XCTAssertEqual(XCTWaiter.wait(for: [covered], timeout: 15), .completed, "the choice of a folder did not open")
    }
}
