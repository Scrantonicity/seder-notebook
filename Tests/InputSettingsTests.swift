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
        #expect(InputSettings.isOn(InputSettings.showTips, in: defaults))
        // The tools are the app's own bar; Apple's tray is there for whoever asks for it.
        #expect(!InputSettings.isOn(InputSettings.systemTools, in: defaults))
    }

    @Test func aChoiceIsKeptUnderItsKey() throws {
        let defaults = try scratch()
        defaults.set(true, forKey: "input.fingerDraws")
        defaults.set(false, forKey: "input.twoFingerUndo")
        defaults.set(false, forKey: "input.threeFingerRedo")
        defaults.set(false, forKey: "input.showTips")
        defaults.set(true, forKey: "input.systemTools")
        #expect(InputSettings.isOn(InputSettings.systemTools, in: defaults))
        #expect(InputSettings.isOn(InputSettings.fingerDraws, in: defaults))
        #expect(!InputSettings.isOn(InputSettings.twoFingerUndo, in: defaults))
        #expect(!InputSettings.isOn(InputSettings.threeFingerRedo, in: defaults))
        #expect(!InputSettings.isOn(InputSettings.showTips, in: defaults))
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
        #expect(taps.map(\.numberOfTouchesRequired).sorted() == [2, 3, 4])

        // Ink that carries the angle of a pencil that is rolled between the fingers.
        if #available(iOS 17.5, *) {
            #expect(canvas.maximumSupportedContentVersion == .version3)
        }
    }
}
#endif
