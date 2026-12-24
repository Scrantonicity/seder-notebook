import Foundation

/// A lesson the student added by hand: the same hour on the same days of every week.
nonisolated struct OwnLesson: Identifiable, Hashable, Codable, Sendable {
    var id = UUID()
    var title = ""
    /// 1 is Sunday, as in `Calendar`.
    var days: Set<Int> = []
    /// Minutes from midnight.
    var start = 10 * 60
    var length = 90
    /// How many minutes before it a reminder comes, 0 for none. Nil: as for every lesson.
    var remind: Int?

    var isReady: Bool { !days.isEmpty && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func lessons(in span: DateInterval, calendar: Calendar = .current) -> [Lesson] {
        var found: [Lesson] = [], day = calendar.startOfDay(for: span.start)
        while day < span.end {
            if days.contains(calendar.component(.weekday, from: day)),
               let at = calendar.date(bySettingHour: start / 60, minute: start % 60, second: 0, of: day) {
                found.append(Lesson(id: "\(id) \(at.timeIntervalSince1970)", title: title, start: at,
                                    end: at.addingTimeInterval(TimeInterval(length * 60)), remind: remind, own: id))
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return found
    }
}

/// A timetable the student connected: where it is read from, and nothing about the student.
nonisolated struct TimetableLink: Identifiable, Hashable, Codable, Sendable {
    var id = UUID()
    let url: URL
    var name: String
    /// When its site last gave it.
    var read: Date?
}

/// A timetable as its site gives it, an iCalendar file (RFC 5545), read for the lessons of a few days.
nonisolated struct Timetable: Sendable {
    /// Why a link gave no timetable.
    enum Trouble: Error { case noAddress, noAnswer, noTimetable }

    private(set) var name: String?
    private(set) var events: [Event] = []

    struct Event: Sendable {
        let uid: String
        let title: String
        let place: String?
        let start: Date
        let length: TimeInterval
        let zone: TimeZone
        let rule: Rule?
        /// Times of the row that were taken out of it.
        let without: Set<Date>
        /// The time of the row that this one stands in for, when one lesson moved.
        let insteadOf: Date?
        let isCancelled: Bool
    }

    /// How a lesson repeats.
    struct Rule: Sendable {
        enum Every: String { case day = "DAILY", week = "WEEKLY", month = "MONTHLY", year = "YEARLY" }
        let every: Every
        let interval: Int
        /// 1 is Sunday. Empty: the day it began on.
        let days: [Int]
        let count: Int?
        let until: Date?
        let weekStart: Int
    }

    // MARK: Which lessons there are

    func lessons(in span: DateInterval) -> [Lesson] {
        let moved = Dictionary(grouping: events.filter { $0.insteadOf != nil }, by: \.uid).mapValues { Set($0.compactMap(\.insteadOf)) }
        return events.filter { !$0.isCancelled }.flatMap { event -> [Lesson] in
            let gone = event.insteadOf == nil ? event.without.union(moved[event.uid] ?? []) : []
            return event.starts(in: span).filter { !gone.contains($0) }.map {
                Lesson(id: "\(event.uid) \($0.timeIntervalSince1970)", title: event.title, start: $0, end: $0.addingTimeInterval(event.length), place: event.place)
            }
        }
    }

    // MARK: Reading the file

    /// Nil when it is no timetable: a page that asks for a password, for one.
    /// `home` is the zone of a time that names none.
    init?(_ data: Data, home: TimeZone = .current) {
        var home = home, open: [String: [Property]]?, inner = 0, isCalendar = false
        for line in Self.lines(of: data) {
            guard let property = Property(line) else { continue }
            let value = property.value.uppercased()
            switch (property.name, open != nil) {
            case ("BEGIN", true): inner += 1 // an alarm inside a lesson
            case ("END", true) where inner > 0: inner -= 1
            case ("END", true):
                if let event = open.flatMap({ Event($0, home: home) }) { events.append(event) }
                open = nil
            case (_, true): if inner == 0 { open?[property.name, default: []].append(property) }
            case ("BEGIN", false):
                if value == "VCALENDAR" { isCalendar = true } else if value == "VEVENT" { open = [:] }
            case ("X-WR-CALNAME", false): name = property.words
            case ("X-WR-TIMEZONE", false): home = Self.zone(property.value) ?? home
            default: break
            }
        }
        guard isCalendar else { return nil }
        if name?.isEmpty == true { name = nil }
    }

    /// Reads it away from the screen: a year of lessons is a long file.
    @concurrent static func reading(_ data: Data) async -> Timetable? { Timetable(data) }

    /// A long line goes on in the next one, after a space. Joined as bytes: a letter may be cut in two.
    private static func lines(of data: Data) -> [String] {
        var whole: [UInt8] = [], ended = false
        whole.reserveCapacity(data.count)
        for byte in data where byte != 0x0D {
            if ended {
                ended = false
                if byte == 0x20 || byte == 0x09 { continue }
                whole.append(0x0A)
            }
            if byte == 0x0A { ended = true } else { whole.append(byte) }
        }
        return String(decoding: whole, as: UTF8.self).split(separator: "\n").map { $0.hasPrefix("\u{FEFF}") ? String($0.dropFirst()) : String($0) }
    }

    /// `DTSTART;TZID=Asia/Jerusalem:20261224T101500`
    fileprivate struct Property {
        let name: String
        let settings: [String: String]
        let value: String

        init?(_ line: String) {
            var quoted = false
            let end = line.firstIndex {
                if $0 == "\"" { quoted.toggle() }
                return $0 == ":" && !quoted
            }
            guard let end else { return nil }
            let head = line[..<end].split(separator: ";")
            guard let first = head.first else { return nil }
            name = first.uppercased()
            settings = head.dropFirst().reduce(into: [:]) { all, one in
                let pair = one.split(separator: "=", maxSplits: 1)
                if pair.count == 2 { all[pair[0].uppercased()] = pair[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
            }
            value = line[line.index(after: end)...].trimmingCharacters(in: .whitespaces)
        }

        /// The value as it is read, on one line.
        var words: String {
            var words = "", escaped = false
            for letter in value {
                if escaped {
                    words.append(letter == "n" || letter == "N" ? " " : letter)
                    escaped = false
                } else if letter == "\\" {
                    escaped = true
                } else {
                    words.append(letter)
                }
            }
            return words.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// "Asia/Jerusalem", also at the end of a longer name, and the name another system gives it.
    // ponytail: any other name of that kind is read in the iPad's own zone; a table of them if a timetable from abroad ever needs it.
    fileprivate static func zone(_ name: String) -> TimeZone? {
        if let zone = TimeZone(identifier: name) { return zone }
        if let zone = TimeZone(identifier: name.split(separator: "/").suffix(2).joined(separator: "/")) { return zone }
        return name.contains("Israel") || name.contains("Jerusalem") ? TimeZone(identifier: "Asia/Jerusalem") : nil
    }

    /// `20261224T101500`, with a Z after it in universal time. Nil for a day with no hour.
    fileprivate static func moment(_ text: String, in zone: TimeZone) -> Date? {
        let parts = text.split(separator: "T")
        guard parts.count == 2, parts[0].count == 8, parts[1].count >= 6, let day = Int(parts[0]), let hour = Int(parts[1].prefix(6)) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = text.hasSuffix("Z") ? .gmt : zone
        return calendar.date(from: DateComponents(year: day / 10_000, month: day / 100 % 100, day: day % 100,
                                                  hour: hour / 10_000, minute: hour / 100 % 100, second: hour % 100))
    }

    /// `PT1H30M`
    fileprivate static func length(_ text: String) -> TimeInterval {
        let units: [Character: Double] = ["W": 7 * 86_400, "D": 86_400, "H": 3600, "M": 60, "S": 1]
        var total = 0.0, number = ""
        for letter in text.uppercased() {
            if letter.isNumber {
                number.append(letter)
            } else if let unit = units[letter] {
                total += (Double(number) ?? 0) * unit
                number = ""
            }
        }
        return total
    }
}

nonisolated extension Timetable.Event {
    /// Nil for one that takes whole days, which is no lesson, and for one with no time that reads.
    fileprivate init?(_ properties: [String: [Timetable.Property]], home: TimeZone) {
        guard let first = properties["DTSTART"]?.first else { return nil }
        let zone = first.settings["TZID"].flatMap(Timetable.zone) ?? home
        guard let start = Timetable.moment(first.value, in: zone) else { return nil }
        /// A day alone, among the times that were taken out, is the lesson of that day.
        func times(_ name: String) -> [Date] {
            (properties[name] ?? []).flatMap { property -> [Date] in
                let its = property.settings["TZID"].flatMap(Timetable.zone) ?? zone
                return property.value.split(separator: ",").compactMap { time -> Date? in
                    Timetable.moment(time.contains("T") ? String(time) : "\(time)\(first.value.dropFirst(8))", in: its)
                }
            }
        }
        var length: TimeInterval = 0
        if let end = times("DTEND").first {
            length = max(0, end.timeIntervalSince(start))
        } else if let said = properties["DURATION"]?.first?.value {
            length = Timetable.length(said)
        }
        let place = properties["LOCATION"]?.first?.words ?? ""
        let rule = properties["RRULE"]?.first.flatMap { Timetable.Rule($0.value, zone: zone) }
        let title = properties["SUMMARY"]?.first?.words ?? "", uid = properties["UID"]?.first?.value ?? ""
        self.init(uid: uid, title: title, place: place.isEmpty ? nil : place, start: start, length: length, zone: zone, rule: rule,
                  without: Set(times("EXDATE")), insteadOf: times("RECURRENCE-ID").first,
                  isCancelled: properties["STATUS"]?.first?.value.uppercased() == "CANCELLED")
    }

    /// When it begins, each time that falls in `span`. By the calendar of its own zone, so that a
    /// lesson at ten is at ten also after the clock changed.
    fileprivate func starts(in span: DateInterval) -> [Date] {
        func isIn(_ date: Date) -> Bool { date < span.end && (date >= span.start || date.addingTimeInterval(length) > span.start) }
        guard let rule else { return isIn(start) ? [start] : [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let weekday = calendar.component(.weekday, from: start)
        func inWeek(_ day: Int) -> Int { (day - rule.weekStart + 7) % 7 }
        var found: [Date] = [], number = 0
        for step in 0..<20_000 { // fifty years of days: a file with a mistake in it ends too
            let by = step * rule.interval
            var times: [Date] = []
            // The first moment this step could have given, also where it gives none.
            let least: Date?
            switch rule.every {
            case .day:
                least = calendar.date(byAdding: .day, value: by, to: start)
                times = [least].compactMap { $0 }.filter { rule.days.isEmpty || rule.days.contains(calendar.component(.weekday, from: $0)) }
            case .week:
                let first = 7 * by - inWeek(weekday)
                least = calendar.date(byAdding: .day, value: first, to: start)
                times = (rule.days.isEmpty ? [weekday] : rule.days).map(inWeek).sorted().compactMap { calendar.date(byAdding: .day, value: first + $0, to: start) }
            case .month, .year:
                least = calendar.date(byAdding: rule.every == .month ? .month : .year, value: by, to: start)
                // The 31st is not in every month, and is not moved in one that has none.
                times = [least].compactMap { $0 }.filter { calendar.component(.day, from: $0) == calendar.component(.day, from: start) }
            }
            guard let least, least < span.end else { return found }
            for time in times where time >= start {
                number += 1
                if let count = rule.count, number > count { return found }
                if let until = rule.until, time > until { return found }
                if isIn(time) { found.append(time) }
            }
        }
        return found
    }
}

nonisolated extension Timetable.Rule {
    /// `FREQ=WEEKLY;BYDAY=SU,WE;UNTIL=20270115T220000Z`
    // ponytail: "the second Sunday of a month" is not read, and such a lesson shows on its first day only; timetables repeat by the week.
    fileprivate init?(_ text: String, zone: TimeZone) {
        let parts = text.uppercased().split(separator: ";").reduce(into: [String: String]()) { all, one in
            let pair = one.split(separator: "=", maxSplits: 1)
            if pair.count == 2 { all[String(pair[0])] = String(pair[1]) }
        }
        let names = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"]
        let said = parts["BYDAY"]?.split(separator: ",").map { names.firstIndex(of: String($0)) } ?? []
        guard let every = parts["FREQ"].flatMap(Every.init(rawValue:)), !said.contains(nil), said.isEmpty || every == .day || every == .week, parts["BYSETPOS"] == nil else { return nil }
        let until = parts["UNTIL"].flatMap { Timetable.moment($0.contains("T") ? $0 : "\($0)T235959", in: zone) }
        self.init(every: every, interval: min(max(1, parts["INTERVAL"].flatMap { Int($0) } ?? 1), 1000), days: said.compactMap { $0.map { $0 + 1 } },
                  count: parts["COUNT"].flatMap { Int($0) }, until: until, weekStart: (parts["WKST"].flatMap { names.firstIndex(of: $0) } ?? 1) + 1)
    }
}

// MARK: The link

nonisolated extension Timetable {
    /// The address of a timetable as it is pasted: `webcal` is another name of the same thing.
    static func address(typed: String) -> URL? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let scheme = text.range(of: "^webcals?://", options: [.regularExpression, .caseInsensitive]) else { return WebLink.url(typed: text) }
        return WebLink.url(typed: "https://\(text[scheme.upperBound...])")
    }

    /// Asks the site for the file, once, as anybody with the link would: no cookies, no name of the
    /// app or the iPad, nothing about the student.
    @concurrent static func fetch(_ url: URL) async throws -> Data {
        let settings = URLSessionConfiguration.ephemeral
        settings.httpShouldSetCookies = false
        settings.httpCookieAcceptPolicy = .never
        settings.urlCredentialStorage = nil
        settings.timeoutIntervalForRequest = 20
        settings.timeoutIntervalForResource = 60
        let session = URLSession(configuration: settings)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("text/calendar, */*", forHTTPHeaderField: "Accept")
        request.setValue("Mozilla/5.0 (compatible; calendar)", forHTTPHeaderField: "User-Agent")
        // To a file, so that something huge at the other end does not fill the memory.
        let (file, answer) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let status = (answer as? HTTPURLResponse)?.statusCode, 200..<300 ~= status else { throw Trouble.noAnswer }
        guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 10_000_000 else { throw Trouble.noTimetable }
        return try Data(contentsOf: file)
    }
}
