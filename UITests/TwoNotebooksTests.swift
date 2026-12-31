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

    /// The key in the line that says what was thrown away. The pen's own way back, in the tools, has the same name.
    @MainActor private func wayBack(in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "ביטול", "tools.undo")).firstMatch
    }

    /// From the menu of the open notebook.
    @MainActor private func toTheTrash(in app: XCUIApplication) {
        element("notebook.more", in: app).tap()
        // The key that opens the menu has the same name as the line in it.
        let rest = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "עוד", "notebook.more")).firstMatch
        XCTAssertTrue(rest.waitForExistence(timeout: 5))
        rest.tap()
        let trash = app.buttons["העברה לסל"].firstMatch
        XCTAssertTrue(trash.waitForExistence(timeout: 5), "no trash in the menu")
        trash.tap()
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

    /// A second notebook by taps alone, with no edge and no long press: the key at the top, and a
    /// notebook in the list that asks which. One of the two closes from its own menu.
    @MainActor func testASecondNotebookIsOpenedByTheKeyAndClosedFromItsMenu() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestDir"]
        app.launch()
        element("library.new", in: app).tap()
        let canvases = app.descendants(matching: .any).matching(identifier: "canvas")
        XCTAssertTrue(canvases.firstMatch.waitForExistence(timeout: 10))
        draw(on: canvases.firstMatch, at: 0.3)
        wait(canvases.firstMatch, for: 1, "the first stroke")

        let key = element("notebook.beside", in: app)
        XCTAssertTrue(key.waitForExistence(timeout: 5), "no key to a second notebook")
        XCTAssertEqual(key.label, "שתי מחברות")
        XCTAssertGreaterThanOrEqual(min(key.frame.width, key.frame.height), 43.5)
        XCTAssertFalse(key.frame.intersects(element("notebook.home", in: app).frame))
        XCTAssertFalse(key.frame.intersects(element("notebook.more", in: app).frame))
        key.tap()
        XCTAssertTrue(app.staticTexts["מה לפתוח לצד המחברת הזאת?"].waitForExistence(timeout: 5), "the list does not ask")
        // The only notebook there is: two of its pages at once.
        element("switcher.notebook", in: app).tap()
        XCTAssertTrue(element("split.line", in: app).waitForExistence(timeout: 5))
        XCTAssertEqual(canvases.count, 2)
        XCTAssertFalse(key.exists, "there are two, and still a key to a second")

        app.descendants(matching: .any).matching(identifier: "notebook.more").element(boundBy: 0).tap()
        let close = app.buttons["סגירת המחברת הזאת"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "the menu does not close one of the two")
        close.tap()
        XCTAssertTrue(key.waitForExistence(timeout: 5), "the other one does not have the screen")
        XCTAssertEqual(canvases.count, 1)
        wait(canvases.firstMatch, for: 1, "its ink")
    }

    /// The trash from the menu of the open notebook: the next tab has the screen, the notebook has no
    /// tab, and the line that is seen there brings it back with its stroke.
    @MainActor func testANotebookGoesToTheTrashFromItsMenuAndComesBack() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestDir", "-view.tabs", "YES", "-uiTestLongMessages"]
        app.launch()
        let tabs = app.descendants(matching: .any).matching(identifier: "tabs.notebook"), canvas = element("canvas", in: app)
        for strokes in 1...2 {
            XCTAssertTrue(element("library.new", in: app).waitForExistence(timeout: 10))
            element("library.new", in: app).tap()
            XCTAssertTrue(canvas.waitForExistence(timeout: 10))
            for i in 0..<strokes { draw(on: canvas, at: 0.3 + Double(i) * 0.15) }
            wait(canvas, for: strokes, "the strokes")
            if strokes == 1 { element("notebook.home", in: app).tap() }
        }
        XCTAssertEqual(tabs.count, 2)

        toTheTrash(in: app)
        wait(canvas, for: 1, "the next tab does not have the screen")
        XCTAssertLessThan(tabs.count, 2, "the notebook in the trash still has its tab")
        let back = wayBack(in: app)
        XCTAssertTrue(back.waitForExistence(timeout: 5), "no way back is seen")
        back.tap()

        // The last one that is open: the library has the screen, and the way back is there too.
        toTheTrash(in: app)
        XCTAssertTrue(element("library.new", in: app).waitForExistence(timeout: 10), "an empty screen")
        let cards = app.buttons.matching(identifier: "library.notebook")
        XCTAssertTrue(back.waitForExistence(timeout: 5), "no way back in the library")
        XCTAssertEqual(cards.count, 1, "the first undo did not bring its notebook back")
        back.tap()
        let both = expectation(for: NSPredicate(format: "count == 2"), evaluatedWith: cards)
        XCTAssertEqual(XCTWaiter.wait(for: [both], timeout: 10), .completed, "the notebook did not come back")
        cards.firstMatch.tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        XCTAssertTrue(["strokes: 1", "strokes: 2"].contains(canvas.value as? String ?? ""), "it came back without its strokes")
    }

    /// With the row of tabs off, as it is at first, no notebook that was left before opens by itself.
    @MainActor func testWithNoTabsTheTrashLeadsToTheLibrary() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestDir", "-view.tabs", "NO", "-uiTestLongMessages"]
        app.launch()
        for first in [true, false] {
            XCTAssertTrue(element("library.new", in: app).waitForExistence(timeout: 10))
            element("library.new", in: app).tap()
            XCTAssertTrue(element("canvas", in: app).waitForExistence(timeout: 10))
            if first { element("notebook.home", in: app).tap() }
        }
        toTheTrash(in: app)
        XCTAssertTrue(element("library.new", in: app).waitForExistence(timeout: 10), "the notebook that was left before opened")
        XCTAssertTrue(wayBack(in: app).waitForExistence(timeout: 5), "no way back in the library")
        let left = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element("canvas", in: app))
        XCTAssertEqual(XCTWaiter.wait(for: [left], timeout: 10), .completed, "a notebook is still on the screen")
    }
}
