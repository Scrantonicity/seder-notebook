import XCTest

/// Every tool is used on a page, one after the other, and then the page goes, by each of the ways
/// there are. After each, the app answers and the pen writes.
final class EveryToolTests: XCTestCase {
    @MainActor private var app: XCUIApplication!

    /// The tools of the bar, in an order in which none is tapped while it is in hand.
    private static let tools = ["ballPen", "pencil", "eraser", "lasso", "highlighter", "fountainPen", "shapes", "tape", "laser", "hand"]

    @MainActor private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    @MainActor private func open(pages: Int, with more: [String] = []) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestDir"] + more
        app.launch()
        element("library.new").tap()
        XCTAssertTrue(element("canvas").waitForExistence(timeout: 10))
        draw(0.3)
        element("notebook.pages").tap()
        XCTAssertTrue(element("strip.addAtEnd").waitForExistence(timeout: 5))
        for _ in 1..<pages {
            element("strip.addAfterCurrent").tap()
            draw(0.35)
        }
    }

    @MainActor private func draw(_ y: Double, dx: Double = 0.3) {
        let canvas = element("canvas")
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: y))
            .press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3 + dx, dy: y + 0.06)))
    }

    /// The tool is in hand. One that is on the bar's other page is looked for there; one that is not on the bar is passed over.
    @MainActor private func take(_ tool: String) -> Bool {
        let key = element("tools.\(tool)")
        if !key.exists { element("tools.page").tap() }
        guard key.waitForExistence(timeout: 2) else { return false }
        key.tap()
        return true
    }

    @MainActor private func useAll() {
        for tool in Self.tools where take(tool) {
            draw(0.32)
            draw(0.36, dx: 0.2)
        }
    }

    @MainActor private var strokes: Int { Int((element("canvas").value as? String ?? "").filter(\.isNumber)) ?? -1 }

    /// The app is not stuck: a pen is taken, and writes.
    @MainActor private func answers(_ after: String, line: UInt = #line) {
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5), "\(after): the app is gone", line: line)
        XCTAssertTrue(take("pencil") && take("ballPen"), "\(after): the bar does not answer", line: line)
        let before = strokes
        draw(0.5)
        let more = expectation(for: NSPredicate { [weak self] _, _ in MainActor.assumeIsolated { self?.strokes ?? 0 > before } }, evaluatedWith: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [more], timeout: 10), .completed, "\(after): the pen does not write", line: line)
    }

    @MainActor private func throwOut(line: UInt = #line) {
        let row = app.buttons["העברה לסל"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the menu does not offer it", line: line)
        row.tap()
    }

    @MainActor private func byTheKey() { element("strip.pageMenu").tap(); throwOut() }
    @MainActor private func byALongPress(_ page: Int) { element("strip.page.\(page)").press(forDuration: 1.2); throwOut() }

    /// The three widths in the row of a tool are a tap each, thin at the right, and the one tapped is the
    /// chosen one; so are the sizes of an eraser that takes a part of a stroke.
    @MainActor func testEachWidthIsATapInTheRow() {
        open(pages: 1)
        func tapEach(_ tool: String) {
            let keys = (0...2).map { element("tools.width.\($0)") }
            XCTAssertTrue(keys[0].waitForExistence(timeout: 5), "\(tool): the row is not open")
            XCTAssertTrue(keys[0].frame.minX >= keys[1].frame.maxX - 1 && keys[1].frame.minX >= keys[2].frame.maxX - 1, "\(tool): \(keys.map(\.frame))")
            for place in [0, 2, 1] {
                XCTAssertTrue(keys[place].frame.width >= 40 && keys[place].frame.height >= 44, "\(tool): \(keys[place].frame)")
                keys[place].tap()
                XCTAssertEqual(keys.map(\.isSelected), (0...2).map { $0 == place }, tool)
            }
        }
        element("tools.ballPen").tap() // in hand from the start
        tapEach("the ball pen")
        draw(0.5)
        XCTAssertTrue(take("eraser"))
        element("tools.eraser").tap()
        app.buttons["חלקי"].firstMatch.tap()
        tapEach("the eraser")
    }

    @MainActor func testTheOnlyPageGoes() {
        open(pages: 1)
        useAll()
        byTheKey()
        answers("the only page")
    }

    @MainActor func testTheLastPageGoes() {
        open(pages: 3)
        useAll()
        byTheKey()
        answers("the last page")
        byTheKey()
        answers("the one before it")
    }

    @MainActor func testThePageGoesByALongPress() {
        open(pages: 3)
        useAll()
        byALongPress(3)
        answers("the page on screen")
        byALongPress(1)
        answers("a page that is not on screen")
    }

    /// Right after each tool, with whatever it still has in its hand.
    @MainActor func testThePageGoesRightAfterEachTool() {
        open(pages: 2)
        for tool in Self.tools {
            element("strip.addAfterCurrent").tap()
            _ = take("pencil")
            draw(0.33)
            draw(0.36)
            guard take(tool) else { continue }
            draw(0.3, dx: 0.35)
            byTheKey()
            answers(tool)
        }
    }

    /// The page comes back, and goes again.
    @MainActor func testBackAndAgain() {
        open(pages: 2)
        useAll()
        for _ in 0..<3 {
            byTheKey()
            let back = app.buttons["ביטול"].firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 4))
            back.tap()
            answers("the page that came back")
        }
    }

    /// A page's menu opens, by a long press and by its key, and the app is at rest while it stands open.
    @MainActor func testTheMenuOfAPageComesToRest() {
        open(pages: 2)
        for way in ["strip.page.2", "strip.pageMenu"] {
            let from = Date()
            if way == "strip.pageMenu" { element(way).tap() } else { element(way).press(forDuration: 1.2) }
            XCTAssertTrue(app.buttons["העברה לסל"].firstMatch.waitForExistence(timeout: 5), "\(way): no menu")
            print("MEASURE \(way): at rest after \(Date().timeIntervalSince(from)) s")
            sleep(12) // for the record of what the app does meanwhile
            element("canvas").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)).tap()
            sleep(2)
        }
    }

    /// A menu over the page opens by itself: the keyboard does not come up with it, and over it.
    @MainActor func testAMenuBringsNoKeyboard() {
        open(pages: 2)
        for way in ["strip.pageMenu", "notebook.more"] {
            XCTAssertTrue(take("pencil"))
            draw(0.33)
            element(way).tap()
            XCTAssertTrue(app.buttons[way == "notebook.more" ? "נייר" : "העברה לסל"].firstMatch.waitForExistence(timeout: 10), "\(way): no menu")
            XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 4), "\(way): the keyboard came with the menu")
            element("canvas").coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.7)).tap()
            sleep(1)
        }
    }

    /// Nor after Apple's own lasso, which the canvas holds for the tools that are not its own, chose a line.
    @MainActor func testAMenuBringsNoKeyboardAfterTheLasso() {
        open(pages: 2)
        for tool in ["pencil", "lasso", "shapes", "hand"] {
            XCTAssertTrue(take(tool), tool)
            draw(0.32)
            draw(0.36, dx: 0.2)
        }
        let page = XCTAttachment(screenshot: app.screenshot())
        page.name = "what is chosen when the menu opens"
        page.lifetime = .keepAlways
        add(page)
        element("strip.pageMenu").tap()
        XCTAssertTrue(app.buttons["העברה לסל"].firstMatch.waitForExistence(timeout: 10), "no menu")
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 4), "the keyboard came with the menu")
    }

    /// And a text on the page still brings it: the page is typed on as soon as the tool is in hand.
    @MainActor func testTypingBringsTheKeyboard() {
        open(pages: 1)
        XCTAssertTrue(take("text"))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 30), "there is nothing to type with")
        app.typeText("abc")
        let typed = app.textViews.matching(NSPredicate(format: "value CONTAINS[c] 'abc'")).firstMatch
        XCTAssertTrue(typed.waitForExistence(timeout: 20), "what was typed is not on the page")
    }

    /// What is said of a page that went is thrown away with a finger, and the page is still gone.
    @MainActor func testAMessageIsFlickedAway() {
        open(pages: 2, with: ["-uiTestLongMessages"]) // by itself it would stand for two minutes
        byTheKey()
        let words = app.staticTexts["הדף הועבר לסל"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 20))
        let before = XCTAttachment(screenshot: app.screenshot())
        before.name = "a message over the page"
        before.lifetime = .keepAlways
        add(before)
        words.swipeDown(velocity: .fast)
        XCTAssertTrue(words.waitForNonExistence(timeout: 30), "it stays until its time is over")
        answers("the message")
    }
}
