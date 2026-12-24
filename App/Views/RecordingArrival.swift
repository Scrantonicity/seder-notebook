import SwiftUI

/// A sound file that another app sent here: which notebook does it belong to?
struct RecordingArrival: ViewModifier {
    let desk: SoundDesk
    @State private var arrived: [URL] = []

    func body(content: Content) -> some View {
        content
            .onOpenURL { if SoundImport.reads($0) { arrived.append($0) } }
            .sheet(isPresented: Binding(get: { !arrived.isEmpty }, set: { if !$0 { clear() } })) {
                ArrivedSound(desk: desk, files: arrived) { clear() }
                    .environment(\.layoutDirection, .rightToLeft)
                    .environment(\.locale, Locale(identifier: "he"))
            }
    }

    /// What was sent here is a copy the system made for this app, and nobody else clears it away.
    private func clear() {
        for file in arrived where file.deletingLastPathComponent().lastPathComponent == "Inbox" { try? FileManager.default.removeItem(at: file) }
        arrived = []
    }
}

struct ArrivedSound: View {
    let desk: SoundDesk
    let files: [URL]
    let close: () -> Void
    @State private var busy = false
    /// What came of it, once it was added.
    @State private var said: String?

    private var store: NotebookStore { desk.shelf.store }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "לאיזו מחברת להוסיף?") {
                Button(action: close) { Text(said == nil ? "ביטול" : "סגירה").modifier(LinkLook()) }.buttonStyle(PressStyle()).disabled(busy)
            } trailing: { EmptyView() }
            if let said {
                ContentUnavailableView(said, systemImage: "waveform")
            } else {
                List {
                    row("מחברת חדשה", "plus") { bring(into: store.create(title: name).id) }
                    ForEach(store.liveNotebooks.sorted { $0.modified > $1.modified }) { notebook in
                        row(notebook.title, "book.closed") { bring(into: notebook.id) }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .disabled(busy)
                .overlay { if busy { ProgressView("מוסיפים את הקובץ").font(.app(.label)) } }
            }
        }
        .background(Color(.systemBackground))
        .interactiveDismissDisabled(busy)
    }

    private var name: String { files.first?.deletingPathExtension().lastPathComponent ?? "הקלטה" }

    private func row(_ title: String, _ icon: String, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: Space.s3) {
                Image(systemName: icon).font(.iconRow).foregroundStyle(Color.text2).frame(width: Size.iconColumn)
                Text(title).font(.app(.body)).foregroundStyle(Color.text).frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: Size.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    private func bring(into notebook: UUID) {
        busy = true
        Task {
            let failed = await desk.shelf.bring(files, into: notebook)
            let title = store.notebook(notebook)?.title ?? ""
            said = failed.isEmpty ? "ההקלטה נוספה למחברת \(title)" : "אין בקובץ \(failed[0]) קול שאפשר להוסיף."
            busy = false
        }
    }
}
