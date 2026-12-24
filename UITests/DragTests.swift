import XCTest

/// What is held and then moved is dragged, and what is held and not moved still offers its menu.
final class DragTests: XCTestCase {
    /// How long a finger rests before it moves, and how long until a menu comes up.
    private static let short = 0.6, long = 1.4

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

    @MainActor private func tap(_ id: String, in app: XCUIApplication) {
        let target = element(id, in: app)
        XCTAssertTrue(target.waitForExistence(timeout: 10), "\(id) is not on screen")
        target.tap()
    }

    @MainActor private func drag(_ from: XCUIElement, to: XCUIElement, holding: Double) {
        XCTAssertTrue(from.waitForExistence(timeout: 10) && to.waitForExistence(timeout: 10))
        from.press(forDuration: holding, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.5)
    }

    /// Three pages, the last one squared, so that it is told from the others.
    @MainActor private func threePages() -> XCUIApplication {
        continueAfterFailure = false
        let app = launch("-uiTestDir")
        tap("library.new", in: app)
        XCTAssertTrue(element("canvas", in: app).waitForExistence(timeout: 10))
        tap("notebook.addPage", in: app)
        tap("notebook.addPage", in: app)
        tap("notebook.paper", in: app)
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

    @MainActor private func library(holding: Double) {
        let app = launch(sample: "subjects")
        let subject = app.buttons.matching(NSPredicate(format: "identifier == 'sideBar.subject' AND label BEGINSWITH 'שיטות מחקר'")).firstMatch
        XCTAssertTrue(subject.waitForExistence(timeout: 10))
        let before = subject.label
        drag(element("library.notebook", in: app), to: subject, holding: holding)
        let counted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", before), object: subject)
        XCTAssertEqual(XCTWaiter.wait(for: [counted], timeout: 5), .completed, "the subject still says \(subject.label)")
    }

    @MainActor func testAPageInTheManager() { manager(holding: Self.short) }
    @MainActor func testAPageInTheStrip() { strip(holding: Self.short) }
    @MainActor func testANotebookOntoASubject() { library(holding: Self.short) }

    /// The drag is around the menu, and does not take the press from it.
    @MainActor func testAHeldNotebookOffersItsMenu() {
        let app = launch(sample: "subjects")
        let card = element("library.notebook", in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.press(forDuration: Self.long)
        XCTAssertTrue(app.buttons["שינוי שם"].waitForExistence(timeout: 5))
    }

    /// A notebook opens from its card, and goes back to a library that answers.
    @MainActor func testANotebookOpensAndGoesBackToItsCard() {
        let app = launch(sample: "subjects")
        for _ in 0..<2 {
            tap("library.notebook", in: app)
            XCTAssertTrue(element("canvas", in: app).waitForExistence(timeout: 10))
            tap("notebook.home", in: app)
            XCTAssertTrue(element("library.notebook", in: app).waitForExistence(timeout: 10))
        }
    }

    /// Pulled down with a finger, a page stays where it is: only the key goes back.
    @MainActor func testAPageIsNotPulledBackIntoItsCard() {
        let app = launch(sample: "subjects")
        tap("library.notebook", in: app)
        let canvas = element("canvas", in: app)
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        sleep(2)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            .press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)))
        sleep(1)
        XCTAssertTrue(element("notebook.home", in: app).isHittable)
    }
}
