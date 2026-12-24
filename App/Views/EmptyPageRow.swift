import SwiftUI

/// At the foot of a page with nothing on it: the papers used most, and the other ways to begin
/// a page. It goes with the first line, and comes back when the page is empty again.
struct EmptyPageRow: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    let notebookID: UUID
    let page: Page
    let canvas: CanvasHandle

    @State private var choosing = false
    @State private var pickingFile = false
    @State private var picked: PickedFiles?
    @State private var scanning = false

    /// `saveState` turns to "saving" with the end of the first line, before the page's file is there.
    static func shows(_ page: Page, in id: UUID, store: NotebookStore) -> Bool {
        page.background == nil && !page.isCover && !page.isDiary && !page.isBoard && store.saveState != .saving && !store.isWritten(page.id, in: id)
    }

    var body: some View {
        ZStack {
            if Self.shows(page, in: notebookID, store: store) {
                ViewThatFits(in: .horizontal) {
                    keys
                    ScrollView(.horizontal) { keys }.scrollIndicators(.hidden)
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: store.saveState)
        .sheet(isPresented: $choosing, onDismiss: back) {
            TemplatePicker(style: page.style) { style in change { $0 = style } }.presented(with: store, thumbnails)
        }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: PickedFile.types, allowsMultipleSelection: true) { result in
            canvas.view?.flush()
            if case .success(let urls) = result { Task { picked = await PickedFiles.open(urls, ours: false, from: notebookID) } }
        }
        .sheet(item: $picked, onDismiss: back) { files in
            ImportSheet(picked: files, target: .existing) { _, _ in
                if case .running = store.imports[notebookID]?.state { store.letWait(page.id, in: notebookID) }
            }
                .presented(with: store, thumbnails)
        }
        .fullScreenCover(isPresented: $scanning, onDismiss: back) {
            DocumentScanner { pages in
                scanning = false
                add(pages)
            }
            .ignoresSafeArea()
        }
    }

    private var keys: some View {
        HStack(spacing: Space.s1) {
            paper("שורות", "line.3.horizontal", .lined)
            paper("משבצות", "squareshape.split.3x3", .grid)
            paper("נקודות", "circle.grid.3x3", .dotted)
            key("ייבוא", "square.and.arrow.down", "import") { pickingFile = true }
            if DocumentScanner.isSupported { key("סריקה", "doc.viewfinder", "scan") { scanning = true } }
            key("תבניות", "square.grid.2x2", "templates") { choosing = true }
            if store.canBecomeBoard(notebookID) {
                key(Words.board, Words.boardIcon, "board") {
                    canvas.view?.flush() // a line that is not on disk yet keeps the notebook what it is
                    store.becomeBoard(notebookID)
                }
            }
        }
        .modifier(BarBox())
        .fixedSize()
    }

    private func paper(_ title: String, _ icon: String, _ paper: Paper) -> some View {
        let on = page.form == nil && page.paper == paper
        return key(title, icon, paper.rawValue, on: on) { change { $0.choose(paper) } }
            .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func key(_ title: String, _ icon: String, _ name: String, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.app(.note, on ? .medium : .regular))
                .foregroundStyle(on ? Color.text : Color.text2)
                .lineLimit(1)
                .padding(.horizontal, Space.s2)
                .modifier(TapTarget())
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("empty.\(name)")
    }

    /// The page takes another paper, with one step back.
    private func change(_ change: (inout PageStyle) -> Void) {
        let before = store.notebook(notebookID)?.pages ?? []
        store.restyle([page.id], in: notebookID, oneFamily: true, change)
        store.offerPaperBack(to: before, in: notebookID)
    }

    private func add(_ pages: [UIImage]?) {
        guard let pages else { return store.lastError = "הסריקה לא הצליחה." }
        guard !pages.isEmpty else { return }
        do {
            let file = try scanPDF(pages)
            defer { try? FileManager.default.removeItem(at: file) } // the notebook has its own copy
            canvas.view?.flush()
            try store.importPDF(at: file, joining: notebookID, options: ImportOptions(title: "", margin: .none, blankAfterEach: false))
            store.letWait(page.id, in: notebookID)
        } catch {
            store.lastError = error.localizedDescription
        }
    }

    private func back() { canvas.view?.showTools() }
}
