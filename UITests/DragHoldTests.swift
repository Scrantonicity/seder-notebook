import XCTest

/// A check, not to be merged: how long a card is held before it moves, against what comes of it.
final class DragHoldTests: XCTestCase {
    @MainActor private func times(_ holding: Double, _ count: Int = 4) {
        continueAfterFailure = true
        var told: [String] = []
        for turn in 0..<count {
            let app = XCUIApplication()
            app.launchEnvironment["SEDER_SAMPLE"] = "subjects"
            app.launch()
            let all = app.descendants(matching: .any)["sideBar.all"].firstMatch
            _ = all.waitForExistence(timeout: 20)
            all.tap()
            let subjects = app.buttons.matching(NSPredicate(format: "identifier == 'sideBar.subject'"))
            let card = app.buttons["library.notebook"].firstMatch
            _ = card.waitForExistence(timeout: 20)
            sleep(3)
            let place = subjects.element(boundBy: turn % 2 == 0 ? 2 : 1)
            func labels() -> [String] { (0..<subjects.count).map { subjects.element(boundBy: $0).label } }
            let before = labels(), name = card.label, from = Date()
            card.press(forDuration: holding, thenDragTo: place, withVelocity: .slow, thenHoldForDuration: 3)
            let took = Date().timeIntervalSince(from)
            sleep(6)
            let menu = app.buttons["שינוי שם"].firstMatch.exists
            told.append("HOLD \(holding) turn \(turn) took \(Int(took)) menu \(menu) moved \(menu ? "no" : String(labels() != before)) card \(name) before \(before)")
            print(told.last!)
            app.terminate()
        }
        let text = XCTAttachment(string: told.joined(separator: "\n"))
        text.lifetime = .keepAlways
        add(text)
        XCTFail(told.joined(separator: " | "))
    }

    @MainActor func testShort() { times(0.8) }
    @MainActor func testAsNow() { times(3) }
    @MainActor func testLong() { times(8) }
}
