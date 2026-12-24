@preconcurrency import EventKit
import Foundation
import Observation

/// A lesson of today, as the iPad's calendar has it.
nonisolated struct Lesson: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    var place: String?

    /// Where it stands at a moment.
    enum Standing: Equatable { case later, soon, now, over }

    func standing(at now: Date) -> Standing {
        if now >= end { return .over }
        if now >= start { return .now }
        return start.timeIntervalSince(now) <= 15 * 60 ? .soon : .later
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
            })
    }
}

/// Today's lessons in the library, and the notebook each one has. Off until the student turns it on.
@Observable
final class LessonDesk {
    private(set) var isOn: Bool
    /// The student said no to the iPad's question, now or in its settings.
    private(set) var isRefused = false
    private(set) var today: [Lesson] = []
    /// The calendars the student does not want here.
    private(set) var hidden: Set<String>

    private let store: NotebookStore
    private let source: LessonSource
    private let settings: UserDefaults
    private let now: () -> Date
    /// The notebook of a lesson, by the lesson's name (`lessons.json`, beside the index).
    private var links: [String: UUID]
    private let url: URL
    @ObservationIgnored private var changes: [any NSObjectProtocol] = []

    init(store: NotebookStore, source: LessonSource, settings: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.source = source
        self.settings = settings
        self.now = now
        url = store.directory.appending(path: "lessons.json")
        isOn = settings.bool(forKey: "lessons.on")
        hidden = Set(settings.stringArray(forKey: "lessons.hidden") ?? [])
        // Only a convenience: one that does not read is begun again, and notebooks are found by name.
        links = (try? JSONDecoder().decode([String: UUID].self, from: Data(contentsOf: url))) ?? [:]
        guard isOn else { return }
        follow()
        refresh()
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
        follow()
        refresh()
    }

    func turnOff() {
        isOn = false
        isRefused = false
        today = []
        settings.set(false, forKey: "lessons.on")
        for change in changes { NotificationCenter.default.removeObserver(change) }
        changes = []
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
        guard isOn else { return }
        isRefused = !source.isAllowed()
        guard !isRefused, let day = Calendar.current.dateInterval(of: .day, for: now()) else {
            today = []
            return
        }
        today = source.lessons(day, hidden).filter { $0.start < day.end && $0.end > day.start }
            .sorted { ($0.start, $0.title, $0.id) < ($1.start, $1.title, $1.id) }
    }

    private func follow() {
        guard changes.isEmpty else { return }
        changes = [Notification.Name.EKEventStoreChanged, .NSCalendarDayChanged].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    // MARK: The notebook of a lesson

    /// The one the student opened from it before, else one with its name. Nil: there is none yet.
    func notebook(of lesson: Lesson) -> Notebook? {
        let name = Library.folded(lesson.title)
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
        try? JSONEncoder().encode(links).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

extension Words {
    /// "10:00–11:30"
    static func hours(_ lesson: Lesson) -> String { "\(SaveState.time(lesson.start))–\(SaveState.time(lesson.end))" }

    static func standing(_ lesson: Lesson, now: Date) -> String? {
        switch lesson.standing(at: now) {
        case .later: nil
        case .soon: "מתחיל בקרוב"
        case .now: "עכשיו"
        case .over: "הסתיים"
        }
    }
}
