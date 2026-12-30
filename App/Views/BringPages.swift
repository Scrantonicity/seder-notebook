import SwiftUI

/// Brings pages into the notebook on screen from outside it: files, a scan of paper, a template for
/// the page the student is on. The key for more asks; the page that waited stays the last one.
struct BringPages: ViewModifier {
    enum Source { case file, scan, template }

    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(\.bringing) private var bringing
    let notebookID: UUID
    /// The page on screen; nil in a notebook with none.
    let page: Page?
    let canvas: CanvasHandle
    @Binding var asked: Source?
    @State private var picked: PickedFiles?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: asks(.template), onDismiss: back) {
                if let page {
                    TemplatePicker(style: page.style) { style in change(page) { $0 = style } }.presented(with: store, thumbnails)
                }
            }
            .fileImporter(isPresented: asks(.file), allowedContentTypes: PickedFile.pages, allowsMultipleSelection: true) { result in
                canvas.view?.flush()
                if case .success(let urls) = result { Task { await bring(urls) } }
            }
            .task {
                guard let screen = Launch.sample, screen == "import-refused-here" else { return }
                try? await Task.sleep(for: .seconds(1)) // the notebook is on the screen by now
                await bring(Launch.files(for: screen))
            }
            .sheet(item: $picked, onDismiss: back) { files in
                ImportSheet(picked: files, target: .existing, after: page?.id, way: "חזרה למחברת", isBusy: bringing) { _ in
                    if case .running = store.imports[notebookID]?.state { letWait() }
                }
                    .presented(with: store, thumbnails)
            }
            .fullScreenCover(isPresented: asks(.scan), onDismiss: back) {
                DocumentScanner { pages in
                    asked = nil
                    add(pages)
                }
                .ignoresSafeArea()
            }
    }

    private func bring(_ urls: [URL]) async {
        let files = await PickedFiles.open(urls, ours: false, from: notebookID)
        // A sheet of no files has nothing to ask.
        if !files.files.isEmpty { picked = files } else if let refusal = files.refusal { say(refusal) }
    }

    /// Over the open notebook, where the library's message is not seen, and once the screen that
    /// is closing has gone: a message asked for before that may not be shown.
    private func say(_ trouble: String) {
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            canvas.objects.trouble = trouble
        }
    }

    private func asks(_ source: Source) -> Binding<Bool> {
        Binding(get: { asked == source }, set: { if !$0, asked == source { asked = nil } })
    }

    /// The page takes another paper, with one step back.
    private func change(_ page: Page, _ change: (inout PageStyle) -> Void) {
        let before = store.notebook(notebookID)?.pages ?? []
        store.restyle([page.id], in: notebookID, oneFamily: true, change)
        store.offerPaperBack(to: before, in: notebookID)
    }

    private func add(_ pages: [UIImage]?) {
        guard let pages else { return say("הסריקה לא הצליחה.") }
        guard !pages.isEmpty else { return }
        do {
            let file = try scanPDF(pages)
            defer { try? FileManager.default.removeItem(at: file) } // the notebook has its own copy
            canvas.view?.flush()
            try store.importPDF(at: file, joining: notebookID, after: page?.id, options: ImportOptions(title: "", margin: .none, blankAfterEach: false))
            letWait()
        } catch {
            say(error.localizedDescription)
        }
    }

    private func letWait() { if let page { store.letWait(page.id, in: notebookID) } }
    private func back() { canvas.view?.showTools() }
}

/// Whether files are coming in one after the other, for the library: it does not close the notebook
/// they were picked in before what came of them was read.
private struct BringingKey: EnvironmentKey { static let defaultValue = Binding.constant(false) }

extension EnvironmentValues {
    var bringing: Binding<Bool> {
        get { self[BringingKey.self] }
        set { self[BringingKey.self] = newValue }
    }
}
