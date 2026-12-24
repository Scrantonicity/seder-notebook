import SwiftUI
import UIKit

/// The recordings of a notebook: heard, named, put in order, joined, shared and deleted.
struct RecordingList: View {
    let desk: SoundDesk
    let notebookID: UUID
    /// The ink goes to disk before the notebook is shared with its recordings.
    let flush: () -> Void
    @Environment(\.dismiss) private var dismiss
    /// Nil until the student asks to choose.
    @State private var chosen: Set<UUID>?
    @State private var naming: RecordingBook.Recording?
    @State private var title = ""
    @State var editing: UUID?
    @State private var picking = false
    @State private var busy: String?
    @State private var problem: String?
    @State private var shared: SharedFiles?

    private var shelf: RecordingShelf { desk.shelf }

    var body: some View {
        let book = shelf.book(notebookID)
        VStack(spacing: 0) {
            if let editing, let recording = book.recording(editing), recording.deleted == nil {
                SheetBar(title: recording.title) {
                    key("חזרה") { self.editing = nil }
                } trailing: { back }
                RecordingClip(desk: desk, notebookID: notebookID, recording: recording)
            } else {
                SheetBar(title: chosen.map { $0.isEmpty ? "בחירת הקלטות" : "נבחרו \($0.count)" } ?? "הקלטות") {
                    if chosen == nil { key("סגירה") { dismiss() } } else { back }
                } trailing: {
                    HStack(spacing: Space.s4) {
                        if chosen == nil { back }
                        if !book.live.isEmpty {
                            key(chosen == nil ? "בחירה" : "סיום") { chosen = chosen == nil ? [] : nil }
                                .accessibilityIdentifier("recordings.choose")
                        }
                    }
                }
                if book.recordings.isEmpty { empty } else { list(book) }
                keys(book)
            }
        }
        .background(Color(.systemBackground))
        .overlay {
            if let busy {
                ProgressView(busy)
                    .font(.app(.label))
                    .padding(Space.s6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.surface))
            }
        }
        .disabled(busy != nil)
        .alert("שם ההקלטה", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } }), presenting: naming) { recording in
            TextField("שם", text: $title)
            Button("שמירה") { shelf.arrange(notebookID) { $0.rename(recording.id, to: title) } }
            Button("ביטול", role: .cancel) {}
        }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("הבנתי") {}
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: SoundImport.kinds, allowsMultipleSelection: true) { picked in
            if case .success(let files) = picked { bring(files) }
        }
        .sheet(item: $shared) { SoundShare(files: $0.files) }
    }

    private func key(_ words: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(words).modifier(LinkLook()) }.buttonStyle(PressStyle())
    }

    /// The step before: a name, an order, a cut, a deletion.
    @ViewBuilder private var back: some View {
        if shelf.canUndo(notebookID) {
            Button { withAnimation(Motion.quick) { shelf.undo(notebookID) } } label: {
                Image(systemName: "arrow.uturn.backward").font(.iconRow).foregroundStyle(Color.text2).modifier(TapTarget())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("ביטול הפעולה האחרונה")
            .accessibilityIdentifier("recordings.undo")
        }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("אין כאן הקלטות", systemImage: "waveform")
        } description: {
            Text("המיקרופון שבראש המחברת מתחיל הקלטה. מה שנכתב בזמן ההקלטה נקשר לרגע שבו נכתב.")
        }
    }

    // MARK: The rows

    private func list(_ book: RecordingBook) -> some View {
        List {
            Section {
                ForEach(book.live) { row($0) }
                    .onMove { from, to in shelf.arrange(notebookID) { $0.move(fromOffsets: from, toOffset: to) } }
            }
            if !book.trashed.isEmpty, chosen == nil {
                Section {
                    ForEach(book.trashed) { deleted($0) }
                } header: {
                    Text("נמחקו. נשארות כאן 30 יום").font(.app(.note)).foregroundStyle(Color.text2)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .frame(minHeight: Space.steps(75))
    }

    private func row(_ recording: RecordingBook.Recording) -> some View {
        let open = desk.player.recording == recording.id
        let running = recording.running != nil
        return HStack(spacing: Space.s3) {
            Button {
                if chosen != nil {
                    if !running { chosen?.formSymmetricDifference([recording.id]) }
                } else if !running {
                    Task { await desk.play(recording.id, in: notebookID) }
                    dismiss()
                }
            } label: {
                HStack(spacing: Space.s3) {
                    if let chosen {
                        SelectionMark(on: chosen.contains(recording.id)).opacity(running ? 0.35 : 1)
                    } else {
                        Image(systemName: running ? "mic.fill" : "play.fill")
                            .font(.iconRow)
                            .foregroundStyle(running ? Color.danger : Color.text2)
                            .frame(width: Size.iconColumn)
                    }
                    VStack(alignment: .leading, spacing: Space.nudge) {
                        Text(recording.title).font(.app(.body, .medium)).foregroundStyle(Color.text).lineLimit(2)
                        Text(running ? "מוקלט עכשיו" : details(recording)).font(.app(.note)).foregroundStyle(Color.text3).monospacedDigit()
                    }
                    Spacer(minLength: 0)
                    if open { Image(systemName: "speaker.wave.2").font(.iconSmall).foregroundStyle(Color.text2).accessibilityLabel("פתוחה בנגן") }
                }
                .frame(minHeight: Size.field)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityAddTraits(chosen?.contains(recording.id) == true ? .isSelected : [])
            if chosen == nil, !running { more(recording) }
        }
        .listRowBackground(Color(.systemBackground))
        .listRowSeparatorTint(Color.hair)
        .swipeActions {
            if chosen == nil, !running {
                Button("מחיקה", role: .destructive) { shelf.trash([recording.id], in: notebookID) }
            }
        }
        .accessibilityIdentifier("recordings.row")
    }

    private func details(_ recording: RecordingBook.Recording) -> String {
        "\(soundTime(recording.seconds)), \(Words.age(of: recording.made, now: .now))"
    }

    private func more(_ recording: RecordingBook.Recording) -> some View {
        Menu {
            Button("שינוי שם", systemImage: "pencil") {
                title = recording.title
                naming = recording
            }
            Button("קיצור ופיצול", systemImage: "scissors") { editing = recording.id }
            Button("שיתוף", systemImage: "square.and.arrow.up") { share([recording]) }
            Button("מחיקה", systemImage: "trash", role: .destructive) { shelf.trash([recording.id], in: notebookID) }
        } label: {
            Image(systemName: "ellipsis").font(.iconRow).foregroundStyle(Color.text2).modifier(TapTarget())
        }
        .accessibilityLabel("עוד על \(recording.title)")
        .accessibilityIdentifier("recordings.more")
    }

    private func deleted(_ recording: RecordingBook.Recording) -> some View {
        HStack(spacing: Space.s3) {
            VStack(alignment: .leading, spacing: Space.nudge) {
                Text(recording.title).font(.app(.body)).foregroundStyle(Color.text2).lineLimit(2)
                Text(details(recording)).font(.app(.note)).foregroundStyle(Color.text3).monospacedDigit()
            }
            Spacer(minLength: 0)
            key("שחזור") { shelf.arrange(notebookID) { $0.restore(recording.id) } }
            HoldToDelete(name: "מחיקה לצמיתות", square: true) { shelf.deleteForever(recording.id, in: notebookID) } label: {
                Image(systemName: "trash").font(.iconRow)
            }
        }
        .frame(minHeight: Size.field)
        .listRowBackground(Color(.systemBackground))
        .listRowSeparatorTint(Color.hair)
    }

    // MARK: The keys under the list

    private func keys(_ book: RecordingBook) -> some View {
        VStack(spacing: 0) {
            Color.hair.frame(height: Size.hair)
            HStack(spacing: Space.s2) {
                if let chosen {
                    wide("מיזוג", "arrow.triangle.merge") {
                        shelf.arrange(notebookID) { $0.merge(chosen) }
                        self.chosen = nil
                    }
                    .disabled(chosen.count < 2)
                    wide("שיתוף", "square.and.arrow.up") { share(book.live.filter { chosen.contains($0.id) }) }.disabled(chosen.isEmpty)
                    wide("מחיקה", "trash") {
                        shelf.trash(chosen, in: notebookID)
                        self.chosen = nil
                    }
                    .disabled(chosen.isEmpty)
                } else {
                    wide("הוספת קובץ קול", "plus") { picking = true }.accessibilityIdentifier("recordings.add")
                    if book.live.contains(where: { $0.running == nil }) {
                        wide("המחברת וההקלטות", "square.and.arrow.up") { share(book.live.filter { $0.running == nil }, withPages: true) }
                    }
                }
            }
            .padding(Space.s4)
        }
    }

    private func wide(_ words: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(words, systemImage: icon).lineLimit(1).minimumScaleFactor(0.8)
        }
        .buttonStyle(KeyStyle(wide: true))
    }

    // MARK: Files in and out

    private func bring(_ files: [URL]) {
        busy = "מוסיפים את הקובץ"
        Task {
            let failed = await shelf.bring(files, into: notebookID)
            busy = nil
            if let first = failed.first {
                problem = failed.count == 1 ? "אין בקובץ \(first) קול שאפשר להוסיף." : "ב־\(failed.count) קבצים אין קול שאפשר להוסיף."
            }
        }
    }

    private func share(_ recordings: [RecordingBook.Recording], withPages: Bool = false) {
        busy = "מכינים את הקבצים"
        flush()
        Task {
            defer { busy = nil }
            do {
                var files: [URL] = []
                if withPages, let notebook = shelf.store.notebook(notebookID) { files.append(try PDFExport.write(notebook, store: shelf.store)) }
                files += try await shelf.files(of: recordings, in: notebookID)
                shared = SharedFiles(files: files)
            } catch {
                problem = NotebookStore.isOutOfSpace(error) ? NotebookStore.noSpace : "הקובץ לא נוצר. אפשר לנסות שוב."
            }
        }
    }
}

private struct SharedFiles: Identifiable {
    let id = UUID()
    let files: [URL]
}

private struct SoundShare: UIViewControllerRepresentable {
    let files: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: files, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
