@preconcurrency import EventKit
import Foundation
import Observation

/// A lesson of today: from the iPad's calendar, from a timetable's link, or added by hand.
nonisolated struct Lesson: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    var place: String?
    /// How many minutes before it a reminder comes, when that was chosen for it alone.
    var remind: Int?
    /// The lesson by hand that it is one time of (`OwnLesson`).
    var own: UUID?

    /// Something to hand in has an hour and no length.
    var isMoment: Bool { end <= start }

    /// Where it stands at a moment.
    enum Standing: Equatable { case later, soon, now, over }

    func standing(at now: Date) -> Standing {
        if now >= end { return .over }
        if now >= start { return .now }
        return start.timeIntervalSince(now) <= 60 * 60 ? .soon : .later
    }

    /// Whether another source has this very lesson: from the same minute, and until the same
    /// minute or by the same name.
    func isSame(as other: Lesson) -> Bool {
        abs(start.timeIntervalSince(other.start)) < 60 && (abs(end.timeIntervalSince(other.end)) < 60 || Library.areAlike(title, other.title))
    }
}

/// One of the iPad's calendars, for choosing which ones are shown.
nonisolated struct LessonCalendar: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    /// The account it comes from.
    let account: String
}

/// Where lessons come from. The iPad's calendar is only ever read: there is nothing here that writes.
struct LessonSource {
    var isAllowed: () -> Bool
    var ask: () async -> Bool
    var calendars: () -> [LessonCalendar]
    /// What is in the calendars between two moments, but for those whose ids are given.
    var lessons: (DateInterval, Set<String>) -> [Lesson]
    /// What is at the address of a timetable.
    var fetch: (URL) async throws -> Data = { _ in throw Timetable.Trouble.noAnswer }

    /// The iPad's own calendar, with every account the student has in it. Nothing is asked and
    /// nothing is read before `ask`.
    static func ofDevice() -> LessonSource {
        let events = EKEventStore()
        return LessonSource(
            isAllowed: { EKEventStore.authorizationStatus(for: .event) == .fullAccess },
            ask: { (try? await events.requestFullAccessToEvents()) ?? false },
            calendars: {
                events.calendars(for: .event).map { LessonCalendar(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "") }
                    .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
            },
            // ponytail: read on the main actor, one day of a calendar on the iPad; off it if a day ever takes long.
            lessons: { day, hidden in
                let shown = events.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
                guard !shown.isEmpty else { return [] }
                return events.events(matching: events.predicateForEvents(withStart: day.start, end: day.end, calendars: shown))
                    .filter { !$0.isAllDay && $0.status != .canceled }
                    .map { event in
                        // Each week's lesson has the id of the whole row of them, so its time is part of it here.
                        Lesson(id: "\(event.calendarItemIdentifier) \(event.startDate.timeIntervalSince1970)",
                               title: event.title ?? "", start: event.startDate, end: event.endDate, place: event.location)
                    }
            },
            fetch: { try await Timetable.fetch($0) })
    }
}

/// Today's lessons in the library, and the notebook each one has. They come from the iPad's
/// calendar once the student turns it on, from the links of timetables, and from what the student
/// wrote in by hand.
@Observable
final class LessonDesk {
    /// The iPad's calendar is read.
    private(set) var isOn: Bool
    /// The student said no to the iPad's question, now or in its settings.
    private(set) var isRefused = false
    private(set) var today: [Lesson] = []
    /// The calendars the student does not want here.
    private(set) var hidden: Set<String>

    /// The lessons that were added by hand.
    private(set) var own: [OwnLesson] = []
    /// The timetables that were connected by their links.
    private(set) var timetables: [TimetableLink] = []
    /// Those whose sites did not answer the last time. What they gave before is still shown.
    private(set) var silent: Set<UUID> = []

    /// Lessons come from somewhere: the iPad's calendar, a timetable's link, or the student's own hand.
    var isInUse: Bool { isOn || !own.isEmpty || !timetables.isEmpty || platform != nil }

    /// The week's lessons by the platform the student connected to. Nil: to none. Shown among
    /// today's, and in no reminder of ours: the platform sends its own.
    var platform: [Lesson]? { didSet { if platform != oldValue { arrange() } } }

    /// Exams and what is to be handed in, by their days: from a syllabus, or added by hand.
    private(set) var dates: [OwnDate] = []

    /// How many minutes before a lesson a reminder comes. 0: none do.
    private(set) var before: Int
    /// Reminders were chosen, and the iPad does not show them for this app.
    private(set) var isMuted = false

    private let store: NotebookStore
    private let source: LessonSource
    private let bell: Bell
    private let settings: UserDefaults
    private let now: () -> Date
    /// The notebook of a lesson, by the lesson's name (`lessons.json`, beside the index).
    private var links: [String: UUID]
    private let url: URL
    /// The files of these two lists that were not read yet: at the start both, later one that is there and
    /// does not open. What is added meanwhile joins what it holds when it opens (`open`).
    @ObservationIgnored private var unopened: Set<URL> = []
    @ObservationIgnored private var read: [UUID: Timetable] = [:]
    @ObservationIgnored private var asking: Set<UUID> = []

    /// `timetable.json`, beside the index.
    private nonisolated struct Kept: Codable {
        var version = 1
        var own: [OwnLesson]
        var links: [TimetableLink]
        /// Not there in a file of an earlier build.
        var dates: [OwnDate]?
    }

    init(store: NotebookStore, source: LessonSource, bell: Bell = .silent, settings: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.source = source
        self.bell = bell
        self.settings = settings
        self.now = now
        url = store.directory.appending(path: "lessons.json")
        isOn = settings.bool(forKey: "lessons.on")
        hidden = Set(settings.stringArray(forKey: "lessons.hidden") ?? [])
        before = settings.integer(forKey: "lessons.remind")
        links = [:]
        unopened = [url, keptURL]
        if !open() {
            store.lastError = "מערכת השעות לא נפתחה כרגע. היא לא נמחקה, והאפליקציה מנסה שוב."
            store.tryAgain { [weak self] in
                guard let self else { return true }
                guard open() else { return false }
                refresh()
                return true
            }
        }
        for name in [Notification.Name.EKEventStoreChanged, .NSCalendarDayChanged] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        refresh()
    }

    /// Reads the files that were not read yet. False when one is there and does not open.
    private func open() -> Bool {
        func opened(_ url: URL, _ take: (Data?) -> Void) {
            guard unopened.contains(url), case .success(let data) = Result(catching: { try Data.opened(at: url) }) else { return }
            unopened.remove(url)
            take(data)
        }
        opened(url) { data in
            // Only a convenience: one that does not read is begun again, and notebooks are found by name.
            let new = links
            links = (data.flatMap { try? JSONDecoder().decode([String: UUID].self, from: $0) } ?? [:]).merging(new) { $1 }
            if !new.isEmpty { saveLinks() }
        }
        opened(keptURL) { data in
            let isNew = !(own.isEmpty && timetables.isEmpty && dates.isEmpty)
            if let data, let kept = try? JSONDecoder().decode(Kept.self, from: data) {
                own = kept.own + own
                timetables = kept.links + timetables.filter { new in !kept.links.contains { $0.url == new.url } }
                dates = (kept.dates ?? []) + dates
            } else if data != nil {
                // What the student wrote in is set aside, not written over.
                try? FileManager.default.moveItem(at: keptURL, to: keptURL.appendingPathExtension("corrupt-\(Int(now().timeIntervalSince1970))"))
            }
            if isNew { sortDates(); save() }
        }
        return unopened.isEmpty
    }

    /// Asks the iPad for its calendar, and only then shows anything of it.
    func turnOn() async {
        let said = await source.ask()
        guard said || source.isAllowed() else {
            isRefused = true
            return
        }
        isOn = true
        settings.set(true, forKey: "lessons.on")
        refresh()
    }

    func turnOff() {
        isOn = false
        settings.set(false, forKey: "lessons.on")
        refresh()
    }

    /// The iPad's calendars, for choosing among them.
    var calendars: [LessonCalendar] { isOn && source.isAllowed() ? source.calendars() : [] }

    func show(_ shown: Bool, calendar id: String) {
        if shown { hidden.remove(id) } else { hidden.insert(id) }
        settings.set(hidden.sorted(), forKey: "lessons.hidden")
        refresh()
    }

    /// Reads today again: when the calendar changed, the day did, or the app came back.
    func refresh() {
        isRefused = isOn && !source.isAllowed()
        arrange()
        guard !timetables.isEmpty || wantsBell else { return }
        Task {
            await readTimetables()
            await listenForBell()
        }
    }

    /// Today, and the reminders of the days after it, from what is known now.
    private func arrange() {
        today = Calendar.current.dateInterval(of: .day, for: now()).map { day in
            let theirs = (platform ?? []).filter { $0.start >= day.start && $0.start < day.end }
            return (theirs + lessons(in: day).filter { one in !theirs.contains { $0.isSame(as: one) } }).sorted { $0.start < $1.start }
        } ?? []
        plan()
    }

    /// Every lesson between two moments, by its hour. One that is in two places is there once.
    private func lessons(in span: DateInterval) -> [Lesson] {
        var all = own.flatMap { $0.lessons(in: span) }
        if isOn, !isRefused { all += source.lessons(span, hidden) }
        for link in timetables { all += read[link.id]?.lessons(in: span) ?? [] }
        var seen: Set<String> = []
        return all.filter { $0.start < span.end && ($0.end > span.start || $0.start >= span.start) }
            .filter { seen.insert("\(Library.folded($0.title)) \($0.start.timeIntervalSince1970)").inserted }
            .sorted { ($0.start, $0.title, $0.id) < ($1.start, $1.title, $1.id) }
    }

    // MARK: By hand

    /// Adds it, or changes the one that has its id. The iPad is asked about reminders only when it has one.
    func keep(_ lesson: OwnLesson) async {
        if let i = own.firstIndex(where: { $0.id == lesson.id }) { own[i] = lesson } else { own.append(lesson) }
        save()
        arrange()
        if (lesson.remind ?? 0) > 0 { await askBell() }
    }

    func remove(_ lesson: UUID) {
        own.removeAll { $0.id == lesson }
        save()
        arrange()
    }

    // MARK: Exams, and what is to be handed in

    /// Adds them, or changes those that have their ids. One that is there already, with the same name on the same day, is not added twice.
    func keep(_ new: [OwnDate]) async {
        for date in new where date.isReady {
            if let i = dates.firstIndex(where: { $0.id == date.id }) {
                dates[i] = date
            } else if !dates.contains(where: { $0.day == date.day && $0.course == date.course && Library.folded($0.title) == Library.folded(date.title) }) {
                dates.append(date)
            }
        }
        sortDates()
        save()
        plan()
        if new.contains(where: { $0.remind != nil }) { await askBell() }
    }

    private func sortDates() { dates.sort { ($0.day, $0.minute ?? 0, $0.title) < ($1.day, $1.minute ?? 0, $1.title) } }

    func remove(date: UUID) {
        dates.removeAll { $0.id == date }
        save()
        plan()
    }

    /// The ones of the next days, today's with them.
    func coming(within days: Int = 21) -> [OwnDate] {
        let today = Day(of: now()), last = today + days
        return dates.filter { date in Day(name: date.day).map { $0 >= today && $0 <= last } ?? false }
    }

    /// How many days there are to it.
    func days(to date: OwnDate) -> Int { (Day(name: date.day)?.number ?? 0) - Day(of: now()).number }

    private var keptURL: URL { store.directory.appending(path: "timetable.json") }

    private func save() {
        guard !unopened.contains(keptURL) else {
            store.lastError = "מערכת השעות לא נפתחה כרגע. מה ששינית יישמר כשהיא תיפתח."
            return
        }
        do {
            try JSONEncoder().encode(Kept(own: own, links: timetables, dates: dates)).write(to: keptURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            store.lastError = error.localizedDescription
        }
    }

    // MARK: The link of a timetable

    /// Reads the timetable at an address and keeps it. Returns what was wrong, or nil when it is connected.
    func connect(_ typed: String) async -> Timetable.Trouble? {
        guard let address = Timetable.address(typed: typed) else { return .noAddress }
        guard !timetables.contains(where: { $0.url == address }) else { return nil }
        do {
            let data = try await source.fetch(address)
            guard let made = await Timetable.reading(data) else { return .noTimetable }
            let link = TimetableLink(url: address, name: made.name ?? address.host() ?? "", read: now())
            read[link.id] = made
            keep(data, of: link.id)
            timetables.append(link)
            save()
            arrange()
            return nil
        } catch {
            return error as? Timetable.Trouble ?? .noAnswer
        }
    }

    func disconnect(_ link: UUID) {
        timetables.removeAll { $0.id == link }
        read[link] = nil
        silent.remove(link)
        try? FileManager.default.removeItem(at: copy(of: link))
        save()
        arrange()
    }

    /// Reads each timetable again, but for one that its site gave within the hour. When a site does
    /// not answer, what it gave before stays.
    func readTimetables() async {
        for link in timetables where read[link.id] == nil {
            guard let data = try? Data(contentsOf: copy(of: link.id)), let made = await Timetable.reading(data) else { continue }
            if read[link.id] == nil { read[link.id] = made }
        }
        arrange()
        for link in timetables where !asking.contains(link.id) && now().timeIntervalSince(link.read ?? .distantPast) > 3600 {
            asking.insert(link.id)
            defer { asking.remove(link.id) }
            do {
                let data = try await source.fetch(link.url)
                guard let made = await Timetable.reading(data) else { throw Timetable.Trouble.noTimetable }
                // It may have been taken out while its site was answering.
                guard let i = timetables.firstIndex(where: { $0.id == link.id }) else { continue }
                timetables[i].read = now()
                read[link.id] = made
                keep(data, of: link.id)
                silent.remove(link.id)
                save()
                arrange()
            } catch {
                silent.insert(link.id)
            }
        }
    }

    /// The last file a site gave: a cache, for a day with no network.
    private func copy(of link: UUID) -> URL { store.directory.appending(path: "timetables/\(link.uuidString).ics") }

    private func keep(_ data: Data, of link: UUID) {
        let file = copy(of: link)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: A reminder before a lesson

    /// Before every lesson that has no choice of its own. The iPad is asked only when it is turned on.
    func remind(_ minutes: Int) async {
        before = minutes
        settings.set(minutes, forKey: "lessons.remind")
        plan()
        if minutes > 0 { await askBell() } else { await listenForBell() }
    }

    private var wantsBell: Bool { before > 0 || own.contains { ($0.remind ?? 0) > 0 } || dates.contains { ($0.reminder() ?? .distantPast) > now() } }

    private func askBell() async {
        isMuted = !(await bell.ask())
        plan() // the iPad does not take a reminder before it was allowed
    }

    /// Whether the iPad shows the reminders that were chosen: that may change in its settings.
    private func listenForBell() async {
        guard wantsBell else { return isMuted = false }
        isMuted = !(await bell.isAllowed())
    }

    // ponytail: two weeks ahead, planned again each time the app opens; the iPad holds 64 for an app.
    private func plan() {
        guard wantsBell else { return bell.set([]) }
        let from = now()
        let all = lessons(in: DateInterval(start: from, duration: 14 * 86_400)).compactMap { lesson -> Reminder? in
            let minutes = lesson.remind ?? before, at = lesson.start.addingTimeInterval(TimeInterval(-60 * minutes))
            guard minutes > 0, at > from else { return nil }
            return Reminder(at: at, title: lesson.title.isEmpty ? "שיעור" : lesson.title, body: Words.reminder(lesson))
        }
        let days = dates.compactMap { date -> Reminder? in
            guard let at = date.reminder(), at > from else { return nil }
            return Reminder(at: at, title: Words.name(date), body: Words.when(date))
        }
        // A lesson comes every week and an exam once: the days are never pushed out by the lessons.
        bell.set(Array((days.sorted { $0.at < $1.at }.prefix(20) + all.sorted { $0.at < $1.at }).prefix(60)))
    }

    // MARK: The notebook of a lesson

    /// The one the student opened from it before, else one with its name. Nil: there is none yet.
    func notebook(of lesson: Lesson) -> Notebook? { notebook(named: lesson.title) }

    func notebook(named title: String) -> Notebook? {
        let name = Library.folded(title)
        if let linked = links[name].flatMap({ store.notebook($0) }), linked.deletedAt == nil { return linked }
        guard !name.isEmpty else { return nil }
        return store.liveNotebooks.filter { Library.folded($0.title) == name }.max { $0.modified < $1.modified }
    }

    /// The lesson's notebook, made now with the lesson's name when it has none.
    func open(_ lesson: Lesson, style: PageStyle = PageStyle()) -> UUID {
        let title = lesson.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let notebook = notebook(of: lesson) ?? store.create(title: title.isEmpty ? "שיעור" : title, style: style)
        link(lesson, to: notebook.id)
        return notebook.id
    }

    /// From here on this is the notebook of every lesson with that name.
    func link(_ lesson: Lesson, to notebook: UUID) {
        let name = Library.folded(lesson.title)
        guard links[name] != notebook else { return }
        links[name] = notebook
        saveLinks()
    }

    private func saveLinks() {
        guard !unopened.contains(url) else { return }
        try? JSONEncoder().encode(links).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

extension Words {
    /// "10:00–11:30", and one hour for something to hand in.
    static func hours(_ lesson: Lesson) -> String {
        lesson.isMoment ? SaveState.time(lesson.start) : "\(SaveState.time(lesson.start))–\(SaveState.time(lesson.end))"
    }

    /// "מתחיל ב־10:15, אולם 101"
    static func reminder(_ lesson: Lesson) -> String {
        let hour = SaveState.time(lesson.start)
        return [lesson.isMoment ? "בשעה \(hour)" : "מתחיל ב־\(hour)", lesson.place ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// "מבחן, סטטיסטיקה"
    static func name(_ date: OwnDate) -> String { [date.title, date.course].filter { !$0.isEmpty }.joined(separator: ", ") }

    /// "יום חמישי, 14 בינואר, 9:00"
    static func when(_ date: OwnDate) -> String {
        guard let day = Day(name: date.day) else { return "" }
        let hour = date.minute.map { SaveState.time(AppLook.date(at: $0)) }
        return ["יום \(Day.weekdays[day.weekday])".replacing("יום שבת", with: "שבת"), day.title, hour ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// "היום", "מחר", "בעוד 5 ימים", "עבר"
    static func until(_ days: Int) -> String {
        switch days {
        case ..<0: "עבר"
        case 0: "היום"
        case 1: "מחר"
        case 2: "בעוד יומיים"
        default: "בעוד \(days) ימים"
        }
    }

    /// "יום לפני, בערב"
    static func daysBefore(_ days: Int?) -> String {
        switch days {
        case nil: "ללא"
        case 1: "יום לפני, בערב"
        case 7: "שבוע לפני, בערב"
        case let days?: "\(days) ימים לפני, בערב"
        }
    }

    static func trouble(_ trouble: Timetable.Trouble) -> String {
        switch trouble {
        case .noAddress: "זו לא נראית כמו כתובת. מעתיקים את כל הקישור מהאתר של הלימודים ומדביקים כאן."
        case .noAnswer: "האתר לא ענה. כדאי לבדוק את החיבור לרשת ולנסות שוב."
        case .noTimetable: "בקישור הזה אין מערכת שעות. צריך את הקישור לייצוא היומן, לא את הכתובת של העמוד."
        }
    }

    /// "ימים א׳, ג׳, 10:00–11:30"
    static func times(_ lesson: OwnLesson) -> String {
        let days = lesson.days.sorted().map { "\(Day.weekdayLetters[$0 - 1])׳" }.joined(separator: ", ")
        let start = AppLook.date(at: lesson.start), end = start.addingTimeInterval(TimeInterval(lesson.length * 60))
        return "\(lesson.days.count == 1 ? "יום" : "ימים") \(days), \(SaveState.time(start))–\(SaveState.time(end))"
    }

    /// "שעה וחצי", "2:15 שעות"
    static func length(_ minutes: Int) -> String {
        switch minutes {
        case ..<60: "\(minutes) דקות"
        case 60: "שעה"
        case 90: "שעה וחצי"
        case 120: "שעתיים"
        default: "\(minutes / 60):\(minutes % 60 < 10 ? "0" : "")\(minutes % 60) שעות"
        }
    }

    /// "10 דקות לפני"
    static func before(_ minutes: Int) -> String { minutes == 0 ? "ללא" : minutes == 60 ? "שעה לפני" : "\(minutes) דקות לפני" }

    /// "בעוד 20 דקות"
    private static func soon(_ minutes: Int) -> String {
        switch minutes {
        case ...1: "בעוד דקה"
        case 2: "בעוד שתי דקות"
        case 60...: "בעוד שעה"
        default: "בעוד \(minutes) דקות"
        }
    }

    static func standing(_ lesson: Lesson, now: Date) -> String? {
        switch lesson.standing(at: now) {
        case .later: nil
        case .soon: soon(Int((lesson.start.timeIntervalSince(now) / 60).rounded(.up)))
        case .now: "עכשיו"
        case .over: "הסתיים"
        }
    }
}
