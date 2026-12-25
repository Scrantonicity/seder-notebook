import SwiftUI

/// Where today's lessons come from (the iPad's calendars, a timetable's link, or the student's own
/// hand), whether a reminder comes before them, and the dates of exams and of what is to be handed in.
struct LessonSettings: View {
    /// The one name of this screen, on every row that leads here.
    static let title = "יומן ותזכורות"

    let desk: LessonDesk
    @Environment(\.openURL) private var openURL
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @State private var changing: OwnLesson?
    @State private var syllabus: SyllabusFile?
    @State private var address = ""
    @State private var isConnecting = false
    @State private var trouble: Timetable.Trouble?

    var body: some View {
        Form {
            fromCalendar
            fromLink
            byHand
            DatesSection(desk: desk, syllabus: $syllabus)
            reminders
        }
        .formStyle(.grouped)
        .navigationTitle(Self.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $changing) { OwnLessonSheet(desk: desk, lesson: $0).presented(with: store, thumbnails) }
        .sheet(item: $syllabus) { SyllabusSheet(desk: desk, file: $0).presented(with: store, thumbnails) }
        .task {
            // The pictures of what stands over this screen, and of a link that was not one.
            if Launch.sample == "lesson-new" { changing = Launch.ownLesson }
            if Launch.sample == "syllabus" { syllabus = SyllabusFile(url: URL(filePath: "/סילבוס סטטיסטיקה א.pdf"), text: Launch.syllabus) }
            if Launch.sample == "lessons-link" {
                address = "https://example.org/calendar"
                try? await Task.sleep(for: .seconds(1)) // after the change of the address, which clears it
                trouble = .noTimetable
            }
        }
    }

    // MARK: The iPad's calendars

    @ViewBuilder private var fromCalendar: some View {
        Section {
            Toggle("השיעורים מהיומן של האייפד", isOn: Binding(get: { desk.isOn }, set: { on in
                if on { Task { await desk.turnOn() } } else { desk.turnOff() }
            }))
            .accessibilityIdentifier("lessons.on")
            if desk.isRefused {
                Text("האייפד לא נותן לאפליקציה לקרוא את היומן. אפשר לאשר זאת בהגדרות האייפד.")
                systemSettings
            }
        } footer: {
            Text("השיעורים מופיעים בראש הספרייה. גם יומן של Google או Outlook מופיע כאן, אחרי שמוסיפים את החשבון ליומן בהגדרות האייפד. לחיצה על שיעור פותחת את המחברת שלו, או מחברת חדשה בשם שלו. האפליקציה רק קוראת את היומן של האייפד, לא משנה בו כלום ולא שולחת ממנו כלום.")
        }
        let calendars = desk.calendars
        if !calendars.isEmpty {
            Section("יומנים") {
                ForEach(calendars) { calendar in
                    Toggle(isOn: Binding(get: { !desk.hidden.contains(calendar.id) }, set: { desk.show($0, calendar: calendar.id) })) {
                        Text(calendar.title)
                        if !calendar.account.isEmpty { Text(calendar.account) }
                    }
                }
            }
        }
    }

    private var systemSettings: some View {
        Button("הגדרות האייפד") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
    }

    // MARK: The link of a timetable

    private var fromLink: some View {
        Section {
            ForEach(desk.timetables) { link in
                HStack(spacing: Space.s3) {
                    VStack(alignment: .leading, spacing: Space.nudge) {
                        Text(link.name).foregroundStyle(Color.text)
                        Group {
                            if desk.silent.contains(link.id) {
                                Text("האתר לא ענה. אלה השיעורים מהעדכון האחרון.").foregroundStyle(Color.caution)
                            } else if let read = link.read {
                                Text("עודכן: \(Words.moment(read))").foregroundStyle(Color.text2)
                            }
                        }
                        .font(.app(.note))
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                    RoundKey("הסרת \(link.name)", "trash", raised: true) { desk.disconnect(link.id) }
                }
            }
            HStack(spacing: Space.s3) {
                TextField("הדבקת הקישור", text: $address)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit(connect)
                    .onChange(of: address) { trouble = nil }
                    .accessibilityIdentifier("lessons.link")
                if isConnecting {
                    ProgressView().accessibilityLabel("מתחבר למערכת השעות")
                } else {
                    Button("חיבור", action: connect)
                        .disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("lessons.connect")
                }
            }
            .frame(minHeight: Size.control)
            if let trouble {
                Text(Words.trouble(trouble)).foregroundStyle(Color.caution).accessibilityIdentifier("lessons.trouble")
            }
        } header: {
            Text("קישור למערכת השעות")
        } footer: {
            Text("באתר הלימודים מעתיקים את הקישור לייצוא היומן (iCal) ומדביקים כאן. השיעורים מתעדכנים לבד. הכתובת נשמרת רק באייפד, והאפליקציה לא שולחת לאתר שום דבר עליך.")
        }
    }

    private func connect() {
        guard !isConnecting else { return }
        isConnecting = true
        Task {
            let found = await desk.connect(address)
            isConnecting = false
            trouble = found
            if let found { UIAccessibility.post(notification: .announcement, argument: Words.trouble(found)) } else { address = "" }
        }
    }

    // MARK: By hand

    private var byHand: some View {
        Section("שיעורים שהוספת") {
            ForEach(desk.own) { lesson in
                Button { changing = lesson } label: {
                    VStack(alignment: .leading, spacing: Space.nudge) {
                        Text(lesson.title).foregroundStyle(Color.text)
                        Text(Words.times(lesson)).font(.app(.note)).foregroundStyle(Color.text2)
                    }
                    .frame(maxWidth: .infinity, minHeight: Size.control, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .accessibilityHint("עריכת השיעור")
            }
            Button("הוספת שיעור", icon: "plus") { changing = OwnLesson() }
                .accessibilityIdentifier("lessons.add")
        }
    }

    // MARK: Before a lesson

    private var reminders: some View {
        Section {
            Picker("תזכורת לפני שיעור", selection: Binding(get: { desk.before }, set: { minutes in Task { await desk.remind(minutes) } })) {
                ForEach(OwnLessonSheet.reminders, id: \.self) { Text(Words.before($0)).tag($0) }
            }
            .accessibilityIdentifier("lessons.remind")
            if desk.isMuted {
                Text("האייפד לא מציג תזכורות מהאפליקציה. אפשר לאשר אותן בהגדרות האייפד.").foregroundStyle(Color.caution)
                systemSettings
            }
        } footer: {
            Text("בשיעור שהוספת אפשר לבחור זמן אחר, או לוותר על התזכורת.")
        }
    }
}

/// A lesson by hand: its name, its days, its hour, how long it is and whether a reminder comes.
struct OwnLessonSheet: View {
    let desk: LessonDesk
    @State var lesson: OwnLesson
    @Environment(\.dismiss) private var dismiss

    static let reminders = [0, 5, 10, 15, 30, 60]
    private static let lengths = Array(stride(from: 30, through: 300, by: 15))

    /// As it was when the sheet opened: saving does not change its words on the way out.
    @State private var isNew = true

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: isNew ? "שיעור חדש" : "עריכת השיעור") {
                RoundKey("ביטול", "xmark", raised: true) { dismiss() }
            } trailing: {
                RoundKey("שמירה", "checkmark", filled: true) {
                    let desk = desk, lesson = lesson
                    Task { await desk.keep(lesson) }
                    dismiss()
                }
                .disabled(!lesson.isReady)
                .accessibilityIdentifier("lesson.save")
            }
            Form {
                Section {
                    TextField("שם השיעור", text: $lesson.title).accessibilityIdentifier("lesson.title")
                }
                Section("ימים") { days }
                Section {
                    DatePicker("שעת התחלה", selection: Binding(get: { AppLook.date(at: lesson.start) }, set: { lesson.start = AppLook.minute(of: $0) }),
                               displayedComponents: .hourAndMinute)
                    Picker("משך", selection: $lesson.length) {
                        ForEach(Self.lengths, id: \.self) { Text(Words.length($0)).tag($0) }
                    }
                    Picker("תזכורת", selection: $lesson.remind) {
                        Text("כמו בשאר השיעורים").tag(Int?.none)
                        ForEach(Self.reminders, id: \.self) { Text(Words.before($0)).tag(Int?.some($0)) }
                    }
                    .accessibilityIdentifier("lesson.remind")
                }
                if !isNew {
                    Section {
                        Button("מחיקת השיעור", role: .destructive) {
                            desk.remove(lesson.id)
                            dismiss()
                        }
                    } footer: {
                        Text("המחברת של השיעור נשארת.")
                    }
                }
            }
            .formStyle(.grouped)
        }
        .background(Color.ground)
        .frame(idealWidth: Size.smallSheet)
        .presentationDetents([.large])
        .fittedSheet(vertical: false)
        .onAppear { isNew = !desk.own.contains { $0.id == lesson.id } }
    }

    private var days: some View {
        HStack(spacing: Space.s1) {
            ForEach(1...7, id: \.self) { day in
                let chosen = lesson.days.contains(day)
                Button { lesson.days.formSymmetricDifference([day]) } label: {
                    Text(Day.weekdayLetters[day - 1])
                        .font(.app(.body, .medium))
                        .foregroundStyle(chosen ? .white : Color.text)
                        .frame(width: Size.control, height: Size.control)
                        .background(chosen ? Color.accent : Color.field, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(PressStyle())
                .frame(maxWidth: .infinity)
                .accessibilityLabel("יום \(Day.weekdays[day - 1])")
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .accessibilityIdentifier("lesson.days")
    }
}
