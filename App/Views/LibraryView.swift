import PencilKit
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(NotebookStore.self) private var store
    @State private var path: [UUID] = []
    @State private var renaming: Notebook?
    @State private var newTitle = ""
    @State private var deleting: Notebook?
    @State private var pickingFile = false
    @State private var picked: PickedPDF?

    private var sorted: [Notebook] {
        store.liveNotebooks.sorted { $0.modified > $1.modified }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if sorted.isEmpty {
                    ContentUnavailableView {
                        Label("עוד אין כאן מחברות", systemImage: "pencil.and.scribble")
                    } description: {
                        Text("מחברת חדשה נפתחת בכפתור למעלה.")
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 28)], spacing: 32) {
                            ForEach(sorted) { notebook in
                                NavigationLink(value: notebook.id) { NotebookCard(notebook: notebook) }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button("שינוי שם", systemImage: "pencil") {
                                            newTitle = notebook.title
                                            renaming = notebook
                                        }
                                        Button("מחיקה", systemImage: "trash", role: .destructive) { deleting = notebook }
                                    }
                            }
                        }
                        .padding(32)
                    }
                }
            }
            .navigationTitle("המחברות שלי")
            .toolbar {
                Menu("חדש", systemImage: "plus") {
                    Button { pickingFile = true } label: {
                        Text("ייבוא PDF או מצגת")
                        Text("מהקבצים באייפד")
                        Image(systemName: "arrow.down.doc")
                    }
                    Button("מחברת ריקה", systemImage: "square.and.pencil") {
                        path.append(store.create(title: Self.defaultTitle()).id)
                    }
                }
            }
            .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.pdf]) { result in
                do {
                    picked = try PickedPDF(try result.get())
                } catch {
                    store.lastError = ImportError.unreadable.localizedDescription
                }
            }
            .sheet(item: $picked) { file in
                // The notebook opens on its first slide while the others arrive.
                ImportSheet(file: file) { path.append($0) }
                    .environment(\.layoutDirection, .rightToLeft)
            }
            .navigationDestination(for: UUID.self) { NotebookView(notebookID: $0) }
            .alert("שם המחברת", isPresented: isPresent($renaming)) {
                TextField("שם", text: $newTitle)
                Button("שמירה") {
                    if var notebook = renaming, !newTitle.trimmingCharacters(in: .whitespaces).isEmpty {
                        notebook.title = newTitle
                        store.update(notebook)
                    }
                }
                Button("ביטול", role: .cancel) {}
            }
            .confirmationDialog("למחוק את \(deleting?.title ?? "")?", isPresented: isPresent($deleting),
                                titleVisibility: .visible) {
                Button("מחיקה", role: .destructive) {
                    if let deleting { store.trashNotebook(deleting.id) }
                }
            }
            .alert("משהו השתבש", isPresented: Binding(get: { store.lastError != nil },
                                                    set: { if !$0 { store.lastError = nil } })) {
                Button("הבנתי", role: .cancel) {}
            } message: {
                Text(store.lastError ?? "")
            }
        }
        // Above the pen tools in a notebook, near the bottom edge in the library.
        .overlay(alignment: .bottom) { UndoToast().padding(.bottom, path.isEmpty ? 24 : 136) }
        .animation(.default, value: store.lastTrashed)
        .task { openSampleForScreenshots() }
    }

    private static func defaultTitle() -> String {
        "מחברת " + Date.now.formatted(.dateTime.day().month(.defaultDigits).locale(Locale(identifier: "he")))
    }

    private func isPresent<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }

    /// CI only (ci/screenshot.sh launches with SEDER_SAMPLE=1): a notebook of three pages with a
    /// stroke on the first two, opened on the second, so the screenshot shows the gap above it.
    private func openSampleForScreenshots() {
        guard ProcessInfo.processInfo.environment["SEDER_SAMPLE"] == "1", store.notebooks.isEmpty else { return }
        let notebook = store.create(title: "מחברת לדוגמה")
        let second = store.addPage(to: notebook.id)
        store.addPage(to: notebook.id)
        let points = (0...60).map { i in
            let x = 700 - CGFloat(i) * 10
            return PKStrokePoint(location: CGPoint(x: x, y: 140 + sin(CGFloat(i) / 4) * 12), timeOffset: Double(i) / 60,
                                 size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))
        for page in [notebook.pages[0].id, second].compactMap({ $0 }) {
            store.save(PKDrawing(strokes: [stroke]), notebook: notebook.id, page: page)
        }
        if let second { store.setLastPage(second, in: notebook.id) }
        path = [notebook.id]
    }
}

private struct NotebookCard: View {
    let notebook: Notebook

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color((notebook.livePages.first?.paperColor ?? .white).fill))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
                .aspectRatio(PageGeometry.size.width / PageGeometry.size.height, contentMode: .fit)
                .shadow(color: .black.opacity(0.06), radius: 6, y: 3)
            Text(notebook.title)
                .font(.headline)
                .lineLimit(2)
            Text("\(notebook.livePages.count == 1 ? "עמוד אחד" : "\(notebook.livePages.count) עמודים") · \(notebook.modified.formatted(.relative(presentation: .named)))")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
