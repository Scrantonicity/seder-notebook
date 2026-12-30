import XCTest

/// A probe, not to be merged (`InkProbe`): what PencilKit itself does with a stroke on its way. Each test only
/// writes down what it saw, as a line of the log that begins with MEASURE.
final class InkProbeTests: XCTestCase {
    @MainActor private func look(_ what: String, _ hand: String, marker: Bool = false) {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestDir", "probe", "-inkProbe", what, "-inkProbeTool", marker ? "marker" : "pen"]
        app.launch()
        let canvas = app.descendants(matching: .any)["probe.canvas"].firstMatch, log = app.descendants(matching: .any)["probe.log"].firstMatch
        XCTAssertTrue(canvas.waitForExistence(timeout: 20))
        sleep(2)
        func at(_ x: Double, _ y: Double) -> XCUICoordinate { canvas.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        switch hand {
        case "line": at(0.3, 0.4).press(forDuration: 0.1, thenDragTo: at(0.7, 0.5), withVelocity: 400, thenHoldForDuration: 1)
        case "tap": at(0.5, 0.5).tap()
        case "rest": at(0.5, 0.5).press(forDuration: 1)
        case "twoFingers": canvas.twoFingerTap()
        default: canvas.pinch(withScale: 1.5, velocity: 1)
        }
        if what.hasPrefix("suspend") {
            sleep(3)
            app.activate()
        }
        sleep(9)
        let words = log.exists ? log.label : "no log"
        print("MEASURE ink on its way, \(what), \(hand), \(marker ? "marker" : "pen"):\n\(words)\nMEASURE end")
        let note = XCTAttachment(string: words)
        (note.name, note.lifetime) = ("\(what) \(hand) \(marker)", .keepAlways)
        add(note)
    }

    @MainActor func testWhatALineTells() { look("plain", "line"); look("plain", "line", marker: true) }
    @MainActor func testWhatATapTells() { look("plain", "tap"); look("plain", "tap", marker: true); look("plain", "rest") }
    @MainActor func testWhatTwoFingersTell() { look("plain", "twoFingers"); look("plain", "pinch") }
    @MainActor func testTheDrawingIsSet() { look("setLift", "line"); look("setLift", "tap"); look("setDown", "line") }
    @MainActor func testTheCanvasLeavesTheWindow() { look("offLift", "line"); look("offLift", "tap"); look("offDown", "line") }
    @MainActor func testTheGestureIsTakenAway() { look("disableDown", "line") }
    @MainActor func testTheAppLeavesTheScreen() { look("suspendLift", "line"); look("suspendLift", "tap"); look("suspendDown", "line") }
}
