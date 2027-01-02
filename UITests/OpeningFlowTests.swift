import XCTest

/// The first opening, gone through as a new student would, to the first stroke; and once more from
/// the settings, as whoever already has notebooks sees it.
final class OpeningFlowTests: XCTestCase {
    private let folder = "opening-\(UUID().uuidString)"
    @MainActor private var app: XCUIApplication!
    /// Taps since the launch.
    @MainActor private var taps = 0

    /// `way`: "platform" for a build with an address, "stranger" for one where the sign-in finds no account, "account" where it gives one of the notebook alone, "keep" for what the last launch left, nil for neither.
    @MainActor private func launch(_ way: String? = nil, opening: Bool = true) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestDir", folder] + (opening ? ["-uiTestOpening"] + (way.map { [$0] } ?? []) : [])
        app.launch()
        taps = 0
    }

    @MainActor private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    @MainActor private func sees(_ id: String, line: UInt = #line) {
        XCTAssertTrue(element(id).waitForExistence(timeout: 10), "\(id) is not on screen", line: line)
    }

    @MainActor private func gone(_ id: String, line: UInt = #line) {
        XCTAssertTrue(element(id).waitForNonExistence(timeout: 10), "\(id) is still on screen", line: line)
    }

    @MainActor private func tap(_ id: String, line: UInt = #line) {
        sees(id, line: line)
        element(id).tap()
        taps += 1
    }

    /// Touches the one of these keys that says this name.
    @MainActor private func choose(_ id: String, _ name: String, line: UInt = #line) {
        let key = app.buttons.matching(identifier: id).matching(NSPredicate(format: "label == %@", name)).firstMatch
        XCTAssertTrue(key.waitForExistence(timeout: 10), "\(name) is not offered", line: line)
        key.tap()
        taps += 1
        XCTAssertTrue(key.isSelected, "\(name) was not chosen", line: line)
    }

    @MainActor private func question(_ words: String, line: UInt = #line) {
        let there = expectation(for: NSPredicate(format: "label == %@", words), evaluatedWith: element("opening.question"))
        XCTAssertEqual(XCTWaiter.wait(for: [there], timeout: 10), .completed, "the question is not \(words)", line: line)
    }

    @MainActor private func says(_ id: String, _ words: String, line: UInt = #line) {
        let there = expectation(for: NSPredicate(format: "label CONTAINS %@", words), evaluatedWith: element(id))
        XCTAssertEqual(XCTWaiter.wait(for: [there], timeout: 10), .completed, "\(id) does not say \(words)", line: line)
    }

    @MainActor private func write(at y: Double = 0.3) {
        let canvas = element("canvas")
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: y))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: y + 0.08)))
    }

    @MainActor private func strokes(_ count: Int, line: UInt = #line) {
        sees("canvas", line: line)
        let there = expectation(for: NSPredicate(format: "value == %@", "strokes: \(count)"), evaluatedWith: element("canvas"))
        XCTAssertEqual(XCTWaiter.wait(for: [there], timeout: 10), .completed, "\(element("canvas").value ?? "")", line: line)
    }

    @MainActor private func photograph(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// The settings, down to the row that shows the opening again.
    @MainActor private func again() {
        if !element("sideBar.settings").exists { tap("library.sideBar") }
        tap("sideBar.settings")
        sees("settings.lessons")
        for _ in 0..<4 where !element("settings.help").isHittable { app.swipeUp() }
        tap("settings.help")
        tap("settings.showOpening")
        sees("opening.begin")
    }

    // MARK: To the first stroke, each way

    /// Without an account, in a build that has no address of a platform: a degree, its field, its courses.
    @MainActor func testADegreeToTheFirstStroke() {
        launch()
        sees("opening.begin")
        XCTAssertFalse(element("opening.connect").exists, "a key that leads nowhere")
        tap("opening.begin")
        question("איפה לומדים?")
        tap("opening.place.degree")
        question("מה לומדים?")
        choose("opening.field", "פסיכולוגיה")
        tap("opening.next")
        question("אילו קורסים יש הסמסטר?")
        let courses = app.buttons.matching(identifier: "opening.course")
        for at in 0..<4 { courses.element(boundBy: at).tap(); taps += 1 }
        XCTAssertEqual(element("opening.next").label, "להמשיך עם 4 קורסים")
        tap("opening.next")
        sees("opening.end")
        XCTAssertFalse(element("opening.signUp").exists, "nothing speaks of an account where there is none to have")
        tap("opening.write")
        strokes(0)
        XCTAssertLessThanOrEqual(taps, 10)
        write()
        strokes(1)
        gone("opening.end")
    }

    /// School has no fields: two questions, the second on its way back too.
    @MainActor func testASchoolToTheFirstStroke() {
        launch()
        tap("opening.begin")
        tap("opening.place.high")
        question("אילו מקצועות יש השנה?")
        says("opening.count", "2 מתוך 2")
        tap("opening.back")
        question("איפה לומדים?")
        XCTAssertTrue(element("opening.place.high").isSelected, "the answer was forgotten on the way back")
        tap("opening.place.high")
        question("אילו מקצועות יש השנה?")
        app.buttons.matching(identifier: "opening.course").element(boundBy: 0).tap()
        tap("opening.next")
        says("opening.end", "המחברת שלך מוכנה")
        tap("opening.write")
        strokes(0)
        write()
        strokes(1)
    }

    /// Two touches to a page. What the questions would have asked is asked on the first screen after.
    @MainActor func testTheWayPastTheQuestions() {
        launch()
        tap("opening.begin")
        tap("opening.skip")
        strokes(0)
        XCTAssertLessThanOrEqual(taps, 2)
        write()
        strokes(1)
        tap("notebook.home")
        sees("home.question")
        choose("home.offered", "סטטיסטיקה")
        app.terminate()
        launch("keep")
        sees("library.new")
        XCTAssertFalse(element("opening.begin").exists, "the opening came a second time")
    }

    /// Not a student: the answer itself leads to the page.
    @MainActor func testWhoDoesNotLearnGoesStraightToAPage() {
        launch()
        tap("opening.begin")
        tap("opening.place.nowhere")
        strokes(0)
        XCTAssertLessThanOrEqual(taps, 2)
    }

    // MARK: With a platform

    @MainActor func testASignInThatWasClosedSaysSoAndLeavesTheOtherWay() {
        launch("platform")
        sees("opening.begin")
        tap("opening.connect")
        sees("opening.trouble")
        XCTAssertTrue(element("opening.connect").isEnabled, "there is no trying again")
        tap("opening.begin")
        tap("opening.place.degree")
        tap("opening.next")
        question("אילו קורסים יש הסמסטר?")
        tap("opening.next")
        says("opening.end", "הכול מוכן")
        sees("opening.signUp")
        tap("opening.write")
        strokes(0)
    }

    /// They signed in and have nothing there: the questions come, and no word of a failure.
    @MainActor func testWhoHasNoAccountGoesOnToTheQuestions() {
        launch("stranger")
        tap("opening.connect")
        question("איפה לומדים?")
        XCTAssertFalse(element("opening.trouble").exists)
        tap("opening.back")
        sees("opening.connect")
        XCTAssertFalse(element("opening.trouble").exists)
    }

    /// An account of the notebook alone brings no courses, so the questions come. The settings say who
    /// is signed in, and the way out asks first.
    @MainActor func testAnAccountOfTheNotebookGoesOnToTheQuestionsAndCanBeLeft() {
        launch("account")
        tap("opening.connect")
        question("איפה לומדים?")
        XCTAssertFalse(element("opening.trouble").exists)
        tap("opening.skip")
        strokes(0)
        tap("notebook.home")
        sees("home.question")
        if !element("sideBar.settings").exists { tap("library.sideBar") }
        tap("sideBar.settings")
        sees("settings.seder")
        XCTAssertTrue(element("settings.seder").label.contains("שם לדוגמה"), element("settings.seder").label)
        tap("settings.seder")
        tap("account.signOut")
        let asks = app.alerts["לצאת מהחשבון?"]
        XCTAssertTrue(asks.waitForExistence(timeout: 5), "nothing was asked before signing out")
        asks.buttons["ביטול"].tap()
        sees("account.delete")
        tap("account.signOut")
        asks.buttons["יציאה"].tap()
        sees("account.told")
        sees("seder.connect")
        gone("account.signOut")
    }

    @MainActor func testASchoolIsNotOfferedAnAccount() {
        launch("platform")
        tap("opening.begin")
        tap("opening.place.middle")
        question("אילו מקצועות יש השנה?")
        tap("opening.next")
        sees("opening.end")
        XCTAssertFalse(element("opening.signUp").exists)
    }

    // MARK: What may go wrong

    /// The app was closed in the middle: it opens on the same question, with what was chosen.
    @MainActor func testAnOpeningThatWasLeftGoesOnFromThere() {
        launch()
        tap("opening.begin")
        tap("opening.place.degree")
        choose("opening.field", "משפטים")
        XCUIDevice.shared.press(.home)
        app.terminate()
        launch("keep")
        question("מה לומדים?")
        XCTAssertTrue(app.buttons.matching(identifier: "opening.field").matching(NSPredicate(format: "label == %@", "משפטים")).firstMatch.isSelected)
    }

    /// Two quick presses on the key are one step, and none of the choices is lost.
    @MainActor func testAPressInTheMiddleOfTheMovementIsOnePress() {
        launch()
        tap("opening.begin")
        tap("opening.place.degree")
        choose("opening.field", "כלכלה ומנהל עסקים")
        element("opening.next").doubleTap()
        question("אילו קורסים יש הסמסטר?")
        sleep(1)
        question("אילו קורסים יש הסמסטר?")
        tap("opening.back")
        XCTAssertTrue(app.buttons.matching(identifier: "opening.field").matching(NSPredicate(format: "label == %@", "כלכלה ומנהל עסקים")).firstMatch.isSelected)
    }

    /// What is read out on each screen; every key has a name, and is large enough for a finger. The
    /// order it is read in cannot be seen from here: a test is given what scrolls, and what is in a
    /// grid, after all the rest. `accessibilitySortPriority` sets that one.
    @MainActor func testWhatIsReadOut() throws {
        launch("platform")
        continueAfterFailure = true // every screen is looked at, not up to the first wrong one
        sees("opening.begin")
        reads(["title", "connect", "begin"])
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait, .hitRegion])
        tap("opening.begin")
        question("איפה לומדים?")
        reads(["count", "question", "place.middle", "place.high", "place.degree", "place.further", "place.course", "place.nowhere", "back", "skip"])
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait, .hitRegion])
        tap("opening.place.degree")
        question("מה לומדים?")
        reads(["count", "question", "field", "another", "next", "back", "skip"])
        tap("opening.next")
        question("אילו קורסים יש הסמסטר?")
        reads(["count", "question", "course", "another", "next", "back", "skip"])
        tap("opening.next")
        sees("opening.end")
        reads(["end", "write", "back", "library", "signUp"])
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait, .hitRegion])
    }

    /// The parts of the screen, each name once.
    @MainActor private func reads(_ names: [String], line: UInt = #line) {
        sleep(1) // the screen before is gone
        var order: [String] = []
        for part in app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'opening.'")).allElementsBoundByIndex {
            let name = String(part.identifier.dropFirst("opening.".count))
            if !order.contains(name) { order.append(name) }
        }
        XCTAssertEqual(Set(order), Set(names), line: line)
    }

    // MARK: Once more, from the settings

    /// Whoever has notebooks: no opening by itself, all of it from the settings, and nothing is made
    /// of it but what is new.
    @MainActor func testShownAgainItMakesOnlyWhatIsNew() {
        launch(opening: false)
        tap("library.new")
        strokes(0)
        app.terminate()

        launch()
        sees("library.new")
        XCTAssertFalse(element("opening.begin").exists, "the opening came over notebooks that are here")
        again()
        photograph("opening-again")
        // All of it, with nothing chosen: back in the library, with the one notebook.
        tap("opening.begin")
        tap("opening.place.high")
        question("אילו מקצועות יש השנה?")
        tap("opening.next")
        says("opening.write", "לכל המחברות")
        tap("opening.write")
        gone("opening.write")
        XCTAssertEqual(notebooks, 1, "something was made of an opening that was only looked at")
        // The way past the questions makes nothing either.
        again()
        tap("opening.begin")
        tap("opening.skip")
        gone("opening.skip")
        XCTAssertEqual(notebooks, 1)
        // A course that is new is made, once.
        for _ in 0..<2 {
            again()
            tap("opening.begin")
            tap("opening.place.high")
            choose("opening.course", "אנגלית")
            tap("opening.next")
            tap("opening.write")
            strokes(0)
            tap("notebook.home")
            sees("library.notebook")
            XCTAssertEqual(notebooks, 2)
        }
    }

    @MainActor private var notebooks: Int { app.descendants(matching: .any).matching(identifier: "library.notebook").count }

    // MARK: Three things to try

    @MainActor func testThreeThingsAreTriedByDoingThem() {
        launch()
        tap("opening.begin")
        tap("opening.skip")
        strokes(0)
        write()
        strokes(1)
        says("tries.words", "שלב 2 מתוך 3")
        photograph("tries-second")
        // The arrow does what two fingers do.
        tap("tools.undo")
        strokes(0)
        says("tries.words", "שלב 3 מתוך 3")
        app.terminate()
        launch("keep")
        tap("library.notebook")
        write()
        strokes(1)
        says("tries.words", "שלב 3 מתוך 3")
        tap("tries.skip")
        gone("tries")
        write(at: 0.5)
        strokes(2)
        XCTAssertFalse(element("tries").exists, "it came back after it was put away")
    }

    // MARK: On its side

    @MainActor func testTheOpeningWithTheIPadOnItsSide() {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for screen in ["opening-start", "opening-place", "opening-fields", "opening-courses", "opening-ready", "platform-opening", "platform-opened", "try"] {
            let app = XCUIApplication()
            app.launchEnvironment["SEDER_SAMPLE"] = screen
            app.launch()
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10), screen)
            sleep(3)
            XCTAssertGreaterThan(window.frame.width, window.frame.height, "\(screen) is not on its side")
            photograph("sideways-\(screen)")
            app.terminate()
        }
    }
}
