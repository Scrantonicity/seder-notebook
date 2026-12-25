import Foundation
import Testing
@testable import SederNotebook

/// How the student writes and what a tap with fingers does: what holds before they chose,
/// and what each choice means to the canvas.
@MainActor
struct InputSettingsTests {
    /// Choices of this test alone.
    private func scratch() throws -> UserDefaults {
        let name = "input-settings-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func beforeTheStudentChoseOnlyThePencilWritesAndTheTapsWork() throws {
        let defaults = try scratch()
        #expect(!InputSettings.isOn(InputSettings.fingerDraws, in: defaults))
        #expect(InputSettings.isOn(InputSettings.twoFingerUndo, in: defaults))
        #expect(InputSettings.isOn(InputSettings.threeFingerRedo, in: defaults))
        // The tools are the app's own bar; Apple's tray is there for whoever asks for it.
        #expect(!InputSettings.isOn(InputSettings.systemTools, in: defaults))
        // The pages are one scroll, a pinch zooms, and the iPad locks as it is set to.
        #expect(!InputSettings.isOn(InputSettings.onePage, in: defaults))
        #expect(!InputSettings.isOn(InputSettings.stayAwake, in: defaults))
        #expect(InputSettings.isOn(InputSettings.pinchZoom, in: defaults))
        // One tap takes back, and a finger that rests opens the menu.
        #expect(!InputSettings.isOn(InputSettings.tapsTwice, in: defaults) && !InputSettings.isOn(InputSettings.restOpensWindow, in: defaults))
        #expect(InputSettings.isOn(InputSettings.fourFingerFocus, in: defaults))
        #expect(InputSettings.isOn(InputSettings.turnAnimation, in: defaults))
        #expect(!InputSettings.isOn(InputSettings.statusBar, in: defaults))
    }

    @Test func aTipIsSaidOnceUntilItIsAskedForAgain() throws {
        let defaults = try scratch()
        #expect(!Tip.anyTold(in: defaults))
        #expect(Tip.text.first(in: defaults) != nil)
        #expect(Tip.text.first(in: defaults) == nil)
        #expect(Tip.anyTold(in: defaults))
        // Two fingers are not told of when their tap is off.
        defaults.set(false, forKey: InputSettings.twoFingerUndo)
        #expect(Tip.undo.first(in: defaults) == nil)
        Tip.startAgain(in: defaults)
        #expect(Tip.text.first(in: defaults) != nil)
    }

    @Test func aFingerIsAskedAboutUntilAPencilCameOrTheStudentChose() throws {
        let defaults = try scratch()
        #expect(InputSettings.asksWhatWrites(in: defaults))
        defaults.set(true, forKey: InputSettings.pencilSeen)
        #expect(!InputSettings.asksWhatWrites(in: defaults))
        for choice in [true, false] {
            let other = try scratch()
            other.set(choice, forKey: InputSettings.fingerDraws)
            #expect(!InputSettings.asksWhatWrites(in: other))
        }
    }

    @Test func aChoiceIsKeptUnderItsKey() throws {
        let defaults = try scratch()
        defaults.set(true, forKey: "input.fingerDraws")
        defaults.set(false, forKey: "input.twoFingerUndo")
        defaults.set(false, forKey: "input.threeFingerRedo")
        defaults.set(true, forKey: "input.systemTools")
        #expect(InputSettings.isOn(InputSettings.systemTools, in: defaults))
        #expect(InputSettings.isOn(InputSettings.fingerDraws, in: defaults))
        #expect(!InputSettings.isOn(InputSettings.twoFingerUndo, in: defaults))
        #expect(!InputSettings.isOn(InputSettings.threeFingerRedo, in: defaults))
    }
}

#if canImport(UIKit)
import PencilKit
import UIKit

extension InputSettingsTests {
    @Test func fingerSettingMapsToDrawingPolicy() {
        // Off: the pencil writes, a finger scrolls and zooms. On: a finger writes too.
        // Off must hold whatever the iPad's own finger-drawing preference says.
        #expect(InputSettings.drawingPolicy(fingerDraws: false) == .pencilOnly)
        #expect(InputSettings.drawingPolicy(fingerDraws: true) == .anyInput)
    }

    @Test func thePencilsOwnGesturesAreOnlyReadAndSaidInWords() {
        #expect(InputSettings.words(for: .switchEraser) == "מעבר למחק")
        #expect(InputSettings.words(for: .switchPrevious) == "מעבר לכלי הקודם")
        #expect(InputSettings.words(for: .showColorPalette) == "לוח הצבעים")
        #expect(InputSettings.words(for: .showInkAttributes) == "עובי הקו")
        #expect(InputSettings.words(for: .ignore) == "כבוי")
        if #available(iOS 17.5, *) {
            #expect(InputSettings.words(for: .showContextualPalette) == "לוח הכלים")
            #expect(InputSettings.words(for: .runSystemShortcut) == "קיצור דרך")
        }
        // A choice a later system adds is not guessed at.
        #expect(UIPencilPreferredAction(rawValue: 99).map(InputSettings.words) == "לפי הגדרות האייפד")
    }

    /// A double tap and a squeeze do what the iPad's own settings say, with the app's tools:
    /// the setting is read and never overridden. Off, a shortcut the iPad runs itself, and a
    /// choice this build does not know ask nothing of the tools.
    @Test func thePencilsGesturesAskOfTheToolsWhatTheIPadsSettingsSay() {
        #expect(InputSettings.ask(for: .switchEraser) == .eraser)
        #expect(InputSettings.ask(for: .switchPrevious) == .lastTool)
        #expect(InputSettings.ask(for: .showColorPalette) == .options)
        #expect(InputSettings.ask(for: .showInkAttributes) == .options)
        #expect(InputSettings.ask(for: .ignore) == .nothing)
        if #available(iOS 17.5, *) {
            #expect(InputSettings.ask(for: .showContextualPalette) == .palette)
            #expect(InputSettings.ask(for: .runSystemShortcut) == .nothing)
        }
        #expect(UIPencilPreferredAction(rawValue: 99).map(InputSettings.ask) == .nothing)
        // What each does is said in the settings in a short line with no mark at its end.
        let lines = [PencilAsk.nothing, .eraser, .lastTool, .options, .palette].map(\.does)
        #expect(Set(lines).count == lines.count)
        for line in lines { #expect(!line.isEmpty && !line.hasSuffix(".") && !line.contains("!")) }
    }

    @Test func theCanvasFollowsTheChoicesAndTakesThePencilsRoll() throws {
        let defaults = UserDefaults.standard
        defer { defaults.removeObject(forKey: InputSettings.fingerDraws) }
        let store = NotebookStore(directory: tempDirectory())
        let notebook = store.create(title: "סטטיסטיקה א")

        defaults.set(true, forKey: InputSettings.fingerDraws)
        let view = NotebookCanvasView(store: store, notebookID: notebook.id)
        let canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first)
        #expect(canvas.drawingPolicy == .anyInput)

        // Changed in the settings while the notebook is open: taken up when the sheet closes.
        defaults.set(false, forKey: InputSettings.fingerDraws)
        view.showTools()
        #expect(canvas.drawingPolicy == .pencilOnly)

        // Taps with two, three and four fingers, of fingers only: a resting pencil is no finger.
        let taps = (canvas.gestureRecognizers ?? []).compactMap { $0 as? UITapGestureRecognizer }
            .filter { $0.allowedTouchTypes == [NSNumber(value: UITouch.TouchType.direct.rawValue)] }
        // One finger follows a link of a diary.
        #expect(taps.map(\.numberOfTouchesRequired).sorted() == [1, 2, 3, 4])

        // Ink that carries the angle of a pencil that is rolled between the fingers.
        if #available(iOS 17.5, *) {
            #expect(canvas.maximumSupportedContentVersion == .ours && PKContentVersion.ours.rawValue >= PKContentVersion.version3.rawValue)
        }
    }
}
#endif
