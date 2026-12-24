import SwiftUI

/// What there is to know about a notebook, and its name and subject to change.
struct NotebookDetails: View {
    @Environment(NotebookStore.self) private var store
    let notebookID: UUID
    let close: () -> Void
    let export: () -> Void
    @State private var name: String?
    @State private var weight: Int?

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "פרטים") {
                RoundKey("סגירה", "xmark", raised: true, action: close).accessibilityIdentifier("details.done")
            } trailing: { EmptyView() }
            Form {
                if let notebook = store.notebook(notebookID) {
                    Section {
                        LabeledContent("שם") {
                            TextField("שם", text: Binding(get: { name ?? notebook.title }, set: { name = $0 }))
                                .multilineTextAlignment(.trailing)
                                .accessibilityIdentifier("details.name")
                        }
                        Picker("נושא", selection: Binding(get: { Library.subject(of: notebook, in: store.subjects)?.id },
                                                          set: { store.setSubject($0, notebooks: [notebookID]) })) {
                            ForEach(Library.targets(for: [notebook], subjects: store.subjects)) { Text($0.title).tag($0.subject) }
                            if store.subjects.isEmpty { Text(Library.noSubject).tag(UUID?.none) }
                        }
                        .accessibilityIdentifier("details.subject")
                    }
                    Section {
                        LabeledContent("דפים", value: "\(notebook.livePages.count)")
                        LabeledContent("נוצרה", value: Self.date(notebook.created))
                        LabeledContent("שונתה", value: Self.date(notebook.modified))
                        LabeledContent("תופסת", value: weight.map(Words.weight) ?? "בודקים…")
                    }
                    Section { Button("ייצוא", systemImage: "square.and.arrow.up") { save(); export() } }
                }
            }
            .formStyle(.grouped)
        }
        .background(Color.ground)
        .onDisappear(perform: save)
        .task {
            guard let notebook = store.notebook(notebookID) else { return }
            weight = await Storage.measure([Storage.Book(notebook)], in: store.directory).notebooks[notebookID] ?? 0
        }
    }

    /// The name goes to the store once, when the sheet closes. An empty one changes nothing.
    private func save() {
        guard let typed = name?.trimmingCharacters(in: .whitespacesAndNewlines), !typed.isEmpty,
              var notebook = store.notebook(notebookID), notebook.title != typed else { return }
        notebook.title = typed
        store.update(notebook)
    }

    /// "8 בדצמבר 2026, 9:30"
    private static func date(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .long, time: .shortened, locale: Locale(identifier: "he")))
    }
}
