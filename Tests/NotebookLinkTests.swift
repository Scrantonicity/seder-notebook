import Foundation
import Testing
@testable import SederNotebook

/// Letters that lead to a notebook or to one of its pages.
@MainActor
struct NotebookLinkTests {
    @Test func aLinkIsReadFromTheAddressItIsKeptAs() throws {
        for link in [NotebookLink(notebook: UUID()), NotebookLink(notebook: UUID(), page: UUID())] {
            #expect(NotebookLink(try #require(URL(string: link.address))) == link)
        }
        for other in ["https://example.com/a", "tel:031234567", "seder-notebook://somewhere"] {
            #expect(NotebookLink(try #require(URL(string: other))) == nil, "\(other)")
        }
    }

    @Test func aLinkToWhatIsGoneSaysSo() throws {
        let store = NotebookStore(directory: tempDirectory())
        let notebook = store.create(title: "חדו״א"), first = try #require(notebook.livePages.first?.id)
        #expect(NotebookLink(notebook: notebook.id).trouble(among: store.liveNotebooks) == nil)
        #expect(NotebookLink(notebook: notebook.id, page: first).trouble(among: store.liveNotebooks) == nil)
        let page = NotebookLink(notebook: notebook.id, page: UUID()).trouble(among: store.liveNotebooks)
        let whole = NotebookLink(notebook: UUID()).trouble(among: store.liveNotebooks)
        #expect(page != nil)
        #expect(whole != nil && whole != page)
    }
}
