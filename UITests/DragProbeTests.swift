import XCTest

/// A measure, run by hand: the same press and drag on the app's things and on plain ones, by turns on one machine.
final class DragProbeTests: XCTestCase {
    private struct Turn { let name: String, sample: String, plain: Bool, from: String, to: String }
    private static let turns = [
        Turn(name: "manager", sample: "manager", plain: false, from: "manager.page.4", to: "manager.page.1"),
        Turn(name: "swiftui", sample: "library", plain: true, from: "plain.swiftui", to: "plain.drop"),
        Turn(name: "uikit", sample: "library", plain: true, from: "plain.uikit", to: "plain.drop"),
        Turn(name: "card", sample: "subjects", plain: false, from: "library.notebook", to: "sideBar.subject"),
        Turn(name: "swiftui.menu", sample: "library", plain: true, from: "plain.swiftui.menu", to: "plain.drop"),
        Turn(name: "uikit.menu", sample: "library", plain: true, from: "plain.uikit.menu", to: "plain.drop"),
    ]

    @MainActor func testEveryWayByTurns() throws { try run(rounds: 4, holds: [0.8, 3.0]) }

    /// The same drag with the app's own thread stopped as it begins, and a finger that waits for it or does not.
    @MainActor func testAThreadThatStopsAsTheDragBegins() {
        let file = "/tmp/drag-probe.txt"
        var results: [String: String] = [:]
        for round in 1...5 {
            for turn in Self.turns where !turn.plain {
                for (stall, waits) in round.isMultiple(of: 2) ? [(5.0, 9.0), (5.0, 3.0), (0.0, 3.0)] : [(0.0, 3.0), (5.0, 3.0), (5.0, 9.0)] {
                    FileManager.default.createFile(atPath: file, contents: nil)
                    let app = XCUIApplication()
                    app.launchEnvironment = ["SEDER_SAMPLE": turn.sample, "SEDER_PROBE": file, "SEDER_PROBE_STALL": "\(stall)"]
                    app.launch()
                    if turn.name == "card" { app.descendants(matching: .any)["sideBar.all"].firstMatch.tap() }
                    let from = turn.name == "card" ? app.buttons[turn.from].firstMatch : app.descendants(matching: .any)[turn.from].firstMatch
                    let to = turn.name == "card" ? app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS 'שיטות מחקר'", turn.to)).firstMatch
                        : app.descendants(matching: .any)[turn.to].firstMatch
                    guard from.waitForExistence(timeout: 60), to.waitForExistence(timeout: 20) else { print("PROBE \(turn.name) is not on the screen"); continue }
                    sleep(2)
                    from.press(forDuration: 3, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: waits)
                    sleep(4)
                    let said = (try? String(contentsOfFile: file, encoding: .utf8)) ?? "no file"
                    let worked = said.contains(" drop")
                    results["\(turn.name), stopped \(stall), waits \(waits)", default: ""] += worked ? "1" : "0"
                    print("PROBE \(worked ? "WORKED" : "FAILED") \(turn.name), stopped \(stall), waits \(waits), round \(round): \(said.split(separator: "\n").joined(separator: " | "))")
                    app.terminate()
                }
            }
        }
        for (what, all) in results.sorted(by: { $0.key < $1.key }) { print("PROBE SUM \(what): \(all)") }
    }

    @MainActor private func run(rounds: Int, holds: [Double]) throws {
        let file = "/tmp/drag-probe.txt"
        var results: [String: [String]] = [:]
        let began = ProcessInfo.processInfo.systemUptime
        rounds: for round in 1...rounds {
            for hold in round.isMultiple(of: 2) ? holds.reversed() : holds {
                for turn in Self.turns {
                    if ProcessInfo.processInfo.systemUptime - began > 50 * 60 { break rounds }
                    FileManager.default.createFile(atPath: file, contents: nil)
                    let app = XCUIApplication()
                    app.launchEnvironment = ["SEDER_SAMPLE": turn.sample, "SEDER_PROBE": file]
                    if turn.plain { app.launchEnvironment["SEDER_PROBE_PLAIN"] = "1" }
                    app.launch()
                    if turn.name == "card" { app.descendants(matching: .any)["sideBar.all"].firstMatch.tap() }
                    let from = turn.name == "card" ? app.buttons[turn.from].firstMatch : app.descendants(matching: .any)[turn.from].firstMatch
                    let to = turn.name == "card" ? app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS 'שיטות מחקר'", turn.to)).firstMatch
                        : app.descendants(matching: .any)[turn.to].firstMatch
                    guard from.waitForExistence(timeout: 60), to.waitForExistence(timeout: 20) else {
                        print("PROBE \(turn.name) is not on the screen")
                        continue
                    }
                    for go in 1...3 {
                        let before = (try? String(contentsOfFile: file, encoding: .utf8))?.count ?? 0
                        from.press(forDuration: hold, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 2)
                        sleep(2)
                        let said = String(((try? String(contentsOfFile: file, encoding: .utf8)) ?? "no file").dropFirst(before))
                        let worked = said.contains(" drop")
                        results["\(turn.name), held \(hold), drag \(go)", default: []].append(worked ? "1" : "0")
                        print("PROBE \(worked ? "WORKED" : "FAILED") \(turn.name), held \(hold), round \(round), drag \(go): \(said.split(separator: "\n").joined(separator: " | "))")
                        if !worked { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.985)).tap() } // a menu that stayed open
                    }
                    app.terminate()
                }
            }
        }
        for (what, all) in results.sorted(by: { $0.key < $1.key }) { print("PROBE SUM \(what): \(all.joined())") }
    }
}
