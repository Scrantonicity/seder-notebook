import XCTest

/// An assignment, gone through as a student would: from its card on the first screen, through the page it
/// is solved on and the file, to the student's own mark.
final class HandInFlowTests: XCTestCase {
    @MainActor private var app: XCUIApplication!

    @MainActor private func launch(_ sample: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestDir"]
        app.launchEnvironment["SEDER_SAMPLE"] = sample
        app.launch()
    }

    @MainActor private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    @MainActor private func sees(_ id: String, line: UInt = #line) {
        XCTAssertTrue(element(id).waitForExistence(timeout: 30), "\(id) is not on screen", line: line)
    }

    @MainActor private func tap(_ id: String, line: UInt = #line) {
        sees(id, line: line)
        element(id).tap()
    }

    /// The key of a card, by what it says.
    @MainActor private func key(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "library.date.key").matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    @MainActor private func cards(_ words: String, _ count: Int, line: UInt = #line) {
        let those = app.descendants(matching: .any).matching(identifier: "library.date.state").matching(NSPredicate(format: "label CONTAINS %@", words))
        let there = expectation(for: NSPredicate { _, _ in MainActor.assumeIsolated { those.count == count } }, evaluatedWith: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [there], timeout: 30), .completed, "\(those.count) cards say \(words)", line: line)
    }

    /// In the system's own screens, by the words on it.
    @MainActor private func system(_ name: String, line: UInt = #line) {
        let there = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch
        XCTAssertTrue(there.waitForExistence(timeout: 40), "the system does not offer \(name): \(app.debugDescription)", line: line)
        there.tap()
    }

    @MainActor func testFromTheCardToTheMark() {
        launch("platform-assign")
        cards("סימנת שהוגש", 1)
        XCTAssertTrue(key("פתיחת המטלה").waitForExistence(timeout: 30))
        key("פתיחת המטלה").tap()

        // Its own notebook, with the pages of the file, and the way out at the top.
        sees("notebook.handin")
        let canvas = element("canvas")
        XCTAssertTrue(canvas.waitForExistence(timeout: 30))
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.48)))
        let written = expectation(for: NSPredicate(format: "value == %@", "strokes: 1"), evaluatedWith: canvas)
        XCTAssertEqual(XCTWaiter.wait(for: [written], timeout: 20), .completed)

        tap("notebook.handin")
        sees("handin.size")
        XCTAssertFalse(element("handin.mark").exists, "a mark is offered before any file went out")

        // Closed without sending: nothing went out. Kept in Files: it did.
        tap("handin.share")
        system("Save to Files")
        system("Cancel")
        XCTAssertFalse(element("handin.notYet").waitForExistence(timeout: 5), "a file that was not sent is said to have gone out")
        if !element("handin.share").isHittable { system("Close") }
        tap("handin.share")
        system("Save to Files")
        system("Save")
        sees("handin.notYet")
        tap("handin.mark")

        tap("notebook.home")
        cards("סימנת שהוגש", 2)
        XCTAssertFalse(key("פתיחת המטלה").exists)
    }

    /// A card whose notebook is behind a password asks for it before its file is made.
    @MainActor func testALockedOneAsksForThePassword() {
        launch("platform-assign-locked")
        XCTAssertTrue(key("להגשה").waitForExistence(timeout: 30))
        key("להגשה").tap()
        XCTAssertTrue(app.secureTextFields["lock.password"].firstMatch.waitForExistence(timeout: 20), "no password is asked for")
        XCTAssertFalse(element("handin.share").exists, "the file is shown before the password")
    }

    /// The mark is taken back where it was given, and the one that went out says again that it is waiting.
    @MainActor func testTheMarkIsTakenBackOnTheCard() {
        launch("platform-assign")
        cards("סימנת שהוגש", 1)
        key("ביטול הסימון").tap()
        cards("סימנת שהוגש", 0)
    }
}
