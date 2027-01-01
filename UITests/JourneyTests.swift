import XCTest

/// What a student comes to do, from the first screen to the end, with every tap counted. A way that
/// takes more taps than it did fails here: it should stay as short as it is.
final class JourneyTests: XCTestCase {
    /// Taps since the app was opened, or since `begin`.
    @MainActor private var taps = 0
    @MainActor private var app: XCUIApplication!

    @MainActor private func launch() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTestDir"]
        app.launch()
        taps = 0
    }

    @MainActor private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    @MainActor private func tap(_ id: String, line: UInt = #line) {
        let target = element(id)
        XCTAssertTrue(target.waitForExistence(timeout: 5), "\(id) is not on screen", line: line)
        target.tap()
        taps += 1
    }

    /// A row of the notebook's menu: a tap on the key and a tap on the row.
    @MainActor private func more(_ name: String, line: UInt = #line) {
        tap("notebook.more", line: line)
        let row = app.buttons[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "\(name) is not in the menu", line: line)
        row.tap()
        taps += 1
    }

    @MainActor private func write(at y: Double = 0.3) {
        let canvas = element("canvas")
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: y))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: y + 0.08)))
    }

    @MainActor private func strokes(_ count: Int, line: UInt = #line) {
        let there = expectation(for: NSPredicate(format: "value == %@", "strokes: \(count)"), evaluatedWith: element("canvas"))
        XCTAssertEqual(XCTWaiter.wait(for: [there], timeout: 10), .completed, "\(element("canvas").value ?? "")", line: line)
    }

    @MainActor private func took(_ most: Int, _ way: String, line: UInt = #line) {
        XCTAssertLessThanOrEqual(taps, most, "\(way) takes \(taps) taps", line: line)
    }

    /// The lesson begins: one tap, and the hand writes. What an empty notebook offers is there until then.
    @MainActor func testFromTheFirstScreenToTheFirstLine() {
        launch()
        tap("library.new")
        XCTAssertTrue(element("fresh.file").waitForExistence(timeout: 5), "an empty notebook does not offer to bring slides")
        write()
        strokes(1)
        took(1, "the first line")
        XCTAssertTrue(element("fresh.file").waitForNonExistence(timeout: 5), "the keys of an empty page stay on a written one")
    }

    /// Squares for a lesson with formulas, without a sheet or a menu.
    @MainActor func testAnotherPaperBeforeTheFirstLine() {
        launch()
        tap("library.new")
        tap("fresh.grid")
        XCTAssertTrue(element("fresh.grid").isSelected)
        write()
        strokes(1)
        took(2, "squared paper")
    }

    /// Exercises on one side, and the notebook they are solved in on the other.
    @MainActor func testTwoNotebooksBesideEachOther() {
        launch()
        tap("library.new")
        write()
        strokes(1)
        tap("notebook.home")
        tap("library.new")
        XCTAssertTrue(element("canvas").waitForExistence(timeout: 5))
        taps = 0
        more("מעבר למחברת אחרת")
        tap("switcher.beside")
        XCTAssertTrue(element("split.line").waitForExistence(timeout: 5), "the two are not beside each other")
        took(3, "two notebooks")
    }

    /// What was solved goes out as a file: the sheet makes it by itself.
    @MainActor func testHandingIn() {
        launch()
        tap("library.new")
        write()
        strokes(1)
        taps = 0
        more("שיתוף")
        XCTAssertTrue(element("export.change").waitForExistence(timeout: 10))
        took(2, "a file to hand in")
        // And with nothing more to touch, the system's own ways to send it are there: it is made, and it did not fail.
        let making = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "מכינים את הקובץ")).firstMatch
        XCTAssertTrue(making.waitForNonExistence(timeout: 20), "the file is still being made")
        XCTAssertFalse(app.buttons["ניסיון נוסף"].exists, "the file was not made")
    }

    /// A page that is marked in the lesson is found again before the exam.
    @MainActor func testAMarkedPageIsFoundAgain() {
        launch()
        tap("library.new")
        write()
        strokes(1)
        taps = 0
        more("סימנייה")
        took(2, "a mark")
        more("עמוד חדש")
        taps = 0
        more("תוכן וסימניות")
        tap("contents.bookmark.1")
        took(3, "a marked page")
    }

    /// A line that should not be there goes with one tap, and comes back with one.
    @MainActor func testAStepBack() {
        launch()
        tap("library.new")
        write()
        strokes(1)
        taps = 0
        tap("tools.undo")
        strokes(0)
        tap("tools.redo")
        strokes(1)
        took(2, "back and forth")
    }

    /// A timer for the exercises of today, and the hand goes on writing under it.
    @MainActor func testStudyByTheClock() {
        launch()
        tap("library.new")
        taps = 0
        more("שעון לימוד")
        tap("timer.start")
        took(3, "a study timer")
        XCTAssertTrue(element("timer.card").waitForExistence(timeout: 5), "the timer is not over the page")
        write()
        strokes(1)
        XCTAssertTrue(element("timer.hold").exists, "the timer stopped when a line was written")
    }

    /// Lines that were written, one that was erased and one written after it: all the way back, and
    /// all the way there again.
    @MainActor func testAllTheWayBackAndThere() {
        launch()
        tap("library.new")
        write()
        strokes(1)
        write(at: 0.45)
        strokes(2)
        tap("tools.eraser")
        write(at: 0.45)
        strokes(1)
        tap("tools.ballPen")
        write(at: 0.6)
        strokes(2)
        for count in [1, 2, 1, 0] {
            tap("tools.undo")
            strokes(count)
        }
        for count in [1, 2, 1, 2] {
            tap("tools.redo")
            strokes(count)
        }
    }
}
