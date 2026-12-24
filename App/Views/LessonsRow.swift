import SwiftUI

/// Today's lessons over the notebooks: a tap opens a lesson's notebook, or makes one with its name.
struct LessonsRow: View {
    @Environment(NotebookStore.self) private var store
    let desk: LessonDesk
    /// The page a notebook made here begins with.
    let style: PageStyle
    let open: (UUID) -> Void

    var body: some View {
        if desk.isOn, !desk.today.isEmpty {
            // Drawn again each minute, for what is about to begin.
            TimelineView(.everyMinute) { time in
                VStack(alignment: .leading, spacing: Space.s3) {
                    Text("היום").font(.app(.label, .medium)).foregroundStyle(Color.text2).padding(.horizontal, LibraryView.margin)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: Space.s3) {
                            ForEach(desk.today) { card($0, now: time.date) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, LibraryView.margin)
                    }
                }
            }
            .padding(.bottom, Space.s6)
        }
    }

    private func card(_ lesson: Lesson, now: Date) -> some View {
        let notebook = desk.notebook(of: lesson), isOver = lesson.standing(at: now) == .over
        return Button { open(desk.open(lesson, style: style)) } label: {
            VStack(alignment: .leading, spacing: Space.s1) {
                HStack(spacing: Space.s2) {
                    Text(Words.hours(lesson)).monospacedDigit().foregroundStyle(Color.text2)
                    if let said = Words.standing(lesson, now: now) {
                        Text(said).foregroundStyle(isOver ? Color.text3 : Color.text)
                    }
                }
                .font(.app(.label))
                Text(lesson.title.isEmpty ? "ללא שם" : lesson.title).font(.app(.body, .medium)).foregroundStyle(Color.text).lineLimit(1)
                if let place = lesson.place, !place.isEmpty { Text(place).font(.app(.label)).foregroundStyle(Color.text3).lineLimit(1) }
                Label(notebook == nil ? "מחברת חדשה" : "פתיחת המחברת", systemImage: notebook == nil ? "plus" : "book.closed")
                    .font(.app(.label, .medium))
                    .foregroundStyle(Color.link)
                    .padding(.top, Space.s1)
            }
            .padding(Space.s4)
            .frame(width: Space.steps(52), alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .contextMenu {
            Menu("מחברת אחרת לשיעור הזה", systemImage: "book.closed") {
                ForEach(Library.shown(store.notebooks, subjects: store.subjects).prefix(30)) { other in
                    Button(other.title) { desk.link(lesson, to: other.id) }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("library.lesson")
    }
}

/// Turns today's lessons on and off, and chooses the calendars they come from.
struct LessonSettings: View {
    let desk: LessonDesk
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section {
                Toggle("השיעורים של היום בספרייה", isOn: Binding(get: { desk.isOn }, set: { on in
                    if on { Task { await desk.turnOn() } } else { desk.turnOff() }
                }))
                .accessibilityIdentifier("lessons.on")
            } footer: {
                Text("לחיצה על שיעור פותחת את המחברת שלו, או מחברת חדשה בשם שלו. האפליקציה רק קוראת את היומן של האייפד, לא משנה בו כלום ולא שולחת ממנו כלום.")
            }
            if desk.isRefused {
                Section {
                    Text("האייפד לא נותן לאפליקציה לקרוא את היומן. אפשר לאשר זאת בהגדרות האייפד.")
                    Button("הגדרות האייפד") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                }
            }
            let calendars = desk.calendars
            if !calendars.isEmpty {
                Section {
                    ForEach(calendars) { calendar in
                        Toggle(isOn: Binding(get: { !desk.hidden.contains(calendar.id) }, set: { desk.show($0, calendar: calendar.id) })) {
                            Text(calendar.title)
                            if !calendar.account.isEmpty { Text(calendar.account) }
                        }
                    }
                } header: {
                    Text("יומנים")
                } footer: {
                    Text("יומן של הלימודים שיש לו קישור מוסיפים באפליקציית היומן של האייפד, והוא מופיע גם כאן.")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("שיעורי היום")
        .navigationBarTitleDisplayMode(.inline)
    }
}
