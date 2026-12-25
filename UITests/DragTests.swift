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

    // Probe, on a check branch only.
    @MainActor func testProbeFolderShort() { library(holding: 1, sample: "library", onto: "library.subject") }
    @MainActor func testProbeFolderLong() { library(holding: 7, sample: "library", onto: "library.subject") }
    @MainActor func testProbeHomeOntoTheRail() { library(holding: 3, sample: "library") }
    /// The second gesture on a warm app: the first screen was left and come back to.
    @MainActor func testProbeFolderWarm() {
        let app = launch(sample: "library")
        tap("sideBar.all", in: app)
        sleep(2)
        tap("sideBar.home", in: app)
        sleep(4)
        let subject = app.buttons.matching(NSPredicate(format: "identifier == 'library.subject' AND label CONTAINS 'שיטות מחקר'")).firstMatch
        XCTAssertTrue(subject.waitForExistence(timeout: 10))
        let before = subject.label
        drag(card(in: app), to: subject, holding: 3)
        let counted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", before), object: subject)
        XCTAssertEqual(XCTWaiter.wait(for: [counted], timeout: 15), .completed, "the subject still says \(subject.label)")
    }
    @MainActor func testProbeHeldOnTheFirstScreen() {
        let app = launch(sample: "library")
        XCTAssertTrue(card(in: app).waitForExistence(timeout: 10))
        card(in: app).press(forDuration: 1.4)
        XCTAssertTrue(app.buttons["שינוי שם"].waitForExistence(timeout: 15))
    }
}
