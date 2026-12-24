#if canImport(UIKit)
import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// What Shortcuts and Siri do in the app.
struct IntentsTests {
    private let store = NotebookStore(directory: tempDirectory())

    private func words(_ id: UUID) -> [String] {
        (store.notebook(id)?.livePages ?? []).flatMap { page in
            store.elements(notebook: id, page: page.id).compactMap { if case .text(let body) = $0.kind { body.string } else { nil } }
        }
    }

    @Test func aTextGoesOnAPageOfItsOwnAtTheEnd() throws {
        let notebook = store.create(title: "אלגברה"), first = try #require(notebook.livePages.first).id
        store.save(testInk(), notebook: notebook.id, page: first)
        #expect(store.add(text: "  שלום\nעולם ", to: notebook.id))
        #expect(words(notebook.id) == ["שלום\nעולם"])
        #expect(store.elements(notebook: notebook.id, page: first).isEmpty)
        #expect(store.notebook(notebook.id)?.livePages.count == 2)
        // It is on disk, for whoever opens the app next.
        let page = try #require(store.notebook(notebook.id)?.livePages.last).id
        #expect(NotebookStore(directory: store.directory).elements(notebook: notebook.id, page: page).count == 1)
    }

    @Test func aLongTextGoesOnAsManyPagesAsItNeedsAndLosesNoWord() throws {
        let notebook = store.create(title: "אלגברה")
        let text = (1...3000).map { "מילה\($0)" }.joined(separator: " ")
        #expect(store.add(text: text, to: notebook.id))
        let parts = words(notebook.id)
        #expect(parts.count > 2)
        #expect(parts.joined(separator: " ") == text)
        for page in store.notebook(notebook.id)?.livePages ?? [] {
            for element in store.elements(notebook: notebook.id, page: page.id) {
                #expect(CGRect(origin: .zero, size: page.size).contains(element.frame))
            }
        }
    }

    @Test func aRequestDoesNotReachALockedNotebookOrOneThatIsGone() throws {
        let open = store.create(title: "פתוחה"), locked = store.create(title: "נעולה"), gone = store.create(title: "נמחקה")
        try store.locks.setPassword("1234", hint: "", face: false)
        try store.locks.lock(notebooks: [locked.id])
        store.locks.closeAll()
        store.trashNotebook(gone.id)
        #expect(try store.answering(NotebookEntity(open, in: store)).id == open.id)
        #expect(throws: AskProblem.locked) { try store.answering(NotebookEntity(locked, in: store)) }
        #expect(throws: AskProblem.gone) { try store.answering(NotebookEntity(gone, in: store)) }
    }

    @Test func aReminderOfWhatIsOpenLeadsBackToTheNotebook() {
        let notebook = store.create(title: "אלגברה"), activity = NSUserActivity(activityType: Doorway.open)
        Doorway.tell(notebook, in: activity)
        #expect(activity.title == "אלגברה")
        #expect(Doorway.notebook(in: activity) == notebook.id)
        #expect(Doorway.notebook(in: NSUserActivity(activityType: Doorway.open)) == nil)
        // The iPad gives only the kinds the app says it has.
        guard Bundle.main.bundleIdentifier == "study.seder.notebook" else { return }
        #expect((Bundle.main.object(forInfoDictionaryKey: "NSUserActivityTypes") as? [String])?.contains(Doorway.open) == true)
    }
}
#endif
