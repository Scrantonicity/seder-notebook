import SwiftUI

struct NotebookView: View {
    @Environment(NotebookStore.self) private var store
    let notebookID: UUID
    @State private var pageIndex = 0
    @State private var export: ExportFile?

    var body: some View {
        if let notebook = store.notebook(notebookID), !notebook.livePages.isEmpty {
            let pages = notebook.livePages
            let index = min(pageIndex, pages.count - 1)
            PageCanvas(notebookID: notebook.id, page: pages[index], store: store)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(notebook.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar(notebook, pages: pages, index: index) }
                .sheet(item: $export) { ShareSheet(url: $0.url) }
        } else {
            ContentUnavailableView("המחברת לא נמצאה", systemImage: "questionmark.folder")
        }
    }

    @ToolbarContentBuilder
    private func toolbar(_ notebook: Notebook, pages: [Page], index: Int) -> some ToolbarContent {
        ToolbarItemGroup(placement: .principal) {
            HStack(spacing: 12) {
                Button("עמוד קודם", systemImage: "chevron.backward") { pageIndex = index - 1 }
                    .disabled(index == 0)
                VStack(spacing: 0) {
                    Text(notebook.title).font(.headline).lineLimit(1)
                    Text("עמוד \(index + 1) מתוך \(pages.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Button("עמוד הבא", systemImage: "chevron.forward") { pageIndex = index + 1 }
                    .disabled(index == pages.count - 1)
            }
            .labelStyle(.iconOnly)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("עמוד חדש", systemImage: "doc.badge.plus") {
                store.addPage(to: notebook.id, after: pages[index].id)
                pageIndex = index + 1
            }
            paperMenu(notebook, page: pages[index])
            Button("ייצוא ל־PDF", systemImage: "square.and.arrow.up") {
                do {
                    export = ExportFile(url: try PDFExport.write(notebook, store: store))
                } catch {
                    store.lastError = "ה־PDF לא נוצר: \(error.localizedDescription)"
                }
            }
        }
    }

    private func paperMenu(_ notebook: Notebook, page: Page) -> some View {
        Menu("נייר", systemImage: "doc.plaintext") {
            Picker("סוג", selection: binding(notebook, page, \.paper)) {
                ForEach(Paper.allCases) { Text($0.title).tag($0) }
            }
            Picker("צבע", selection: binding(notebook, page, \.paperColor)) {
                ForEach(PaperColor.allCases) { Text($0.title).tag($0) }
            }
        }
    }

    /// The paper of the page on screen; a choice applies to every page, as in build 0.1,
    /// until the paper popover (per page) replaces this menu.
    private func binding<T>(_ notebook: Notebook, _ page: Page, _ key: WritableKeyPath<Page, T>) -> Binding<T> {
        Binding(
            get: { (store.notebook(notebook.id)?.pages.first { $0.id == page.id } ?? page)[keyPath: key] },
            set: { value in
                guard var current = store.notebook(notebook.id) else { return }
                for i in current.pages.indices { current.pages[i][keyPath: key] = value }
                store.update(current)
            }
        )
    }
}

struct ExportFile: Identifiable {
    let url: URL
    var id: URL { url }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
