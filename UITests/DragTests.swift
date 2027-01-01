import XCTest

/// What is held and then moved is dragged, and what is held and not moved still offers its menu.
final class DragTests: XCTestCase {
    /// How long a finger rests before it moves, which on a slow machine is until the thing has lifted;
    /// and how long until a menu comes up.
    private static let lifted = 3.0, long = 1.4

    @MainActor private func launch(sample: String? = nil, _ settings: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = settings
        if let sample { app.launchEnvironment["SEDER_SAMPLE"] = sample }
        app.launch()
        return app
    }

    @MainActor private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    /// A notebook's card, by its key: behind it in the grid lies a mark for the fingers that sweep over
    /// cards, which goes by the same name and takes no touch.
    @MainActor private func card(in app: XCUIApplication) -> XCUIElement { app.buttons["library.notebook"].firstMatch }

    @MainActor private func tap(_ id: String, in app: XCUIApplication) {
        let target = element(id, in: app)
        XCTAssertTrue(target.waitForExistence(timeout: 10), "\(id) is not on screen")
        target.tap()
    }

    /// What stands behind the key for more, by its name.
    @MainActor private func more(_ name: String, in app: XCUIApplication) {
        tap("notebook.more", in: app)
        let row = app.buttons[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "\(name) is not behind the key for more")
        row.tap()
    }

    /// Held over the place it is brought to for as long as a slow machine needs to show where it will
    /// land: a hand lets go when it sees that.
    @MainActor private func drag(_ from: XCUIElement, to: XCUIElement, holding: Double) {
        XCTAssertTrue(from.waitForExistence(timeout: 10) && to.waitForExistence(timeout: 10))
        from.press(forDuration: holding, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 3)
    }

    /// Three pages, the last one squared, so that it is told from the others.
    @MainActor private func threePages() -> XCUIApplication {
        continueAfterFailure = false
        let app = launch("-uiTestDir")
        tap("library.new", in: app)
        XCTAssertTrue(element("canvas", in: app).waitForExistence(timeout: 10))
        more("עמוד חדש", in: app)
        more("עמוד חדש", in: app)
        more("נייר", in: app)
        tap("paper.grid", in: app)
        app.otherElements["PopoverDismissRegion"].firstMatch.tap()
        tap("notebook.pages", in: app)
        return app
    }

    @MainActor private func squaredPageIsFirst(in app: XCUIApplication) {
        let first = element("manager.page.1", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "משבצות"), object: first)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 5), .completed, "the first page is \(String(describing: first.value))")
    }

    @MainActor private func manager(holding: Double) {
        let app = threePages()
        tap("strip.choose", in: app)
        drag(element("manager.page.3", in: app), to: element("manager.page.1", in: app), holding: holding)
        squaredPageIsFirst(in: app)
    }

    @MainActor private func strip(holding: Double) {
        let app = threePages()
        drag(element("strip.page.3", in: app), to: element("strip.page.1", in: app), holding: holding)
        tap("strip.choose", in: app)
        squaredPageIsFirst(in: app)
    }

    /// Onto the sign of a subject on the rail, or onto its folder on the first screen.
    @MainActor private func library(holding: Double, sample: String = "subjects", onto place: String = "sideBar.subject") {
        let app = launch(sample: sample)
        // Contains and not begins: a name inside a sentence comes between marks of direction.
        let subject = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS 'שיטות מחקר'", place)).firstMatch
        XCTAssertTrue(subject.waitForExistence(timeout: 10))
        let before = subject.label
        drag(card(in: app), to: subject, holding: holding)
        let counted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", before), object: subject)
        XCTAssertEqual(XCTWaiter.wait(for: [counted], timeout: 5), .completed, "the subject still says \(subject.label)")
    }

    /// The sample library with every notebook on screen: what the drag above moved to another
    /// subject is there at the next launch too, and leaves the subject shown first empty.
    @MainActor private func everyNotebook() -> XCUIApplication {
        let app = launch(sample: "subjects")
        tap("sideBar.all", in: app)
        return app
    }

    @MainActor func testAPageInTheManager() { manager(holding: Self.lifted) }
    @MainActor func testAPageInTheStrip() { strip(holding: Self.lifted) }
    @MainActor func testANotebookOntoASubject() { library(holding: Self.lifted) }
    @MainActor func testANotebookIntoAFolder() { library(holding: Self.lifted, sample: "library", onto: "library.subject") }

    /// The drag is around the menu, and does not take the press from it.
    @MainActor func testAHeldNotebookOffersItsMenu() {
        let app = everyNotebook()
        let card = self.card(in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.press(forDuration: Self.long)
        XCTAssertTrue(app.buttons["שינוי שם"].waitForExistence(timeout: 5))
    }

    /// A notebook opens from its card, and goes back to a library that answers.
    @MainActor func testANotebookOpensAndGoesBackToItsCard() {
        let app = everyNotebook()
        for _ in 0..<2 {
            XCTAssertTrue(card(in: app).waitForExistence(timeout: 10))
            card(in: app).tap()
            XCTAssertTrue(element("canvas", in: app).waitForExistence(timeout: 10))
            tap("notebook.home", in: app)
            XCTAssertTrue(card(in: app).waitForExistence(timeout: 10))
        }
    }

    /// Pulled down with a finger, a page stays where it is: only the key goes back.
    @MainActor func testAPageIsNotPulledBackIntoItsCard() {
        let app = everyNotebook()
        XCTAssertTrue(card(in: app).waitForExistence(timeout: 10))
        card(in: app).tap()
        let canvas = element("canvas", in: app)
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        sleep(2)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            .press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)))
        sleep(1)
        XCTAssertTrue(element("notebook.home", in: app).isHittable)
    }

    /// The arc around the pencil's tip under a real touch: the tools are alone until one is tapped, its choices open around
    /// them and stay open through each choice, the slider of widths runs along its arc, and a touch that slides from a tool
    /// lifts on another. A hand that is back on the page closes it.
    @MainActor func testTheArcAroundThePencil() {
        continueAfterFailure = false
        let app = launch(sample: "tools-palette", "-uiTestDir")
        func key(_ id: String) -> XCUIElement { element("arc.\(id)", in: app) }
        XCTAssertTrue(key("highlighter").waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertFalse(key("width.1").exists, "the choices were open before a tool was tapped")
        key("highlighter").tap()
        XCTAssertTrue(key("colour.2").waitForExistence(timeout: 5), "a tap on the tool did not open its choices")
        XCTAssertTrue(key("highlighter").isSelected)
        key("colour.2").tap()
        key("width.2").tap()
        XCTAssertTrue(key("colour.2").isSelected && key("width.2").isSelected, "a choice was not taken, or closed the arc")
        key("width.2").tap()
        let slider = key("slider")
        XCTAssertTrue(slider.waitForExistence(timeout: 5), "the slider did not open")
        // Along the arc from its knob to past the thin end, at the right. The marker is the arc's top key, straight over its middle.
        let before = slider.value as? String
        let knob = slider.frame, top = key("highlighter").frame, page = app.coordinate(withNormalizedOffset: .zero)
        XCTAssertLessThan(knob.width, 60, "the slider is more than its knob to VoiceOver: \(app.debugDescription)")
        page.withOffset(CGVector(dx: knob.midX, dy: knob.midY))
            .press(forDuration: 0.05, thenDragTo: page.withOffset(CGVector(dx: top.midX + 150, dy: top.midY + 92 - 60)))
        XCTAssertNotEqual(slider.value as? String, before, "the width did not follow the touch: \(knob)")
        XCTAssertEqual(slider.value as? String, "8") // the thin end: the marker's ink starts at 7.5, so its stop at 5 is not on the slider
        key("eraser").tap()
        XCTAssertTrue(key("eraser.part").waitForExistence(timeout: 5))
        XCTAssertFalse(key("width.0").isEnabled)
        key("eraser.part").tap()
        XCTAssertTrue(key("width.0").isEnabled)
        // From key to key along the band, slow, quick and held: the one it lifts over is taken, a neighbour too.
        for (from, to, speed, hold) in [("eraser", "pencil", 150, 0), ("pencil", "eraser", 500, 0), ("eraser", "highlighter", 500, 0), ("highlighter", "pencil", 1500, 0), ("pencil", "lasso", 500, 0.3)] as [(String, String, CGFloat, TimeInterval)] {
            key(from).press(forDuration: 0.05, thenDragTo: key(to), withVelocity: XCUIGestureVelocity(speed), thenHoldForDuration: hold)
            XCTAssertTrue(key(to).isSelected, "from \(from) to \(to) at \(speed): where the touch lifted was not taken")
        }
        // A tap by a hand that is not steady.
        let side = key("eraser").coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        side.press(forDuration: 0.05, thenDragTo: side.withOffset(CGVector(dx: 15, dy: 0)))
        XCTAssertTrue(key("eraser").isSelected, "a tap that moved 15 points was not taken")
        key("pencil").tap()
        XCTAssertTrue(key("pencil").isSelected)
        page.withOffset(CGVector(dx: app.frame.midX, dy: app.frame.height * 0.7)).press(forDuration: 0.05, thenDragTo: page.withOffset(CGVector(dx: app.frame.midX + 120, dy: app.frame.height * 0.8)))
        XCTAssertTrue(key("pencil").waitForNonExistence(timeout: 5), "the arc stayed over a page that is written on")
    }
}
