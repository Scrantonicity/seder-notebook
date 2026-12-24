import SwiftUI

/// Today's lessons over the notebooks: a tap opens a lesson's notebook, or makes one with its name,
/// and the microphone on it does that and records in it.
struct LessonsRow: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    let desk: LessonDesk
    /// The page a notebook made here begins with.
    let style: PageStyle
    /// Something is being recorded already, and one recording is made at a time.
    let isRecording: Bool
    let open: (UUID) -> Void
    let record: (UUID) -> Void
    /// The lesson by hand whose sheet is open.
    @State private var changing: OwnLesson?

    var body: some View {
        if !desk.today.isEmpty {
            // Drawn again each minute, for what is about to begin.
            TimelineView(.everyMinute) { time in
                VStack(alignment: .leading, spacing: Space.s3) {
                    Text("השיעורים של היום").font(.appTitle(.heading)).foregroundStyle(Color.text).padding(.horizontal, LibraryView.margin)
                        .accessibilityAddTraits(.isHeader)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: Space.s3) {
                            ForEach(desk.today) { card($0, now: time.date) }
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

    private func card(_ lesson: Lesson, now: Date) -> some View {
        let notebook = desk.notebook(of: lesson), isOver = lesson.standing(at: now) == .over
        // Not on a lesson that ended, nor on something to hand in.
        let canRecord = !isOver && !lesson.isMoment
        let subject = notebook.flatMap { Library.subject(of: $0, in: store.subjects) }
        return Button { open(desk.open(lesson, style: style)) } label: {
            VStack(alignment: .leading, spacing: Space.s1) {
                HStack(spacing: Space.s2) {
                    if let subject { SubjectMark(subject: subject) }
                    Text(Words.hours(lesson)).monospacedDigit().foregroundStyle(Color.text2)
                    if let said = Words.standing(lesson, now: now) {
                        Text(said).foregroundStyle(isOver ? Color.text3 : Color.text)
                    }
                }
                .font(.app(.label))
                Text(lesson.title.isEmpty ? "ללא שם" : lesson.title).font(.app(.body, .medium)).foregroundStyle(Color.text).lineLimit(1)
                if let place = lesson.place, !place.isEmpty { Text(place).font(.app(.label)).foregroundStyle(Color.text3).lineLimit(1) }
                Label(notebook == nil ? "מחברת חדשה" : "פתיחת המחברת", icon: notebook == nil ? "plus" : "book.closed")
                    .font(.app(.label, .medium))
                    .foregroundStyle(Color.link)
                    .padding(.top, Space.s1)
                    .padding(.trailing, canRecord ? Size.control : 0)
            }
            .padding(Space.s4)
            .frame(width: Space.steps(52), alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background { RoundedRectangle(cornerRadius: Radius.surface, style: .continuous).fill(Color.box).modifier(Lifted(high: false)) }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .contextMenu {
            if let own = desk.own.first(where: { $0.id == lesson.own }) {
                Button("עריכת השיעור", icon: "pencil") { changing = own }
            }
            Menu("מחברת אחרת לשיעור הזה", icon: "book.closed") {
                ForEach(Library.shown(store.notebooks, subjects: store.subjects).prefix(30)) { other in
                    Button(other.title) { desk.link(lesson, to: other.id) }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("library.lesson")
        .overlay(alignment: .bottomTrailing) {
            if canRecord {
                RoundKey("הקלטת השיעור \(lesson.title)", "mic") { record(desk.open(lesson, style: style)) }
                    .disabled(isRecording)
                    .padding(Space.s2)
                    .accessibilityIdentifier("library.lesson.record")
            }
        }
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
           Self.isDue(store.liveNotebooks, inUse: desk.isInUse, backupStands: copies != nil && copies?.place == nil && BackupLine.isOffered(told: backupTold, at: backupToldAt) && BackupLine.isDue(store.liveNotebooks) && Launch.isOrdinary) {
            OfferLine(text: "השיעורים של היום יכולים להופיע כאן, עם תזכורת.", way: "חיבור היומן", key: "library.calendar", act: open) { told = true }
        }
    }

    static func isDue(_ notebooks: [Notebook], inUse: Bool, backupStands: Bool) -> Bool {
        !inUse && !backupStands && notebooks.contains { !$0.isSample }
    }
}
