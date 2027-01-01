import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Everything the student has, as files that open anywhere: what the folder will hold, the choice of
/// its place, how far it got, and what came of it. It goes on when the screen is closed.
struct TakeOutScreen: View {
    static let title = "לקחת את הכול"

    let copies: CopyDesk
    @Environment(NotebookStore.self) private var store
    @State private var picking = false
    /// Begins as the backup's choice, and changes for this time only: the backup runs by itself.
    @State private var takesLocked: Bool
    /// Each notebook goes also as a file to go on writing in.
    @State private var takesEditable = true
    @State private var asked: UnlockAsk?
    @State private var sums = Sums()
    /// Whether the screen was kept on before this began.
    @State private var wasAwake = false

    init(copies: CopyDesk) {
        self.copies = copies
        _takesLocked = State(initialValue: copies.takesLocked)
    }

    private struct Sums: Equatable {
        var subjects = 0, notebooks = 0, pages = 0, recordings = 0
        var bytes: Int?
    }

    private var out: TakeOut { copies.takeOut }
    /// About what is in the notebooks weighs, once for each file that is made of them.
    private var bytes: Int? { sums.bytes.map { takesEditable ? $0 * 2 : $0 } }
    private var locked: Int { store.liveNotebooks.count - copies.going(locked: false).count }

    var body: some View {
        Form {
            if let outcome = out.outcome { came(outcome) }
            Section {
                Text("תיקייה אחת עם כל מה שיש כאן. היא נפתחת במחשב ובכל אפליקציה שקוראת PDF, והמחברות נשארות גם באייפד.")
                    .font(.app(.body))
                    .foregroundStyle(Color.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, Space.s1)
                row("folder", "תיקייה לכל נושא", Words.subjects(sums.subjects))
                row("doc", "\u{200F}PDF לכל מחברת", sums.notebooks == 0 ? Words.notebooks(0) : "\(Words.notebooks(sums.notebooks)), \(Words.pages(sums.pages))\nלקריאה ולהדפסה, בכל מכשיר")
                Toggle(isOn: $takesEditable) {
                    row("square.and.pencil", "קובץ לעריכה לכל מחברת", "נפתח באפליקציה הזאת\(sums.recordings > 0 ? " עם ההקלטות" : ""), ואפשר להמשיך לכתוב בו")
                }
                .disabled(out.progress != nil)
                .accessibilityIdentifier("takeOut.editable")
                if sums.recordings > 0 { row("mic", "ההקלטות ליד המחברת שלהן", Words.recordings(sums.recordings)) }
                LabeledContent("גודל משוער") { Text(bytes.map(Words.weight) ?? "מחשבים…").monospacedDigit() }
                    .accessibilityElement(children: .combine)
                if let progress = out.progress { going(progress) } else {
                    Button {
                        // Asked here and not at the switch, which may be on from the backup's choice.
                        if takesLocked, locked > 0 { asked = .toLetOut { picking = true } } else { picking = true }
                    } label: { Text("בחירת מקום ושמירה") }
                        .buttonStyle(KeyStyle(filled: true, wide: true))
                        .disabled(sums.notebooks == 0)
                        .padding(.vertical, Space.s2)
                        .accessibilityIdentifier("takeOut.pick")
                }
            } footer: {
                Text("עותק של כל המחברות שחוזר לאפליקציה עם הנושאים עושים ב„גיבוי”. מחברות שבסל נשארות בחוץ.")
            }
            if locked > 0 {
                Section {
                    Toggle("גם מחברות נעולות", isOn: $takesLocked)
                        .disabled(out.progress != nil)
                        .accessibilityIdentifier("takeOut.locked")
                } footer: {
                    Text(takesLocked ? "בתיקייה שבוחרים הן לא נעולות." : "נשארות בחוץ: \(Words.notebooks(locked)). בתיקייה שמחוץ לאפליקציה אין להן נעילה.")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Self.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: takesLocked) { await count() }
        .modifier(AsksToUnlock(asked: $asked))
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            guard case .success(let folder) = result else { return }
            out.start(copies.going(locked: takesLocked), locked: takesLocked ? 0 : locked, editable: takesEditable, to: folder)
        }
        .onChange(of: out.progress != nil, initial: true) { was, goes in
            if goes {
                wasAwake = UIApplication.shared.isIdleTimerDisabled
                UIApplication.shared.isIdleTimerDisabled = true // an iPad that sleeps stops it
                if !was { say("השמירה התחילה") }
            } else if was {
                UIApplication.shared.isIdleTimerDisabled = wasAwake
                if let outcome = out.outcome { say(([outcome.title, outcome.text] + outcome.left).joined(separator: ". ")) }
            }
        }
        .onDisappear {
            if out.progress != nil { UIApplication.shared.isIdleTimerDisabled = wasAwake } else { out.forget() }
        }
    }

    private func row(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(spacing: Space.s4) {
            Image(icon: icon)
                .font(.iconRow)
                .foregroundStyle(Color.icon)
                .frame(width: Size.iconColumn)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(title).font(.app(.body, .medium)).foregroundStyle(Color.text)
                Text(text).font(.app(.note)).monospacedDigit().foregroundStyle(Color.text2)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, Space.s1)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func going(_ progress: TakeOut.Progress) -> some View {
        let words = "נשמרו \(progress.saved) מתוך \(Words.notebooks(progress.of))"
        VStack(alignment: .leading, spacing: Space.s2) {
            ProgressView(value: progress.share) { Text(words).monospacedDigit() }
                .accessibilityElement()
                .accessibilityLabel("שמירה")
                .accessibilityValue(words)
                .accessibilityAddTraits(.updatesFrequently)
                .accessibilityIdentifier("takeOut.progress")
            Text("אפשר להמשיך לעבוד בינתיים. האפליקציה צריכה להישאר פתוחה.")
                .font(.app(.note))
                .foregroundStyle(Color.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, Space.s2)
        Button(progress.stopping ? "עוצרים…" : "עצירה") { out.stop() }
            .disabled(progress.stopping)
            .accessibilityIdentifier("takeOut.stop")
    }

    @ViewBuilder private func came(_ outcome: TakeOut.Outcome) -> some View {
        Section {
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(outcome.title).font(.app(.body, .medium)).foregroundStyle(Color.text)
                Text(outcome.text).font(.app(.note)).lineSpacing(2).foregroundStyle(Color.text2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, Space.s1)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("takeOut.outcome")
        }
        if !outcome.left.isEmpty {
            Section("מה חסר") {
                ForEach(Array(outcome.left.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.app(.note)).foregroundStyle(Color.caution)
                }
            }
        }
    }

    private func say(_ words: String) { AccessibilityNotification.Announcement(words).post() }

    private func count() async {
        let books = copies.going(locked: takesLocked)
        let plan = TakeOutPlan(books, chain: store.chain(to:))
        // What is known at once is on the screen at once, and the files are counted after it.
        (sums.subjects, sums.notebooks, sums.pages) = (plan.subjects, books.count, books.reduce(0) { $0 + $1.pageCount })
        let recordings = await Self.recordings(in: books.map { store.audioFolder($0.id) })
        let room = await Storage.measure(books.map(Storage.Book.init), in: store.directory)
        guard !Task.isCancelled else { return }
        sums.recordings = recordings
        sums.bytes = [Storage.Kind.writing, .pictures, .slides, .recordings].reduce(0) { $0 + room.kinds[$1, default: 0] }
    }

    @concurrent private nonisolated static func recordings(in folders: [URL]) async -> Int {
        folders.reduce(0) { $0 + (RecordingBook.sent(from: $1)?.recordings.count ?? 0) }
    }
}
