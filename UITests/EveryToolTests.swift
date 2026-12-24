import XCTest

/// Every tool is used on a page, one after the other, and then the page goes, by each of the ways
/// there are. After each, the app answers and the pen writes.
final class EveryToolTests: XCTestCase {
    @MainActor private var app: XCUIApplication!

    /// The tools of the bar, in an order in which none is tapped while it is in hand.
    private static let tools = ["ballPen", "pencil", "eraser", "lasso", "highlighter", "fountainPen", "shapes", "tape", "laser", "hand"]

    @MainActor private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    @MainActor private func open(pages: Int) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestDir"]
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

    /// Kept to be looked at: how wide a way the eraser of parts leaves, on a page as it is and on one shown larger.
    @MainActor func testHowWideTheEraserIs() {
        for scale in [1.0, 3.0] {
            open(pages: 1)
            element("notebook.pages").tap()
            if scale > 1 { element("canvas").pinch(withScale: scale, velocity: 2) }
            for line in 0..<8 { draw(0.4 + Double(line) * 0.02, dx: 0.4) }
            XCTAssertTrue(take("eraser"))
            let part = app.buttons["חלקי"].firstMatch
            if !part.waitForExistence(timeout: 2) { element("tools.eraser").tap() }
            if part.waitForExistence(timeout: 2) { part.tap() }
            keep("before \(scale)")
            let canvas = element("canvas")
            canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.36))
                .press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)), withVelocity: .slow, thenHoldForDuration: 0)
            sleep(2)
            keep("after \(scale)")
        }
    }

    @MainActor private func keep(_ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        (picture.name, picture.lifetime) = (name, .keepAlways)
        add(picture)
    }
}
