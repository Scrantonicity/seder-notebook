import SwiftUI
import UniformTypeIdentifiers

/// What is done to pages as pages, from the strip, the page manager or the keyboard. The ink
/// on the canvas goes to disk first: a page's files are what is copied, cleared and turned.
/// All of it can be taken back (`NotebookStore.lastTrashed`).
struct PageActions {
    let store: NotebookStore
    let canvas: CanvasHandle
    let notebookID: UUID

    /// Does it to the pages, and goes to the page that came of it when there is one to go to.
    func callAsFunction(_ action: PageLayout.StripAction, on pages: [UUID]) {
        canvas.view?.flush()
        switch action {
        case .bookmark, .unbookmark:
            for page in pages { store.setBookmark(action == .bookmark, page: page, in: notebookID) }
        case .blankAfter: go(to: store.addBlankPages(to: notebookID, after: pages).first)
        case .copy: store.copyPages(pages, in: notebookID)
        case .cut: store.cutPages(pages, in: notebookID)
        case .paste: go(to: store.pastePages(after: pages.last, in: notebookID).first)
        case .duplicate: store.duplicatePages(pages, in: notebookID)
        case .turn: store.turnPages(pages, in: notebookID)
        case .clear: store.clearPages(pages, in: notebookID)
        case .trash: store.trashPages(pages, in: notebookID)
        }
    }

    private func go(to page: UUID?) {
        if let page { canvas.view?.scroll(to: page, animated: true) }
    }

    /// The choices of a menu, for one page or several.
    func buttons(_ actions: [PageLayout.StripAction], on pages: [UUID]) -> some View {
        ForEach(actions, id: \.self) { action in
            Button(action.key.title, icon: action.key.icon, role: action == .trash ? .destructive : nil) { self(action, on: pages) }
        }
    }
}

/// A page on its way to another place in its notebook, or to a notebook that is open beside it.
enum PageDrag {
    static let mark = "study.seder.notebook.page"

    static func provider(_ pages: [UUID], in notebook: UUID) -> NSItemProvider {
        let provider = NSItemProvider(object: (pages.first ?? notebook).uuidString as NSString)
        let data = Data(Library.dragText([notebook] + pages).utf8)
        provider.registerDataRepresentation(forTypeIdentifier: mark, visibility: .ownProcess) { done in
            done(data, nil)
            return nil
        }
        return provider
    }

    static func holds(_ providers: [NSItemProvider]) -> Bool { providers.contains { $0.registeredTypeIdentifiers.contains(mark) } }

    /// The pages that were let go, and the notebook they come from.
    static func take(_ providers: [NSItemProvider], then bring: @escaping @MainActor ([UUID], _ from: UUID) -> Void) -> Bool {
        guard let provider = providers.first(where: { $0.registeredTypeIdentifiers.contains(mark) }) else { return false }
        _ = provider.loadDataRepresentation(forTypeIdentifier: mark) { data, _ in
            let ids = Library.notebooks(inDrag: String(decoding: data ?? Data(), as: UTF8.self))
            guard ids.count > 1 else { return }
            Task { @MainActor in
                NotebookCanvasView.flushAll() // a page is copied from its file
                bring(Array(ids.dropFirst()), ids[0])
            }
        }
        return true
    }
}

/// A page as a place to drop dragged pages on.
struct PageDrop: DropDelegate {
    let page: UUID
    @Binding var dragged: UUID?
    @Binding var target: UUID?
    let move: () -> Void
    /// Pages that come from the strip of the other notebook on the screen.
    let bring: @MainActor ([UUID], _ from: UUID) -> Void

    func validateDrop(info: DropInfo) -> Bool { dragged != nil || PageDrag.holds(info.itemProviders(for: [.text])) }
    func dropEntered(info: DropInfo) { target = page; DragProbe.note("over") }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: dragged == nil ? .copy : .move) }

    func dropExited(info: DropInfo) {
        if target == page { target = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        DragProbe.note("drop")
        defer { (dragged, target) = (nil, nil) }
        guard dragged != nil else { return PageDrag.take(info.itemProviders(for: [.text]), then: bring) }
        move()
        return true
    }
}
