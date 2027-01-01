#if canImport(UIKit)
import PencilKit
import Testing
import UIKit
@testable import SederNotebook

/// The faster way from the pencil to the screen: off until it is chosen, and off again after an app that ended with it.
@MainActor
struct QuickInkTests {
    @Test func itIsOffUntilABuildOnTrialChoseIt() throws {
        let defaults = try #require(UserDefaults(suiteName: "quick-\(UUID().uuidString)"))
        #expect(!QuickInk.isChosen(in: defaults, isAsked: true))
        defaults.set(QuickInk.on, forKey: QuickInk.key)
        #expect(QuickInk.isChosen(in: defaults, isAsked: true) && !QuickInk.isChosen(in: defaults, isAsked: false))
        defaults.set(QuickInk.ended, forKey: QuickInk.key)
        #expect(!QuickInk.isChosen(in: defaults, isAsked: true))
    }

    @Test func aBuildForOutsideTheTeamHasNoTrial() {
        #expect(QuickInk.isTrial(receipt: "sandboxReceipt", address: "https://example.org"))
        for address in [nil, ""] { #expect(!QuickInk.isTrial(receipt: "sandboxReceipt", address: address)) }
        #expect(!QuickInk.isTrial(receipt: "receipt", address: "https://example.org"))
    }

    @Test func anAppThatEndedWithItOnBeginsWithItOff() throws {
        let defaults = try #require(UserDefaults(suiteName: "quick-\(UUID().uuidString)")), folder = tempDirectory()
        defaults.set(QuickInk.on, forKey: QuickInk.key)
        // It ended in order: nothing is left, or only the place.
        QuickInk.afterLaunch(in: defaults, folder: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        QuickInk.afterLaunch(in: defaults, folder: folder)
        #expect(defaults.string(forKey: QuickInk.key) == QuickInk.on)
        // And in the middle: once. Whoever turns it on again has it on.
        try Data().write(to: folder.appending(path: "one"))
        QuickInk.afterLaunch(in: defaults, folder: folder)
        #expect(defaults.string(forKey: QuickInk.key) == QuickInk.ended)
        defaults.set(QuickInk.on, forKey: QuickInk.key)
        QuickInk.afterLaunch(in: defaults, folder: folder)
        #expect(defaults.string(forKey: QuickInk.key) == QuickInk.on)
    }
}

/// The link itself. Apart from the rest: were it to end the app, the suite that ended would say so by its name.
@MainActor @Suite(.serialized, .enabled(if: QuickInk.isAsked))
struct QuickInkLinkTests {
    private func window() throws -> UIWindow {
        let window = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        window.isHidden = false
        return window
    }

    private func files(in folder: URL) -> Int { (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.count ?? 0 }

    @Test func itRunsAndTheFileThatTellsOfItComesAndGoes() async throws {
        let window = try window(), folder = tempDirectory(), quick = QuickInk(folder: folder), other = QuickInk(folder: folder)
        defer { window.isHidden = true }
        quick.run(true, for: window)
        other.run(true, for: window)
        #expect(quick.isOn && files(in: folder) == 2)
        try await Task.sleep(for: .milliseconds(200)) // some frames
        quick.run(false, for: window)
        #expect(!quick.isOn && files(in: folder) == 1) // the other still runs
        other.run(false, for: window)
        #expect(files(in: folder) == 0)
    }

    /// A page runs it while it is on the screen, and what is written meanwhile is in the drawing and in the file.
    @Test func aPageRunsItAndKeepsWhatIsWritten() async throws {
        let store = NotebookStore(directory: tempDirectory()), notebook = store.create(title: "סטטיסטיקה א")
        let defaults = try #require(UserDefaults(suiteName: "quick-\(UUID().uuidString)"))
        defaults.set(false, forKey: InputSettings.fingerDraws)
        let tools = ToolState(defaults: defaults, notebook: notebook.id), handle = CanvasHandle(), window = try window()
        let view = NotebookCanvasView(store: store, notebookID: notebook.id, settings: defaults)
        (view.handle, view.tools) = (handle, tools)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        window.addSubview(view)
        defer { window.isHidden = true }
        view.layoutIfNeeded()
        #expect(!view.quick.isOn)
        defaults.set(QuickInk.on, forKey: QuickInk.key)
        try await until {
            view.showTools() // as when the settings are closed
            return view.quick.isOn
        }
        let hand = Writer(view.paper)
        hand.write(at: 300)
        #expect(view.paper.drawing.strokes.count == 1 && view.quick.isOn)
        view.flush()
        #expect(NotebookStore(directory: store.directory).drawing(notebook: notebook.id, page: notebook.pages[0].id).strokes.count == 1)
        view.removeFromSuperview()
        #expect(!view.quick.isOn)
    }
}
#endif
