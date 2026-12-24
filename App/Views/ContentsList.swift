import SwiftUI

/// The contents of a notebook as one list: the pages the student marked, each with a name of
/// its own if it was given one, and then the tables of the PDFs. A tap goes to the page.
struct ContentsList: View {
    @Environment(NotebookStore.self) private var store
    let notebookID: UUID
    let canvas: CanvasHandle
    /// Goes to a page.
    let go: (UUID) -> Void
    @State private var tables: [(source: String, entries: [OutlineEntry])] = []
    /// What the student typed as headings.
    @State private var headings: [ContentsLine] = []
    /// The tables were read, so that there are none can be said.
    @State private var isRead = false
    /// The lines whose own lines are put away.
    @State private var closed: Set<Int> = []
    /// The bookmark being named, and what is typed.
    @State private var naming: UUID?
    @State private var name = ""

    var body: some View {
        let pages = store.notebook(notebookID)?.livePages ?? []
        let marked = PageLayout.strip(pages, onlyBookmarks: true)
        let lines = Contents.lines(tables, pages: pages)
        let sources = Contents.sources(pages)
        List {
            if !marked.isEmpty {
                Section("סימניות") {
                    ForEach(marked) { item in
                        row(item.page.bookmarkName ?? "עמוד \(item.number)", number: item.number, page: item.page, icon: "bookmark.fill") {
                            key("שם לסימנייה בעמוד \(item.number)", "pencil") {
                                (naming, name) = (item.page.id, item.page.bookmarkName ?? "")
                            }
                            .accessibilityIdentifier("contents.name.\(item.number)")
                        }
                        .accessibilityIdentifier("contents.bookmark.\(item.number)")
                    }
                }
            }
            if !headings.isEmpty { Section("כותרות שכתבת") { rows(headings, pages: pages) } }
            if !lines.isEmpty { Section("תוכן העניינים") { rows(lines, pages: pages) } }
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, Size.control)
        .overlay {
            if isRead && marked.isEmpty && lines.isEmpty && headings.isEmpty {
                Text("אין כאן עדיין סימניות או כותרות.")
                    .font(.app(.body))
                    .foregroundStyle(Color.text2)
                    .multilineTextAlignment(.center)
                    .padding(Space.s6)
                    .accessibilityIdentifier("contents.empty")
            }
        }
        .frame(minWidth: 320, idealWidth: 380, minHeight: 240, idealHeight: 560)
        .task(id: pages.map(\.id)) {
            headings = await Contents.headings(of: pages.map { ($0.id, store.files(notebook: notebookID, page: $0.id).url(.elements)) })
        }
        .task(id: sources) {
            var read: [(source: String, entries: [OutlineEntry])] = []
            for source in sources {
                read.append((source, await Contents.outline(of: store.sourceURL(notebook: notebookID, source: source))))
                guard !Task.isCancelled else { return }
            }
            (tables, isRead) = (read, true)
        }
        .alert("שם הסימנייה", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("שם", text: $name)
            // Kept here: by the time the button acts, the alert has taken `naming` away.
            Button("שמירה") { [naming] in if let naming { store.nameBookmark(name, page: naming, in: notebookID) } }
            Button("ביטול", role: .cancel) {}
        }
    }

    /// The lines of one table, each under the one it belongs to.
    private func rows(_ lines: [ContentsLine], pages: [Page]) -> some View {
        ForEach(Contents.shown(lines, closed: closed)) { line in
            row(line.title, number: line.number, page: pages.first { $0.id == line.page }) {
                if line.hasLines {
                    let isClosed = closed.contains(line.id)
                    key(isClosed ? "להראות מה שתחת \(line.title)" : "להסתיר מה שתחת \(line.title)",
                        isClosed ? "chevron.backward" : "chevron.down") {
                        if isClosed { closed.remove(line.id) } else { closed.insert(line.id) }
                    }
                }
            }
            .padding(.leading, CGFloat(line.level) * Space.s5)
            .accessibilityIdentifier("contents.line.\(line.id)")
        }
    }

    /// A line: the name, the page's number, and what can be done to the line at its end. A long
    /// press offers what the strip offers for that page.
    private func row(_ title: String, number: Int, page: Page?, icon: String? = nil, @ViewBuilder end: () -> some View) -> some View {
        HStack(spacing: 0) {
            Button { if let page { go(page.id) } } label: {
                HStack(spacing: Space.s2) {
                    if let icon { Image(systemName: icon).font(.iconSmall).foregroundStyle(Color.text2).accessibilityHidden(true) }
                    Text(title).font(.app(.body)).foregroundStyle(Color.text).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: Space.s3)
                    Text("\(number)").font(.app(.note)).monospacedDigit().foregroundStyle(Color.text3)
                        .accessibilityLabel("עמוד \(number)")
                }
                .frame(minHeight: Size.control)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            end()
        }
        .contextMenu {
            if let page {
                PageActions(store: store, canvas: canvas, notebookID: notebookID)
                    .buttons(PageLayout.stripMenu(for: page, pasting: store.clipboard != nil), on: [page.id])
            }
        }
    }

    private func key(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).labelStyle(.iconOnly).font(.iconSmall).foregroundStyle(Color.text2).modifier(TapTarget())
        }
        .buttonStyle(PressStyle())
    }
}
