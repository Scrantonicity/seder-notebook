import SwiftUI
import UniformTypeIdentifiers

/// Over the notebooks, once there is something to lose and no copy of it: where they are, and the way
/// to a copy. Put away, it comes back after two weeks. Where there is a copy that has not kept up it
/// says so, at every launch until it does. When the copy began in iCloud by itself, it says that once.
struct BackupLine: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(CopyDesk.self) private var copies: CopyDesk?
    @AppStorage(Self.key) private var told = false
    @AppStorage(Self.dateKey) private var toldAt = 0.0
    @AppStorage("told.cloud") private var toldCloud = false
    @State private var open = false
    /// The line about a copy that is behind was put away, in this run.
    @State private var seen = false

    static let key = "told.backup", dateKey = "told.backup.at"

    /// More than a page was written in one of the student's own notebooks.
    static func isDue(_ notebooks: [Notebook]) -> Bool { notebooks.contains { !$0.isSample && $0.pageCount > 1 } }

    /// Whether it may be offered: never put away, or long enough ago.
    static func isOffered(told: Bool, at: Double, now: Date = .now) -> Bool { !told || now.timeIntervalSince1970 - at > 14 * 24 * 3600 }

    /// Whether the line that offers a copy is on the screen: another offer waits for it.
    static func stands(_ copies: CopyDesk?, _ store: NotebookStore, told: Bool, at: Double) -> Bool {
        Launch.isOrdinary && copies != nil && copies?.place == nil && isOffered(told: told, at: at) && isDue(store.liveNotebooks)
    }

    var body: some View {
        if let copies, Launch.isOrdinary || ["backup", "backup-behind", "backup-cloud"].contains(Launch.sample) {
            Group {
                if copies.place == nil, Launch.sample != "backup-behind" {
                    if Self.isOffered(told: told, at: toldAt), Self.isDue(store.liveNotebooks) || open {
                        OfferLine(text: "המחברות נמצאות רק באייפד הזה.", way: "גיבוי ל־iCloud Drive", key: "library.backup") { open = true } close: {
                            (told, toldAt) = (true, Date.now.timeIntervalSince1970)
                        }
                    }
                } else if !seen || open, copies.isBehind() || open || Launch.sample == "backup-behind" {
                    OfferLine(text: copies.behind, way: "לבדוק", key: "library.backupBehind") { open = true } close: { seen = true }
                } else if copies.isInCloud, !toldCloud, copies.last != nil, store.liveNotebooks.contains(where: { !$0.isSample }) || Launch.sample == "backup-cloud" {
                    OfferLine(text: CopyDesk.inCloud, way: "הגדרות הגיבוי", key: "library.backupInCloud") { (open, toldCloud) = (true, true) } close: { toldCloud = true }
                }
            }
            .sheet(isPresented: $open) {
                NavigationStack { CopyScreen(desk: copies) }.presented(with: store, thumbnails)
            }
        }
    }
}

/// For who comes with a backup from another iPad: the way to bring the notebooks back from it.
struct RestoreLink: View {
    /// In the opening the words are at its size, and stand on its margin.
    var fit: OpeningFit?
    /// The screen it opened is closed again.
    var closed: () -> Void = {}
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(CopyDesk.self) private var copies: CopyDesk?
    @State private var open = false

    var body: some View {
        if let copies {
            Button { open = true } label: {
                if let fit { Text("החזרת מחברות מגיבוי").modifier(OpeningLink(fit: fit)) } else { Text("החזרת מחברות מגיבוי").modifier(LinkLook()) }
            }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("library.restore")
                .sheet(isPresented: $open, onDismiss: closed) {
                    NavigationStack { CopyScreen(desk: copies) }.presented(with: store, thumbnails)
                }
        }
    }
}

/// One line over the notebooks that offers something once: what it is about, the way to it, and a key
/// that puts it away.
struct OfferLine: View {
    let text: String
    let way: String
    /// What a test calls the way by.
    let key: String
    /// What the key that puts it away says; a cross where nothing is given.
    var later: String?
    let act: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: Space.s3) {
            Text(text)
                .font(.app(.label))
                .foregroundStyle(Color.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.s2)
            Button(action: act) { Text(way).modifier(LinkLook()) }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier(key)
            if let later {
                Button(action: close) { Text(later).modifier(LinkLook()) }
                    .buttonStyle(PressStyle())
                    .accessibilityIdentifier(key + ".later")
            } else { RoundKey("לא עכשיו", "xmark", action: close) }
        }
        .padding(.leading, Space.s4)
        .frame(minHeight: Size.control)
        .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color.edge) }
        .padding(.horizontal, LibraryView.margin)
        .padding(.bottom, Space.s5)
        .transition(.opacity)
    }
}

/// A copy of all the notebooks outside the app: one that keeps itself up to date in a folder the
/// student chose, one made now, and the way back from either.
struct CopyScreen: View {
    let desk: CopyDesk
    @Environment(NotebookStore.self) private var store
    @State private var picking = false
    /// What the folder that is being chosen is for.
    @State private var purpose = Purpose.keep
    @State private var found: Found?
    @State private var asked: UnlockAsk?
    /// What came of the last thing asked for here.
    @State private var said: String?
    @State private var working = false

    private enum Purpose { case keep, copy, bring }

    struct Found: Identifiable, Hashable {
        let id = UUID()
        let folder: URL
        let copies: [CopyFound]
        static func == (a: Found, b: Found) -> Bool { a.id == b.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    var body: some View {
        Form {
            Section {
                if let place = desk.place {
                    LabeledContent("התיקייה", value: desk.isInCloud ? "מחברת סדר, ב־iCloud Drive" : place)
                    LabeledContent("הגיבוי האחרון", value: desk.last.map(Words.moment) ?? "עוד לא הסתיים")
                    if let failure = desk.failure {
                        Text(failure).foregroundStyle(Color.caution).accessibilityIdentifier("copies.failure")
                    }
                    switch desk.cloud {
                    case .none: EmptyView()
                    case .sent: LabeledContent("ב־iCloud", value: "הכול עלה")
                    case .waiting(let files): LabeledContent("ב־iCloud", value: files == 1 ? "קובץ אחד עוד בדרך" : "\(files) קבצים עוד בדרך")
                    case .full: Text(CopyDesk.cloudFull).foregroundStyle(Color.caution).accessibilityIdentifier("copies.cloudFull")
                    }
                    if !store.subjects.isEmpty {
                        NavigationLink { SubjectsToCopy(desk: desk) } label: {
                            LabeledContent("נושאים לגיבוי", value: taken == store.subjects.count ? "כולם" : "\(taken) מתוך \(store.subjects.count)")
                        }
                        .accessibilityIdentifier("copies.subjects")
                    }
                    Button("לגבות עכשיו") { Task { await desk.run() } }.disabled(desk.progress != nil)
                    Button("בחירת תיקייה אחרת") { letOut { pick(.keep) } }
                    Button("להפסיק את הגיבוי", role: .destructive) { desk.stop() }
                } else {
                    if desk.hasCloud {
                        Button("גיבוי ל־iCloud") { letOut { Task { await desk.keepInCloud() } } }
                            .accessibilityIdentifier("copies.keepInCloud")
                    }
                    Button("בחירת תיקייה לגיבוי") { letOut { pick(.keep) } }
                        .accessibilityIdentifier("copies.keep")
                    if let failure = desk.failure { Text(failure).foregroundStyle(Color.caution) }
                }
            } header: {
                Text("גיבוי אוטומטי")
            } footer: {
                Text("כל מחברת שהשתנתה מועתקת לגיבוי כשסוגרים אותה, וגם כשיוצאים מהאפליקציה. כשהאייפד מחובר ל־iCloud, הגיבוי נשמר בחשבון ה־iCloud שלך, ותופס בו מקום. הוא נשאר שם גם אם האפליקציה נמחקת. אפשר לבחור תיקייה אחרת, באייפד או ב־iCloud Drive. עננים אחרים לרוב לא נותנים לאפליקציה לבחור בהם תיקייה. מה שנמחק כאן נשאר בגיבוי. מחברות שבסל לא מגובות.")
            }
            Section {
                Button("עותק של כל המחברות") { letOut { pick(.copy) } }
                    .disabled(working || store.liveNotebooks.isEmpty)
                    .accessibilityIdentifier("copies.copy")
            } footer: {
                Text("תיקייה אחת עם הכול: כתב, טקסט, תמונות, מצגות, הקלטות, נושאים וסימניות. היא חוזרת לאפליקציה הזאת בשלמותה. קבצים לכל אפליקציה אחרת שומרים בהגדרות, ב„\(TakeOutScreen.title)”.")
            }
            Section {
                if desk.hasCloud {
                    Button("החזרת מחברות מ־iCloud") { Task { await bringFromCloud() } }
                        .disabled(working)
                        .accessibilityIdentifier("copies.bringCloud")
                }
                Button("החזרת מחברות מעותק") { pick(.bring) }
                    .disabled(working)
                    .accessibilityIdentifier("copies.bring")
            } footer: {
                Text("בוחרים את תיקיית הגיבוי, תיקייה של עותק או תיקייה של מחברת אחת. מה שכבר נמצא כאן לא משתנה.")
            }
            Section {
                Toggle("גם PDF של כל מחברת", isOn: takes(.pdf))
                    .accessibilityIdentifier("copies.pdf")
                Toggle("גם הטקסט המוקלד, כקובץ RTF", isOn: takes(.text))
                    .accessibilityIdentifier("copies.text")
                Toggle("גם ההקלטות כקובצי שמע, ב־ZIP אחד", isOn: takes(.sound))
                    .accessibilityIdentifier("copies.sound")
            } footer: {
                Text("קבצים שנפתחים בכל מכשיר, בתוך התיקייה של המחברת. הגיבוי נמשך יותר ותופס יותר מקום.")
            }
            if store.locks.hasPassword {
                Section {
                    Toggle("גם מחברות נעולות", isOn: Binding(get: { desk.takesLocked }, set: { on in
                        if on { asked = .toLetOut { desk.takesLocked = true } } else { desk.takesLocked = false }
                    }))
                    .accessibilityIdentifier("copies.locked")
                } footer: {
                    Text(desk.takesLocked ? "בתיקייה שבחרת הן לא נעולות." : "נשארות בחוץ: \(Words.notebooks(desk.leftOut)). בתיקייה שמחוץ לאפליקציה אין להן נעילה.")
                }
            }
            if let progress = desk.progress {
                ProgressView(value: Double(progress.done), total: Double(max(progress.of, 1))) {
                    Text("\(progress.making ? "נוצרים הקבצים הנוספים" : "מועתקות מחברות"): \(progress.done) מתוך \(progress.of)")
                }
            }
            if working, desk.progress == nil { ProgressView("מחפשים את הגיבוי") }
            if let said { Text(said).accessibilityIdentifier("copies.said") }
        }
        .task { await desk.lookForCloud() }
        .modifier(AsksToUnlock(asked: $asked))
        .formStyle(.grouped)
        .navigationTitle("גיבוי ועותקים")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            if case .success(let folder) = result { Task { await use(folder) } }
        }
        .navigationDestination(item: $found) { found in
            BringScreen(found: found.copies, folder: found.folder, copier: desk.copier) { said = $0 }
        }
    }

    /// How many subjects the automatic copy takes.
    private var taken: Int { store.subjects.count { desk.keeps($0.id) } }

    private func takes(_ extra: CopyExtra) -> Binding<Bool> {
        Binding(get: { desk.extras.contains(extra) }, set: { on in
            if on { desk.extras.insert(extra) } else { desk.extras.remove(extra) }
            if on { Task { await desk.run() } }
        })
    }

    private func bringFromCloud() async {
        (working, said) = (true, nil)
        defer { working = false }
        do {
            let (root, copies) = try await desk.findInCloud()
            found = Found(folder: root, copies: copies)
        } catch CopyError.nothingFound {
            said = "עוד אין גיבוי ב־iCloud. באייפד חדש הוא יכול להופיע רק אחרי כמה דקות."
        } catch {
            said = error.localizedDescription
        }
    }

    /// Does it at once, or after the password when locked notebooks go along.
    private func letOut(_ act: @escaping () -> Void) {
        if desk.asksFirst { asked = .toLetOut(act) } else { act() }
    }

    private func pick(_ purpose: Purpose) {
        (self.purpose, said) = (purpose, nil)
        picking = true
    }

    private func use(_ folder: URL) async {
        working = true
        defer { working = false }
        do {
            switch purpose {
            case .keep: await desk.keep(in: folder)
            case .copy:
                let name = try await desk.copyNow(to: folder)
                said = ["העותק נשמר בתיקייה „\(name)”.", desk.trouble].compactMap(\.self).joined(separator: " ")
            case .bring:
                let inside = folder.startAccessingSecurityScopedResource()
                defer { if inside { folder.stopAccessingSecurityScopedResource() } }
                found = Found(folder: folder, copies: try await desk.copier.find(in: folder))
            }
        } catch {
            said = NotebookStore.isOutOfSpace(error) ? "אין מספיק מקום בתיקייה שנבחרה. עותק שלא הושלם נשאר שם." : error.localizedDescription
        }
    }
}

/// Which subjects the automatic copy takes. One that is out takes those inside it with it.
struct SubjectsToCopy: View {
    let desk: CopyDesk
    @Environment(NotebookStore.self) private var store

    var body: some View {
        Form {
            Section {
                ForEach(Library.tree(store.subjects)) { branch in
                    Toggle(branch.subject.name, isOn: Binding(get: { desk.keeps(branch.id) }, set: { on in
                        if on { desk.leaving.remove(branch.id) } else { desk.leaving.insert(branch.id) }
                        if on { Task { await desk.run() } }
                    }))
                    .padding(.leading, CGFloat(branch.level) * Space.s6)
                    .disabled(!desk.keeps(branch.subject.parent))
                }
            } footer: {
                Text("נושא כבוי לא מתעדכן בגיבוי, וגם לא הנושאים שבתוכו. מה שכבר הועתק נשאר שם. נושאים חדשים ומחברות בלי נושא מגובים תמיד.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("נושאים לגיבוי")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The notebooks a copy holds, and which of them to bring back.
private struct BringScreen: View {
    let found: [CopyFound]
    let folder: URL
    let copier: Copier
    let done: (String) -> Void
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<UUID> = []
    @State private var progress: Int?
    @State private var failure: String?

    var body: some View {
        Form {
            Section {
                ForEach(found) { copy in
                    let standing = store.standing(of: copy.record)
                    Button { chosen.formSymmetricDifference([copy.id]) } label: {
                        HStack(spacing: Space.s4) {
                            VStack(alignment: .leading, spacing: Space.s1) {
                                Text(copy.record.notebook.title).font(.app(.body, .medium)).foregroundStyle(Color.text)
                                Text(Self.line(copy.record, standing)).font(.app(.note)).foregroundStyle(Color.text2)
                            }
                            Spacer()
                            if standing != .same { SelectionMark(on: chosen.contains(copy.id)) }
                        }
                        .frame(minHeight: Size.control)
                    }
                    .disabled(standing == .same || progress != nil)
                    .accessibilityAddTraits(chosen.contains(copy.id) ? .isSelected : [])
                }
            } footer: {
                Text("מחברת שנמצאת כאן בגרסה אחרת נפתחת לידה, עם המילה „מהגיבוי” בשם.")
            }
            if let failure { Text(failure).foregroundStyle(Color.caution) }
        }
        .formStyle(.grouped)
        .navigationTitle("מה להחזיר")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(progress.map { "מוחזרות: \($0) מתוך \(chosen.count)" } ?? "החזרה") { Task { await bring() } }
                    .disabled(chosen.isEmpty || progress != nil)
                    .accessibilityIdentifier("copies.bringChosen")
            }
        }
        .onAppear { chosen = Set(found.filter { store.standing(of: $0.record) == .absent }.map(\.id)) }
    }

    private static func line(_ record: CopyRecord, _ standing: NotebookStore.Standing) -> String {
        let place = switch standing {
        case .absent: "לא נמצאת כאן"
        case .same: "כבר כאן"
        case .different: "נמצאת כאן בגרסה אחרת"
        }
        return ([place] + record.subjects.suffix(1).map(\.name) + ["שונתה \(Words.moment(record.notebook.modified))"]).joined(separator: ", ")
    }

    private func bring() async {
        let inside = folder.startAccessingSecurityScopedResource()
        defer { if inside { folder.stopAccessingSecurityScopedResource() } }
        var back = 0, failed: [String] = []
        for copy in found where chosen.contains(copy.id) {
            progress = back
            do {
                try await store.bringBack(copy, with: copier)
                back += 1
            } catch {
                failed.append(NotebookStore.isOutOfSpace(error) ? NotebookStore.noSpace : error.localizedDescription)
            }
        }
        progress = nil
        guard failed.isEmpty else {
            chosen = []
            return failure = "חזרו \(back). \(Set(failed).sorted().joined(separator: " "))"
        }
        done(back == 1 ? "חזרה מחברת אחת." : "חזרו \(back) מחברות.")
        dismiss()
    }
}

/// Keeps the automatic copy up to date: as the app opens and as it leaves the screen. The
/// library does the same when a notebook is closed.
struct KeepsCopy: ViewModifier {
    @Environment(\.scenePhase) private var phase
    let desk: CopyDesk

    func body(content: Content) -> some View {
        content
            .task {
                let store = desk.store
                desk.make = { extra, notebook in
                    guard extra != .sound else {
                        do {
                            return try await SoundExport.zip(soundOf: store.audioFolder(notebook.id)).map { CopyExtra.Made.file($0) } ?? .nothing
                        } catch where !(error is CancellationError) && !NotebookStore.isOutOfSpace(error) {
                            return .unread
                        }
                    }
                    let made = try await ExportJob([notebook], options: ExportOptions(kind: extra == .text ? .text : .pdf), store: store).files()
                    return made.unread.isEmpty ? made.urls.first.map { CopyExtra.Made.file($0) } ?? .nothing : .unread
                }
                desk.takeOut.pdf = { try await Self.pdf(of: $0, in: store, wrote: $1) }
                desk.takeOut.notebookFile = { try await Self.notebookFile(of: $0, in: store) }
                desk.takeOut.sound = { try await SoundExport.writeWhole($0, files: $1, to: $2) }
                desk.takeOut.settle = { NotebookCanvasView.flushAll() } // a page is read from its file
                await desk.run()
            }
            .onChange(of: phase) {
                guard phase == .background else { return }
                let desk = desk
                beforeLeaving("copy") { await desk.run() }
                if desk.takeOut.progress != nil { beforeLeaving("take out") { await desk.takeOut.finish() } }
            }
    }

    /// A notebook as a PDF, with its pages that something is missing on. Nil when it has no page.
    static func pdf(of notebook: Notebook, in store: NotebookStore, wrote: @escaping @Sendable (Int) -> Void = { _ in }) async throws -> TakeOut.Made? {
        let job = ExportJob([notebook], store: store)
        guard job.count > 0 else { return nil }
        let made = try await job.files(wrote: wrote)
        return made.urls.first.map { TakeOut.Made(file: $0, unread: Set(made.unread + made.bare).sorted()) }
    }

    /// A notebook as a file to go on writing in, with its recordings. Nil when it has no page.
    static func notebookFile(of notebook: Notebook, in store: NotebookStore) async throws -> URL? {
        func make() async throws -> URL? {
            // The PDF before it took a while, and the student may be writing.
            NotebookCanvasView.flushAll()
            let job = ExportJob([store.notebook(notebook.id) ?? notebook], options: ExportOptions(kind: .notebook, recordings: true), store: store)
            return job.count == 0 ? nil : try await job.files().urls.first
        }
        // A page that was saved while it was read stops it, and the next try finds it at rest.
        do { return try await make() } catch CocoaError.fileReadUnknown { return try await make() }
    }
}

extension CopyDesk {
    /// How the automatic copy stands, in a word or two for the end of a row.
    var brief: String {
        guard place != nil else { return "כבוי" }
        return failure == nil && cloud != .full ? last.map(Words.moment) ?? "פועל" : "לא הושלם"
    }

    static let inCloud = "המחברות מגובות מעכשיו גם ב־iCloud שלך."

    static let cloudFull = "אין מספיק מקום ב־iCloud, ולכן הגיבוי נשאר רק באייפד. אפשר לפנות מקום ב־iCloud או לבחור תיקייה אחרת."

    /// What is said over the notebooks of a copy that has not kept up.
    var behind: String {
        if cloud == .full { return "אין מספיק מקום ב־iCloud, והגיבוי לא עולה." }
        return last.map { "המחברות לא גובו מאז \(Words.moment($0))." } ?? "הגיבוי של המחברות עוד לא הסתיים."
    }

    /// The same in one line.
    var standing: String {
        guard let place else { return "אין גיבוי. אפשר לבחור תיקייה, והמחברות יגובו אליה מעצמן." }
        if let failure { return failure }
        if cloud == .full { return Self.cloudFull }
        return last.map { "הגיבוי האחרון ל„\(place)”: \(Words.moment($0))." } ?? "הגיבוי הראשון ל„\(place)” עוד לא הסתיים."
    }
}

extension Words {
    /// "היום, 14:05"
    static func moment(_ date: Date) -> String {
        "\(dayHead(date)), \(date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute()))"
    }
}

/// In the library while a copy is made: a circle that fills. A view of its own, so that only it is
/// drawn again with each notebook that was copied.
struct CopyRing: View {
    let desk: CopyDesk

    private var progress: CopyDesk.Progress? { Launch.sample == "copying" ? CopyDesk.Progress(done: 5, of: 8) : desk.progress }

    var body: some View {
        ZStack {
            if let share = progress?.share {
                ZStack {
                    Circle().stroke(Color.outline, lineWidth: Size.ring)
                    Circle().trim(from: 0, to: max(0.05, share))
                        .stroke(Color.accent, style: StrokeStyle(lineWidth: Size.ring, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: Size.glyph, height: Size.glyph)
                .frame(width: Size.control, height: Size.control)
                .animation(Motion.calm, value: share)
                .accessibilityElement()
                .accessibilityLabel("מגבים את המחברות")
                .accessibilityValue(share.formatted(.percent.precision(.fractionLength(0))))
                .accessibilityIdentifier("library.copying")
                .transition(.opacity)
            }
        }
        .animation(Motion.calm, value: progress == nil)
    }
}
