import XCTest

/// A check, not to be merged: how long a card is held before it moves, against what comes of it.
final class DragHoldTests: XCTestCase {
    @MainActor private func times(_ holding: Double, _ count: Int = 3, tried: String = "") {
        continueAfterFailure = true
        var told: [String] = []
        for turn in 0..<count {
            let app = XCUIApplication()
            app.launchEnvironment["SEDER_SAMPLE"] = "subjects"
            app.launchEnvironment["SEDER_TRIED"] = tried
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
            told.append("HOLD \(holding) \(tried) turn \(turn) took \(Int(took)) menu \(menu) moved \(menu ? "no" : String(labels() != before)) card \(name) before \(before)")
            print(told.last!)
            if menu {
                app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.9)).tap()
                sleep(2)
                told.append("closes \(!app.buttons["שינוי שם"].firstMatch.exists)")
            }
            app.terminate()
        }
        let text = XCTAttachment(string: told.joined(separator: "\n"))
        text.lifetime = .keepAlways
        add(text)
        XCTFail(told.joined(separator: " | "))
    }

    @MainActor func testNoSweep() { times(0.8, 5, tried: "nosweep") }
    @MainActor func testSmallMenu() { times(0.8, 5, tried: "smallmenu") }
    @MainActor func testNoSweepSmallMenu() { times(0.8, 5, tried: "nosweep smallmenu") }
    @MainActor func testBase() { times(0.8) }
    @MainActor func testNoOpens() { times(0.8, tried: "noopens") }
    @MainActor func testNoShape() { times(0.8, tried: "noshape") }
    @MainActor func testNeither() { times(0.8, tried: "neither") }

    /// The page strip, which has a menu and a drag too.
    @MainActor func testStrip() {
        continueAfterFailure = true
        var told: [String] = []
        for turn in 0..<3 {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTestDir"]
            app.launch()
            func at(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
            _ = at("library.new").waitForExistence(timeout: 20)
            at("library.new").tap()
            _ = at("canvas").waitForExistence(timeout: 20)
            for _ in 0..<2 {
                at("notebook.more").tap()
                _ = app.buttons["עמוד חדש"].firstMatch.waitForExistence(timeout: 10)
                app.buttons["עמוד חדש"].firstMatch.tap()
            }
            at("notebook.pages").tap()
            _ = at("strip.page.3").waitForExistence(timeout: 20)
            sleep(3)
            let from = Date()
            at("strip.page.3").press(forDuration: 0.8, thenDragTo: at("strip.page.1"), withVelocity: .slow, thenHoldForDuration: 3)
            let took = Date().timeIntervalSince(from)
            sleep(4)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.lifetime = .keepAlways
            add(shot)
            told.append("HOLD 0.8 strip turn \(turn) took \(Int(took)) menus \(app.collectionViews.count) buttons \(app.buttons.allElementsBoundByIndex.map(\.label).suffix(9))")
            print(told.last!)
            app.terminate()
        }
        XCTFail(told.joined(separator: " | "))
    }
}
