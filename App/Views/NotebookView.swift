import SwiftUI

struct NotebookView: View {
    @Environment(NotebookStore.self) private var store
    let notebookID: UUID
    /// The page the student is on, as the canvas reports it. Nil until it first does.
    @State private var currentPage: UUID?
    @State private var canvas = CanvasHandle()
    @State private var export: ExportFile?
    @State private var stripOpen = false
    /// The way back after a jump through the page strip.
    @State private var jump = JumpBack()

    var body: some View {
        if let notebook = store.notebook(notebookID) {
            let pages = notebook.livePages
            let index = pages.firstIndex { $0.id == (currentPage ?? notebook.lastPage) } ?? 0
            // The strip is first: at the side where a right-to-left page starts.
            HStack(spacing: 0) {
                if stripOpen {
                    PageStrip(notebookID: notebook.id, pages: pages, current: pages.isEmpty ? nil : pages[index].id,
                              canvas: canvas, jump: $jump)
                        .containerRelativeFrame(.horizontal) { width, _ in PageLayout.stripWidth(in: width) }
                    Divider().ignoresSafeArea(edges: .bottom)
                }
                NotebookCanvas(store: store, notebookID: notebook.id, pages: pages, handle: canvas) {
                    currentPage = $0
                    jump.pageChanged(to: $0)
                }
                .id(notebook.id)
                .ignoresSafeArea(edges: .bottom)
                .overlay {
                    if pages.isEmpty {
                        ContentUnavailableView {
                            Label("אין כאן דפים", systemImage: "doc")
                        } actions: {
                            Button("דף חדש") { addPage(to: notebook, after: nil) }
                                .buttonStyle(KeyStyle(filled: true))
                                .accessibilityIdentifier("notebook.firstPage")
                        }
                    }
                }
                .overlay(alignment: .top) {
                    VStack(spacing: 8) {
                        // Slides are added in the middle of the notebook only after the ink is written.
                        ImportBanner(notebookID: notebook.id) { canvas.view?.flush() }
                            .animation(.default, value: store.imports[notebook.id]?.state)
                        wayBack(pages)
                    }
                    .padding(.top, 12)
                }
            }
                .task { await showSampleScreen(pages) }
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
                Button("עמוד קודם", systemImage: "chevron.backward") {
                    canvas.view?.scroll(to: pages[index - 1].id, animated: true)
                }
                .disabled(index == 0)
                VStack(spacing: 0) {
                    Text(notebook.title).font(.headline).lineLimit(1)
                    Text(pages.isEmpty ? "אין דפים" : "עמוד \(index + 1) מתוך \(pages.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Button("עמוד הבא", systemImage: "chevron.forward") {
                    canvas.view?.scroll(to: pages[index + 1].id, animated: true)
                }
                .disabled(index >= pages.count - 1)
            }
            .labelStyle(.iconOnly)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("דפים", systemImage: "square.grid.2x2") { stripOpen.toggle() }
                .symbolVariant(stripOpen ? .fill : .none)
                .accessibilityAddTraits(stripOpen ? .isSelected : [])
                .accessibilityIdentifier("notebook.pages")
            Button("עמוד חדש", systemImage: "doc.badge.plus") {
                addPage(to: notebook, after: pages.isEmpty ? nil : pages[index].id)
            }
            .accessibilityIdentifier("notebook.addPage")
            if !pages.isEmpty { paperMenu(notebook, page: pages[index]) }
            Button("ייצוא ל־PDF", systemImage: "square.and.arrow.up") {
                canvas.view?.flush() // the export reads the ink from disk
                do {
                    export = ExportFile(url: try PDFExport.write(notebook, store: store))
                } catch {
                    store.lastError = "ה־PDF לא נוצר: \(error.localizedDescription)"
                }
            }
        }
        // Last, so it sits at the far end of the bar.
        ToolbarItem(placement: .topBarTrailing) { SaveChip(notebookID: notebook.id) }
    }

    private func addPage(to notebook: Notebook, after page: UUID?) {
        canvas.view?.flush() // the ink goes to disk in the layout it was drawn in
        if let added = store.addPage(to: notebook.id, after: page) {
            canvas.view?.scroll(to: added, animated: true)
        }
    }

    /// The screenshot script names the screen it wants (`Launch.sample`).
    private func showSampleScreen(_ pages: [Page]) async {
        guard let screen = Launch.sample, screen != "notebook" else { return }
        try? await Task.sleep(for: .seconds(1)) // the canvas has its size by now
        stripOpen = true
        // As after a tap on the first page in the strip: a way back to the page left.
        if screen == "strip", let first = pages.first?.id {
            jump.jump(from: currentPage ?? store.notebook(notebookID)?.lastPage, to: first)
            canvas.view?.scroll(to: first, animated: false)
        }
    }

    /// After a jump through the strip: one tap back to where the student was.
    @ViewBuilder private func wayBack(_ pages: [Page]) -> some View {
        if let origin = jump.origin, let index = pages.firstIndex(where: { $0.id == origin }) {
            Button {
                jump = JumpBack()
                canvas.view?.scroll(to: origin, animated: true)
            } label: {
                Label("חזרה לעמוד \(index + 1)", systemImage: "arrow.backward")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 8))
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.13)) }
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("notebook.wayBack")
        }
    }

    /// The paper of the page on screen; a choice applies to every page, as in build 0.1,
    /// until the paper popover (per page) replaces this menu.
    private func paperMenu(_ notebook: Notebook, page: Page) -> some View {
        Menu("נייר", systemImage: "doc.plaintext") {
            Picker("סוג", selection: Binding(get: { page.paper }, set: {
                store.setPaper($0, color: page.paperColor, pages: nil, in: notebook.id)
            })) {
                ForEach(Paper.allCases) { Text($0.title).tag($0) }
            }
            Picker("צבע", selection: Binding(get: { page.paperColor }, set: {
                store.setPaper(page.paper, color: $0, pages: nil, in: notebook.id)
            })) {
                ForEach(PaperColor.allCases) { Text($0.title).tag($0) }
            }
        }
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
