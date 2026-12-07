import SwiftUI

struct NotebookView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    let notebookID: UUID
    /// The page the student is on, as the canvas reports it. Nil until it first does.
    @State private var currentPage: UUID?
    @State private var canvas = CanvasHandle()
    @State private var export: ExportFile?
    @State private var stripOpen = false
    @State private var managing = false
    @State private var paperOpen = false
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
                              canvas: canvas, jump: $jump) { managing = true }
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
            // The pen tools belong to the canvas: back to it when what covered it is closed.
            .sheet(item: $export, onDismiss: { canvas.view?.showTools() }) { ShareSheet(url: $0.url) }
            .fullScreenCover(isPresented: $managing, onDismiss: { canvas.view?.showTools() }) {
                // The screenshot script shows it with two pages chosen.
                PageManager(notebookID: notebook.id, canvas: canvas,
                            chosen: Launch.sample == "manager" ? Set(pages.dropFirst().prefix(2).map(\.id)) : [])
                    .presented(with: store, thumbnails)
            }
            .onChange(of: paperOpen) { _, open in
                if !open { canvas.view?.showTools() }
            }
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
            if !pages.isEmpty {
                Button("נייר", systemImage: "doc.plaintext") { paperOpen = true }
                    .popover(isPresented: $paperOpen) {
                        PaperPopover(notebookID: notebook.id, pages: [pages[index].id])
                            .presented(with: store, thumbnails)
                    }
                    .accessibilityIdentifier("notebook.paper")
            }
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
        switch screen {
        case "strip":
            stripOpen = true
            // As after a tap on the first page in the strip: a way back to the page left.
            if let first = pages.first?.id {
                jump.jump(from: currentPage ?? store.notebook(notebookID)?.lastPage, to: first)
                canvas.view?.scroll(to: first, animated: false)
            }
        case "manager": managing = true
        case "paper": paperOpen = true
        default: break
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
