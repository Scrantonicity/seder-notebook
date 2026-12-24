import SwiftUI
import UIKit

/// Where a link inside the app leads: a notebook, found by its name, and then all of it or one of
/// its pages.
struct NotebookLinkSheet: View {
    @Environment(NotebookStore.self) private var store
    @AppStorage(Library.openedKey) private var openedLast = ""
    /// The place that was chosen, and its name for a link that has no letters yet. Nil: none was.
    let done: (NotebookLink?, String) -> Void
    @State private var name = ""

    private var notebooks: [Notebook] {
        let all = NotebookSwitcher.ordered(store.liveNotebooks, openedLast)
        return name.isEmpty ? all : all.filter { $0.title.localizedStandardContains(name) }
    }

    var body: some View {
        NavigationStack {
            List(notebooks) { notebook in
                // A board is one page: there is nothing more to choose.
                if notebook.isBoard {
                    Button { done(NotebookLink(notebook: notebook.id), notebook.title) } label: { row(notebook) }
                } else {
                    NavigationLink { pages(of: notebook) } label: { row(notebook) }
                }
            }
            .overlay { if notebooks.isEmpty { ContentUnavailableView("אין מחברת בשם הזה", systemImage: "magnifyingglass") } }
            .searchable(text: $name, placement: .navigationBarDrawer(displayMode: .always), prompt: "שם של מחברת")
            .navigationTitle("לאן הקישור מוביל?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("ביטול") { done(nil, "") } } }
        }
        .accessibilityIdentifier("text.link.places")
    }

    private func row(_ notebook: Notebook) -> some View {
        HStack(spacing: Space.s3) {
            if let page = notebook.livePages.first(where: { $0.id == notebook.opens() }) ?? notebook.livePages.first { picture(notebook, page) }
            VStack(alignment: .leading, spacing: Space.nudge) {
                Text(notebook.title).font(.app(.label, .medium)).foregroundStyle(Color.text).lineLimit(2)
                Text(Words.pages(notebook.pageCount)).font(.app(.small)).foregroundStyle(Color.text3)
            }
        }
    }

    private func pages(of notebook: Notebook) -> some View {
        List {
            Button("המחברת כולה") { done(NotebookLink(notebook: notebook.id), notebook.title) }
                .accessibilityIdentifier("text.link.whole")
            ForEach(Array(notebook.livePages.enumerated()), id: \.element.id) { at, page in
                Button { done(NotebookLink(notebook: notebook.id, page: page.id), "\(notebook.title), עמוד \(at + 1)") } label: {
                    HStack(spacing: Space.s3) {
                        picture(notebook, page)
                        Text("עמוד \(at + 1)").font(.app(.label)).foregroundStyle(Color.text)
                    }
                }
            }
        }
        .navigationTitle(notebook.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func picture(_ notebook: Notebook, _ page: Page) -> some View {
        PageThumbnail(notebook: notebook.id, page: page)
            .frame(width: Size.facePicture.width, height: Size.facePicture.height)
            .clipShape(RoundedRectangle(cornerRadius: Radius.small))
            .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Color(UIColor.pageEdge)) }
    }
}
