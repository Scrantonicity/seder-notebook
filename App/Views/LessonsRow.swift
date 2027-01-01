import SwiftUI

/// Today's lessons over the notebooks: a tap opens a lesson's notebook, or makes one with its name,
/// and the microphone on it does that and records in it. A lesson that the platform gave opens on
/// its slides, and its card says which file that is.
struct LessonsRow: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(SederDesk.self) private var seder: SederDesk?
    @Environment(\.dynamicTypeSize) private var textSize
    let desk: LessonDesk
    /// The page a notebook made here begins with.
    let style: PageStyle
    /// Something is being recorded already, and one recording is made at a time.
    let isRecording: Bool
    let open: (UUID) -> Void
    let record: (UUID) -> Void
    /// Does it once the notebook is unlocked.
    let unlocked: (UUID, @escaping () -> Void) -> Void
    /// The lesson by hand whose sheet is open.
    @State private var changing: OwnLesson?
    /// The file last chosen from a lesson's menu, by the lesson's card: what became of it is said there.
    @State private var chosen: [String: PenFile] = [:]

    var body: some View {
        if !desk.today.isEmpty || seder?.next != nil {
            // Drawn again each minute, for what is about to begin.
            TimelineView(.everyMinute) { time in
                let over = desk.today.filter { $0.standing(at: time.date) == .over }, left = desk.today.filter { !over.contains($0) }
                // With none left today, the first of the days ahead.
                let ahead = left.isEmpty ? seder.flatMap { seder in seder.next.map(seder.card) } : nil
                let first = left.first { $0.standing(at: time.date) == .now } ?? left.first { $0.standing(at: time.date) == .soon }
                VStack(alignment: .leading, spacing: Space.s3) {
                    Text(ahead == nil ? "השיעורים של היום" : over.isEmpty ? "השיעור הבא" : "השיעורים").font(.appTitle(.heading)).foregroundStyle(Color.text).padding(.horizontal, LibraryView.margin)
                        .accessibilityAddTraits(.isHeader)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: Space.s3) {
                            if let ahead { card(ahead, now: time.date, day: Words.day(ahead.start, from: time.date)) }
                            ForEach(left + over) { card($0, now: time.date, isFirst: $0 == first) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, LibraryView.margin)
                        .padding(.vertical, Space.s2) // for the shadows
                    }
                }
            }
            .padding(.bottom, Space.steps(9))
            .sheet(item: $changing) { OwnLessonSheet(desk: desk, lesson: $0).presented(with: store, thumbnails) }
        }
    }

    /// `isFirst`: the one the student is in, or goes to next. It alone wears the yellow. `day`: of a lesson that is not today's.
    private func card(_ lesson: Lesson, now: Date, isFirst: Bool = false, day: String? = nil) -> some View {
        let theirs = seder?.lesson(lesson)
        let notebook = theirs.flatMap { seder?.notebook(of: $0) } ?? (theirs == nil ? desk.notebook(of: lesson) : nil)
        let isOver = lesson.standing(at: now) == .over
        // Not on a lesson that ended or of another day, nor on something to hand in.
        let canRecord = !isOver && !lesson.isMoment && day == nil
        let subject = notebook.flatMap { Library.subject(of: $0, in: store.subjects) } ?? theirs.flatMap { seder?.subject(of: $0.course) }
        let late = theirs.flatMap { seder?.late($0) }
        return Button { open(lesson, theirs) } label: {
            VStack(alignment: .leading, spacing: Space.s1) {
                HStack(spacing: Space.s3) {
                    if let subject { SubjectMark(subject: subject, size: Size.signLarge) } else { SignTile(icon: lesson.isMoment ? "checklist" : "calendar") }
                    VStack(alignment: .leading, spacing: 0) {
                        if let said = day ?? Words.standing(lesson, now: now) {
                            if isFirst {
                                Text(said).marked(true, .label)
                            } else {
                                Text(said).font(.app(.label, isOver ? .regular : .medium)).foregroundStyle(isOver ? Color.text3 : Color.text)
                            }
                        }
                        Text(Words.hours(lesson)).monospacedDigit().font(.app(.label)).foregroundStyle(Color.text2)
                    }
                }
                .padding(.bottom, Space.s1)
                Text(lesson.title.isEmpty ? "ללא שם" : lesson.title).font(.app(.body, .medium)).foregroundStyle(isOver ? Color.text2 : Color.text)
                    .lineLimit(textSize.isAccessibilitySize ? 3 : 1).multilineTextAlignment(.leading)
                if let theirs { Text(Words.about(theirs)).font(.app(.label)).foregroundStyle(Color.text2).lineLimit(2) }
                if case let place = Words.place(lesson.place), !place.isEmpty {
                    Label(place, icon: "mappin").font(.app(.label)).foregroundStyle(Color.text2).lineLimit(1)
                }
                Group {
                    if let theirs, let seder {
                        wayIn(theirs, notebook, seder)
                    } else {
                        Label(notebook == nil ? "מחברת חדשה" : "פתיחת המחברת", icon: notebook == nil ? "plus" : "book.closed")
                    }
                }
                .font(.app(.label, .medium))
                .foregroundStyle(Color.link)
                .padding(.top, Space.s1)
                .padding(.trailing, canRecord && late == nil ? Size.control : 0)
                // The key itself lies over the card: a key inside a key is not pressed.
                if let late { adding(late).padding(.trailing, canRecord ? Size.control : 0).hidden() }
            }
            .padding(Space.s4)
            .frame(width: Size.dayCard(textSize), alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background { RoundedRectangle(cornerRadius: Radius.surface, style: .continuous).fill(Color.box).modifier(Lifted(high: false)) }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .contextMenu {
            if let own = desk.own.first(where: { $0.id == lesson.own }) {
                Button("עריכת השיעור", icon: "pencil") { changing = own }
            }
            if let theirs, let seder, case let others = seder.others(of: theirs), !others.isEmpty {
                Section("קבצים של השיעור") {
                    ForEach(others) { file in
                        Button { open(file, of: lesson, seder) } label: {
                            Text(file.title)
                            Text(Words.kind(file.kind))
                            Image(icon: file.kind.icon)
                        }
                    }
                }
            }
            Menu("מחברת אחרת לשיעור הזה", icon: "book.closed") {
                ForEach(Library.shown(store.notebooks, subjects: store.subjects).prefix(30)) { other in
                    Button(other.title) {
                        if let theirs { seder?.tie(theirs, to: other.id) } else { desk.link(lesson, to: other.id) }
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("library.lesson")
        .overlay(alignment: .bottomLeading) {
            if let late, let notebook, let seder {
                Button { unlocked(notebook.id) { Task { await seder.add(late, to: notebook.id); Words.sayTrouble(of: late.id, seder) } } } label: { adding(late) }
                    .buttonStyle(PressStyle())
                    .disabled(seder.coming[late.id] != nil)
                    .padding(Space.s4)
                    .padding(.trailing, canRecord ? Size.control : 0)
                    .accessibilityIdentifier("library.lesson.add")
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if canRecord {
                RoundKey("הקלטת השיעור \(lesson.title)", "mic") {
                    guard let theirs, let seder else { return record(desk.open(lesson, style: style)) }
                    // It records at once: a file that is not here yet can be added later.
                    Task { if let notebook = await seder.open(theirs, blank: style, waits: false) { record(notebook) } }
                }
                .disabled(isRecording)
                .padding(Space.s2)
                .accessibilityIdentifier("library.lesson.record")
            }
        }
    }

    private func open(_ lesson: Lesson, _ theirs: PenToday.Lesson?) {
        guard let theirs, let seder else { return open(desk.open(lesson, style: style)) }
        chosen[lesson.id] = nil
        Task {
            if let notebook = await seder.open(theirs, blank: style) { open(notebook) } else { Words.sayTrouble(of: seder.file(of: theirs)?.id, seder) }
        }
    }

    private func open(_ file: PenFile, of lesson: Lesson, _ seder: SederDesk) {
        chosen[lesson.id] = file
        Task {
            if let notebook = await seder.open(file.id, title: file.title, of: file.course) { open(notebook) } else { Words.sayTrouble(of: file.id, seder) }
        }
    }

    /// What a tap on the platform's lesson opens, and over it why a file is not here.
    @ViewBuilder private func wayIn(_ lesson: PenToday.Lesson, _ notebook: Notebook?, _ seder: SederDesk) -> some View {
        let file = seder.file(of: lesson), other = chosen[SederDesk.key(lesson)]
        let isComing = [file, other].contains { $0.map { seder.coming[$0.id] != nil } ?? false }
        if !isComing, let said = [other, file].lazy.compactMap({ $0.flatMap { Words.trouble(of: $0.id, seder) } }).first {
            Text(said).fontWeight(.regular).foregroundStyle(Color.caution)
        }
        HStack(spacing: Space.s2) {
            if notebook != nil {
                Label("פתיחת המחברת", icon: "book.closed")
            } else if let file {
                if seder.coming[file.id] != nil || seder.failed[file.id] != nil {
                    Label("פתיחה בלי הקובץ", icon: "plus")
                } else {
                    Label(file.title, icon: file.kind.icon).lineLimit(2)
                }
            } else {
                Label("מחברת חדשה", icon: "plus")
            }
            if isComing { ProgressView().controlSize(.small).accessibilityLabel("הקובץ בדרך") }
        }
    }

    private func adding(_ file: PenFile) -> some View {
        Label(file.kind == .slides ? "להוסיף את המצגת" : "להוסיף את הקובץ", icon: "plus")
            .font(.app(.label, .medium)).foregroundStyle(Color.link)
            .frame(minHeight: Size.control, alignment: .leading)
            .contentShape(Rectangle())
    }
}

/// A picture on a soft ground, as large as the mark of a subject: what a card is of, when no subject says it.
struct SignTile: View {
    let icon: String

    var body: some View {
        Image(icon: icon).font(.iconBar).foregroundStyle(Color.icon)
            .frame(width: Size.signLarge, height: Size.signLarge)
            .background(Color.field, in: RoundedRectangle(cornerRadius: Size.signLarge / 3.4, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension Words {
    /// Why a file that was asked for is not here. Nil while nothing is wrong with it. `triesAgain`:
    /// the next tap asks for it again, where on a lesson it opens a page without it.
    static func trouble(of file: UUID, _ desk: SederDesk, triesAgain: Bool = false) -> String? {
        if desk.gone.contains(file) { return "הקובץ כבר לא באתר הקורס." }
        if desk.bare[file] != nil { return Words.didNotOpen }
        if let reason = desk.reasons[file] { return reason }
        return switch desk.failed[file] {
        case nil: nil
        case .offline: "הקובץ יגיע כשתהיה רשת"
        default: triesAgain ? "הקובץ לא הגיע. אפשר לנסות שוב." : "הקובץ לא הגיע"
        }
    }

    /// The same aloud, right after a tap that opened nothing: the line came where VoiceOver had already read.
    static func sayTrouble(of file: UUID?, _ desk: SederDesk, triesAgain: Bool = false) {
        guard let said = file.flatMap({ trouble(of: $0, desk, triesAgain: triesAgain) }) else { return }
        UIAccessibility.post(notification: .announcement, argument: said)
    }
}

/// On the first screen, once the student has a notebook and while no lessons come from anywhere: the
/// day's lessons can stand here. Put away, it does not come back. It waits for the offer of a backup
/// to be answered: one thing is offered at a time.
struct CalendarOffer: View {
    @Environment(NotebookStore.self) private var store
    @Environment(CopyDesk.self) private var copies: CopyDesk?
    let desk: LessonDesk
    let open: () -> Void
    @AppStorage("told.calendar") private var told = false
    @AppStorage(BackupLine.key) private var backupTold = false
    @AppStorage(BackupLine.dateKey) private var backupToldAt = 0.0

    var body: some View {
        if !told, Launch.isOrdinary || Launch.sample == "calendar-offered",
           Self.isDue(store.liveNotebooks, inUse: desk.isInUse, backupStands: BackupLine.stands(copies, store, told: backupTold, at: backupToldAt)) {
            OfferLine(text: "השיעורים של היום יכולים להופיע כאן, עם תזכורת.", way: "חיבור היומן", key: "library.calendar", act: open) { told = true }
        }
    }

    static func isDue(_ notebooks: [Notebook], inUse: Bool, backupStands: Bool) -> Bool {
        !inUse && !backupStands && notebooks.contains { !$0.isSample }
    }
}
