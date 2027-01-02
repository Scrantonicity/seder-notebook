import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// The dates of the student in the settings of the calendar: exams and what is to be handed in, each
/// one to change, one to add, and the way to bring all of them from a syllabus.
struct DatesSection: View {
    let desk: LessonDesk
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @State private var changing: OwnDate?
    @State private var picking = false
    /// What was chosen. It opens over the whole screen, so it stays when this part is scrolled away.
    @Binding var syllabus: SyllabusFile?

    /// Paper with letters in it. A picture of a page has none.
    private static let kinds: [UTType] = [.pdf] + OfficeFile.document.types + OfficeFile.text.types

    var body: some View {
        Section {
            ForEach(desk.dates) { date in
                Button { changing = date } label: {
                    VStack(alignment: .leading, spacing: Space.nudge) {
                        Text(Words.name(date)).foregroundStyle(Color.text)
                        Text("\(Words.when(date)) · \(Words.until(desk.days(to: date)))").font(.app(.note)).foregroundStyle(Color.text2)
                    }
                    .frame(maxWidth: .infinity, minHeight: Size.control, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .accessibilityHint("עריכת המועד")
            }
            Button("מועדים מתוך סילבוס", icon: "doc.text") { picking = true }
                .accessibilityIdentifier("dates.syllabus")
                .fileImporter(isPresented: $picking, allowedContentTypes: Self.kinds) { result in
                    if case .success(let url) = result { syllabus = SyllabusFile(url: url) }
                }
            Button("הוספת מועד", icon: "plus") { changing = OwnDate(day: (Day(of: .now) + 7).name, remind: 1) }
                .accessibilityIdentifier("dates.add")
                .sheet(item: $changing) { OwnDateSheet(desk: desk, date: $0).presented(with: store, thumbnails) }
        } header: {
            Text("מבחנים והגשות")
        } footer: {
            Text("בוחרים קובץ של סילבוס, והתאריכים שכתובים בו מופיעים לבדיקה לפני שמירה. הקובץ נקרא באייפד ולא נשלח לשום מקום.")
        }
    }
}

struct SyllabusFile: Identifiable {
    let id = UUID()
    let url: URL
    /// What it says, when that is known without reading it: for a picture of this screen.
    var text: String?

    /// Nil: the file cannot be opened, or its pages are pictures.
    func read() async -> String? {
        if let text { return text }
        guard let file = try? await PickedFile.open(url) else { return nil }
        defer { file.release() }
        guard !file.isLocked else { return nil }
        var text = ""
        // ponytail: a page at a time on the main actor, up to a hundred pages. A syllabus has five.
        for at in 0..<min(file.document.pageCount, 100) {
            text += (file.document.page(at: at)?.string ?? "") + "\n"
            await Task.yield()
        }
        return text.count { $0.isLetter } < 20 ? nil : text
    }
}

/// What was found in a syllabus, to go over before it is kept: which are right, what each is called and its day.
struct SyllabusSheet: View {
    let desk: LessonDesk
    let file: SyllabusFile
    @Environment(\.dismiss) private var dismiss
    @State private var course = ""
    @State private var found: [SyllabusDates.Found] = []
    @State private var chosen: Set<UUID> = []
    @State private var past = 0
    @State private var remind: Int? = 1
    @State private var state = Reading.busy

    private enum Reading { case busy, done, unread }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "מועדים מהסילבוס") {
                RoundKey("ביטול", "xmark", raised: true) { dismiss() }
            } trailing: {
                RoundKey("שמירה", "checkmark", filled: true) { keep() }
                    .disabled(chosen.isEmpty)
                    .accessibilityIdentifier("syllabus.save")
            }
            switch state {
            case .busy: ProgressView("קורא את הקובץ…").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .unread: nothing("אי אפשר לקרוא את הקובץ", "כנראה שהעמודים סרוקים כתמונה, או שהקובץ נעול בסיסמה. אפשר להוסיף את המועדים ביד.")
            case .done where found.isEmpty:
                nothing("לא נמצאו מועדים", past > 0 ? "כל התאריכים שבקובץ כבר עברו. אולי זה סילבוס של שנה קודמת." : "בקובץ אין תאריכים של מבחנים או הגשות. אפשר להוסיף אותם ביד.")
            case .done: list
            }
        }
        .background(Color.ground)
        .frame(idealWidth: Space.steps(145), idealHeight: Space.steps(180))
        .fittedSheet()
        .task {
            course = SyllabusDates.course(of: file.url.deletingPathExtension().lastPathComponent)
            guard let text = await file.read() else { return state = .unread }
            let read = SyllabusDates.read(text, today: Day(of: .now))
            (found, past) = (read.coming, read.past)
            chosen = Set(found.filter { $0.isLikely && !$0.title.isEmpty }.map(\.id))
            state = .done
        }
    }

    private var list: some View {
        Form {
            Section {
                LabeledContent("קורס") {
                    TextField("שם הקורס", text: $course).multilineTextAlignment(.trailing).accessibilityIdentifier("syllabus.course")
                }
                ReminderPicker(remind: $remind)
            }
            Section {
                ForEach($found) { $date in row($date) }
            } header: {
                Text(chosen.count == 1 ? "מועד אחד יישמר" : "\(chosen.count) מועדים יישמרו")
            } footer: {
                Text("כדאי להשוות לסילבוס: הקריאה היא לפי תאריכים ומילים, ויכולה לפספס." + (past > 0 ? " תאריכים שכבר עברו לא מופיעים." : ""))
            }
        }
        .formStyle(.grouped)
    }

    private func row(_ date: Binding<SyllabusDates.Found>) -> some View {
        let found = date.wrappedValue, on = chosen.contains(found.id)
        return HStack(spacing: Space.s2) {
            Button { chosen.formSymmetricDifference([found.id]) } label: { SelectionMark(on: on).modifier(TapTarget()) }
                .buttonStyle(PressStyle())
                .accessibilityLabel(found.title.isEmpty ? "מועד בלי שם" : found.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            VStack(alignment: .leading, spacing: 0) {
                TextField("שם המועד", text: date.title)
                if let minute = found.minute { Text("בשעה \(SaveState.time(AppLook.date(at: minute)))").font(.app(.note)).foregroundStyle(Color.text2) }
            }
            DatePicker("תאריך", selection: DayBinding.date(date.day), displayedComponents: .date).labelsHidden()
        }
        .opacity(on ? 1 : 0.6)
    }

    private func nothing(_ title: String, _ text: String) -> some View {
        ContentUnavailableView(title, icon: "doc.text", description: Text(text)).frame(maxHeight: .infinity)
    }

    private func keep() {
        let name = course.trimmingCharacters(in: .whitespacesAndNewlines), desk = desk
        let dates = found.filter { chosen.contains($0.id) }.map { OwnDate(title: $0.title, course: name, day: $0.day.name, minute: $0.minute, remind: remind) }
        Task { await desk.keep(dates) }
        dismiss()
    }
}

/// One date by hand: what it is, of which course, when, and whether a reminder comes.
struct OwnDateSheet: View {
    let desk: LessonDesk
    @State var date: OwnDate
    @Environment(\.dismiss) private var dismiss
    /// As it was when the sheet opened: saving does not change its words on the way out.
    @State private var isNew = true

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: isNew ? "מועד חדש" : "עריכת המועד") {
                RoundKey("ביטול", "xmark", raised: true) { dismiss() }
            } trailing: {
                RoundKey("שמירה", "checkmark", filled: true) {
                    let desk = desk, date = date
                    Task { await desk.keep([date]) }
                    dismiss()
                }
                .disabled(!date.isReady)
                .accessibilityIdentifier("date.save")
            }
            Form {
                Section {
                    TextField("מה יש, למשל מבחן מועד א", text: $date.title).accessibilityIdentifier("date.title")
                    TextField("קורס, אם רוצים", text: $date.course)
                }
                Section {
                    DatePicker("תאריך", selection: DayBinding.date(Binding(get: { Day(name: date.day) ?? Day(of: .now) }, set: { date.day = $0.name })), displayedComponents: .date)
                    Toggle("בשעה מסוימת", isOn: Binding(get: { date.minute != nil }, set: { date.minute = $0 ? 9 * 60 : nil }))
                    if let minute = date.minute {
                        DatePicker("שעה", selection: Binding(get: { AppLook.date(at: minute) }, set: { date.minute = AppLook.minute(of: $0) }), displayedComponents: .hourAndMinute)
                    }
                    ReminderPicker(remind: $date.remind)
                }
                if !isNew {
                    Section {
                        Button("מחיקת המועד", role: .destructive) {
                            desk.remove(date: date.id)
                            dismiss()
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .background(Color.ground)
        .frame(idealWidth: Size.smallSheet)
        .presentationDetents([.large])
        .fittedSheet(vertical: false)
        .onAppear { isNew = !desk.dates.contains { $0.id == date.id } }
    }
}

private struct ReminderPicker: View {
    @Binding var remind: Int?

    var body: some View {
        Picker("תזכורת", selection: $remind) {
            ForEach([nil, 1, 3, 7] as [Int?], id: \.self) { Text(Words.daysBefore($0)).tag($0) }
        }
        .accessibilityIdentifier("date.remind")
    }
}

/// A day, for the system's date picker: noon of it where the student is.
private enum DayBinding {
    static func date(_ day: Binding<Day>) -> Binding<Date> {
        Binding(get: {
            let parts = day.wrappedValue.parts
            return Calendar(identifier: .gregorian).date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: 12)) ?? .now
        }, set: { day.wrappedValue = Day(of: $0) })
    }
}

/// On the first screen: the exams and hand-ins of the next three weeks, the nearest first.
struct ComingDates: View {
    let desk: LessonDesk
    /// Only of this course, on its own screen.
    var course: UUID?
    let open: (UUID) -> Void
    let go: (LibraryPlace) -> Void
    /// Opens the sheet of the file to hand in, of an assignment's notebook.
    let handIn: (Notebook) -> Void
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(SederDesk.self) private var seder: SederDesk?
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var changing: OwnDate?

    var body: some View {
        let all = DateAhead.shown(DateAhead.all(desk.coming(), seder?.dates(past: DateAhead.stays) ?? []), days: { desk.days(to: $0) },
                                  state: { store.notebook(answering: $0.id)?.handInState })
        let coming = course.map { course in all.filter { $0.isOf(course, named: seder?.name(of: course) ?? "") } } ?? all
        if !coming.isEmpty {
            VStack(alignment: .leading, spacing: Space.s3) {
                Text("מועדים קרובים").font(.appTitle(.heading)).foregroundStyle(Color.text).padding(.horizontal, LibraryView.margin)
                    .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: Space.s3) { ForEach(coming) { card($0) } }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, LibraryView.margin)
                        .padding(.vertical, Space.s2) // for the shadows
                        .animation(Motion.move, value: coming.map(\.id))
                }
            }
            .padding(.bottom, Space.steps(9))
            .sheet(item: $changing) { OwnDateSheet(desk: desk, date: $0).presented(with: store, thumbnails) }
        }
    }

    /// An assignment has a key of its own under the words; any other date is one key, all of it.
    @ViewBuilder private func card(_ ahead: DateAhead) -> some View {
        if let assignment = ahead.assignment, let seder {
            let notebook = store.notebook(answering: assignment.id), state = notebook?.handInState ?? .fresh
            VStack(alignment: .leading, spacing: 0) {
                Button { choose(ahead) } label: { words(ahead, isQuiet: state.isMarked).contentShape(Rectangle()) }
                    .buttonStyle(PressStyle())
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("פתיחת המטלה")
                    .accessibilityIdentifier("library.date")
                Spacer(minLength: Space.s3)
                VStack(alignment: .leading, spacing: Space.s3) {
                    if let said = Words.handIn(state, now: store.now(), brief: true) {
                        HStack(spacing: Space.s1) {
                            if state.isMarked { Image(icon: "checkmark").font(.iconSmall).accessibilityHidden(true) }
                            Text(said).font(.app(.label, .medium)).monospacedDigit()
                        }
                        .foregroundStyle(state.isBehind ? Color.caution : Color.text2)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("library.date.state")
                    } else if let file = assignment.file, let said = Words.trouble(of: file, seder) {
                        Text(said).font(.app(.label)).foregroundStyle(Color.caution)
                    }
                    key(assignment, notebook, state, seder)
                }
            }
            .modifier(DateCard())
        } else { plain(ahead) }
    }

    /// What is done next with an assignment: one key, and only one.
    @ViewBuilder private func key(_ assignment: CourseDate, _ notebook: Notebook?, _ state: HandIn.State, _ seder: SederDesk) -> some View {
        Group {
            switch state {
            case .fresh:
                let file = assignment.file, isComing = file.map { seder.coming[$0] != nil } ?? false
                let failed = notebook == nil && file.map { Words.trouble(of: $0, seder) != nil } ?? false
                Button { choose(.course(assignment)) } label: {
                    HStack(spacing: Space.s2) {
                        Text(!failed ? "פתיחת המטלה" : seder.isWithoutFile(assignment) ? "מחברת בלי הקובץ" : "לנסות שוב")
                        if isComing { ProgressView().controlSize(.small).tint(.white).accessibilityLabel("הקובץ בדרך") }
                    }
                }
                .buttonStyle(KeyStyle(filled: true, wide: true))
            case .out:
                Button(Words.marks) { if let notebook { store.markHandedIn(true, in: notebook.id) } }.buttonStyle(KeyStyle(wide: true))
            case .changed:
                Button("להגשה") { if let notebook { handIn(notebook) } }.buttonStyle(KeyStyle(wide: true))
            case .marked:
                Button(Words.takesMarkBack) { if let notebook { store.markHandedIn(false, in: notebook.id) } }
                    .font(.app(.label, .medium)).foregroundStyle(Color.link).frame(minHeight: Size.control).contentShape(Rectangle())
                    .buttonStyle(PressStyle())
            }
        }
        .accessibilityIdentifier("library.date.key")
    }

    private func plain(_ ahead: DateAhead) -> some View {
        Button { choose(ahead) } label: {
            VStack(alignment: .leading, spacing: Space.s1) {
                words(ahead)
                if case .course(let theirs) = ahead, let file = theirs.file, let seder { wayIn(file, of: theirs.course, seder) }
            }
            .modifier(DateCard())
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .allowsHitTesting(leads(ahead))
        .accessibilityElement(children: .combine)
        .accessibilityRemoveTraits(leads(ahead) ? [] : .isButton)
        .accessibilityIdentifier("library.date")
    }

    /// What it is, of which course, and when. `isQuiet`: it was marked, and asks for nothing.
    private func words(_ ahead: DateAhead, isQuiet: Bool = false) -> some View {
        let date = ahead.date, days = desk.days(to: date), isLarge = textSize.isAccessibilitySize
        // Today's and tomorrow's day alone is filled.
        let isNear = (0..<2).contains(days) && !isQuiet
        return VStack(alignment: .leading, spacing: Space.s1) {
            HStack(spacing: Space.s3) {
                SignTile(icon: ahead.isExam ? "graduationcap" : "checklist")
                Text(Words.until(days)).font(.app(.label, .medium)).foregroundStyle(isNear ? .white : isQuiet ? Color.text2 : Color.text).lineLimit(1)
                    .padding(.horizontal, isNear ? Space.s3 : 0)
                    .padding(.vertical, Space.nudge)
                    .background { if isNear { RoundedRectangle(cornerRadius: Radius.small, style: .continuous).fill(Color.keyFill) } }
            }
            .padding(.bottom, Space.s1)
            Text(date.title).font(.app(.body, .medium)).foregroundStyle(isQuiet ? Color.text2 : Color.text).lineLimit(isLarge ? 4 : 2).multilineTextAlignment(.leading)
            if course == nil, !date.course.isEmpty { Text(date.course).font(.app(.label)).foregroundStyle(Color.text2).lineLimit(isLarge ? 2 : 1) }
            Text(Words.when(date)).font(.app(.label)).foregroundStyle(Color.text2).lineLimit(isLarge ? 2 : 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// On the course's own screen, one of the platform's with no file, or whose file was deleted, has nowhere to go.
    private func leads(_ ahead: DateAhead) -> Bool {
        guard course != nil, case .course(let date) = ahead else { return true }
        return date.file.map { seder?.gone.contains($0) != true } ?? false
    }

    /// One kept by hand opens to be changed; an assignment opens its own notebook; an exam or a quiz
    /// opens its file to write on, or the subject of its course when there is none. A file that did
    /// not open is tried again.
    private func choose(_ ahead: DateAhead) {
        switch ahead {
        case .own(let date): changing = date
        case .course(let date):
            guard let seder else { return }
            if let assignment = ahead.assignment {
                Task { if let notebook = await seder.open(assignment: assignment) { open(notebook) } else { Words.sayTrouble(of: assignment.file, seder) } }
                return
            }
            guard let file = date.file, !seder.gone.contains(file) else {
                return go(seder.subject(of: date.course).map { .subject($0.id) } ?? .notebooks)
            }
            Task {
                if let notebook = await seder.open(file, title: date.date.title, of: date.course) { open(notebook) } else { Words.sayTrouble(of: file, seder) }
            }
        }
    }

    @ViewBuilder private func wayIn(_ file: UUID, of course: UUID?, _ seder: SederDesk) -> some View {
        let said = Words.trouble(of: file, seder)
        if let said { Text(said).font(.app(.label)).foregroundStyle(Color.caution) }
        if !seder.gone.contains(file) {
            HStack(spacing: Space.s2) {
                let isHere = seder.notebook(with: file, of: course) != nil
                if said != nil, !isHere { Label("לנסות שוב", icon: "arrow.clockwise") } else {
                    Label(isHere ? "פתיחת המחברת" : "פתיחת הקובץ", icon: isHere ? "book.closed" : "doc.text")
                }
                if seder.coming[file] != nil { ProgressView().controlSize(.small).accessibilityLabel("הקובץ בדרך") }
            }
            .font(.app(.label, .medium)).foregroundStyle(Color.link)
            .padding(.top, Space.s1)
        }
    }
}

/// The ground of a date's card, as tall as the tallest beside it.
private struct DateCard: ViewModifier {
    @Environment(\.dynamicTypeSize) private var textSize

    func body(content: Content) -> some View {
        content
            .padding(Space.s4)
            .frame(width: Size.dayCard(textSize), alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background { RoundedRectangle(cornerRadius: Radius.surface, style: .continuous).fill(Color.box).modifier(Lifted(high: false)) }
    }
}
