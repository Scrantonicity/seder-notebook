import CoreGraphics
import Foundation

/// A diary: a year, its months, its weeks and its days, each a page of a notebook, with links
/// from one to another. A page keeps only its name (`DiaryPage.form`) and is drawn from it, so
/// what a diary takes on disk is what is written in it.
nonisolated struct Diary: Hashable, Sendable {
    /// The first day of its first month. It goes on for twelve months.
    let start: Day
    /// The week begins on Monday, not on Sunday.
    let fromMonday: Bool

    init(year: Int, month: Int = 1, fromMonday: Bool = false) { (start, self.fromMonday) = (Day(year, month, 1), fromMonday) }

    /// A year, or the year of studies that begins in October.
    static func studies(from year: Int, fromMonday: Bool = false) -> Diary { Diary(year: year, month: 10, fromMonday: fromMonday) }

    /// "2027", "2026-27"
    var title: String {
        let (year, month, _) = start.parts
        return month == 1 ? "\(year)" : String(format: "%d-%02d", year, (year + 1) % 100)
    }

    /// The first day of its month `index`, from 0. 12 is the first day after it.
    func month(_ index: Int) -> Day {
        let (year, month, _) = start.parts
        return Day(year + (month - 1 + index) / 12, (month - 1 + index) % 12 + 1, 1)
    }

    var end: Day { month(12) }

    func holds(_ day: Day) -> Bool { day >= start && day < end }

    /// The first day of the week `day` is in.
    func week(of day: Day) -> Day { day + -((day.weekday + (fromMonday ? 6 : 0)) % 7) }

    /// The number of a week, by its first day, as calendars here count it: the first week of a
    /// year is the one with the first of January, or, when weeks begin on Monday, the one with
    /// the fourth.
    func weekNumber(_ first: Day) -> Int {
        let year = (first + (fromMonday ? 3 : 6)).parts.year
        return (first.number - week(of: Day(year, 1, fromMonday ? 4 : 1)).number) / 7 + 1
    }

    func page(_ kind: DiaryPage.Kind, _ day: Day) -> DiaryPage { DiaryPage(kind: kind, day: day, diary: self) }

    /// The year, the months, the weeks and the days.
    var pages: [DiaryPage] {
        [page(.year, start)] + (0..<12).map { page(.month, month($0)) }
            + stride(from: week(of: start).number, to: end.number, by: 7).map { page(.week, Day(number: $0)) }
            + (start.number..<end.number).map { page(.day, Day(number: $0)) }
    }
}

/// One page of a diary.
nonisolated struct DiaryPage: Hashable, Sendable {
    enum Kind: String, Sendable { case year, month, week, day }
    let kind: Kind
    /// The first day of what the page shows.
    let day: Day
    let diary: Diary

    init(kind: Kind, day: Day, diary: Diary) { (self.kind, self.day, self.diary) = (kind, day, diary) }

    /// From what a page keeps, such as "diary.day.2027-03-14.2027-01-01.sunday".
    init?(form: String?) {
        guard let parts = form?.split(separator: "."), parts.count == 5, parts[0] == "diary", let kind = Kind(rawValue: String(parts[1])),
              let day = Day(name: parts[2]), let start = Day(name: parts[3]), start.parts.day == 1 else { return nil }
        self.init(kind: kind, day: day, diary: Diary(year: start.parts.year, month: start.parts.month, fromMonday: parts[4] == "monday"))
    }

    var form: String { "diary.\(kind.rawValue).\(day.name).\(diary.start.name).\(diary.fromMonday ? "monday" : "sunday")" }

    /// The page of the same kind `step` places on, if the diary has it.
    func beside(_ step: Int) -> DiaryPage? {
        switch kind {
        case .year: return nil
        case .month:
            let index = (0..<12).first { diary.month($0) == day }.map { $0 + step }
            return index.flatMap { (0..<12).contains($0) ? diary.page(.month, diary.month($0)) : nil }
        case .week:
            let first = day + 7 * step
            return first < diary.end && first + 6 >= diary.start ? diary.page(.week, first) : nil
        case .day: return diary.holds(day + step) ? diary.page(.day, day + step) : nil
        }
    }

    /// What it is called at its head.
    var title: String {
        let (year, month, number) = day.parts
        switch kind {
        case .year: return diary.title
        case .month: return "\(Day.months[month - 1]) \(year)"
        case .week:
            let last = day + 6
            return last.parts.month == month ? "\(number) עד \(last.title)" : "\(day.title) עד \(last.title)"
        case .day: return "יום \(Day.weekdays[day.weekday]), \(day.title)"
        }
    }

    /// The Hebrew date under it.
    var hebrewTitle: String {
        if kind == .day { return day.hebrewTitle }
        let last: Day = switch kind {
        case .year: diary.end + -1
        case .month: (diary.page(.month, day).beside(1)?.day ?? diary.end) + -1
        default: day + 6
        }
        if kind == .year { return "\(day.hebrewYear) עד \(last.hebrewYear)" }
        let (from, to) = ("\(day.hebrewMonth) \(day.hebrewYear)", "\(last.hebrewMonth) \(last.hebrewYear)")
        if from == to { return from }
        return day.hebrewYear == last.hebrewYear ? "\(day.hebrewMonth) עד \(to)" : "\(from) עד \(to)"
    }
}

/// A place on a diary's page that a finger's tap follows.
nonisolated struct DiaryLink: Equatable, Sendable {
    enum Target: Hashable, Sendable {
        case page(DiaryPage)
        /// The day it is when it is tapped.
        case today
        /// A new event in a calendar on the web, at this hour.
        case event(Day, hour: Int)
    }
    let title: String
    let rect: CGRect
    let target: Target
}

/// Where everything lies on a page of a diary, for the drawing and for the taps alike.
nonisolated extension DiaryPage {
    static let hours = 7...22

    /// Down the left edge: today, the year and the months.
    func tabs(_ size: CGSize) -> [DiaryLink] {
        let height = (size.height - 60) / 14
        let targets: [(String, DiaryLink.Target)] = [("היום", .today), ("השנה", .page(diary.page(.year, diary.start)))]
            + (0..<12).map { (Day.months[diary.month($0).parts.month - 1], .page(diary.page(.month, diary.month($0)))) }
        return targets.enumerated().map { i, target in
            DiaryLink(title: target.0, rect: CGRect(x: 0, y: 30 + CGFloat(i) * height, width: 44, height: height), target: target.1)
        }
    }

    /// The page without its tabs and its edges.
    func room(_ size: CGSize) -> CGRect { CGRect(x: 64, y: 32, width: size.width - 64 - 32, height: size.height - 64) }

    static let headHeight: CGFloat = 60

    /// Under the head.
    func content(_ size: CGSize) -> CGRect {
        let room = room(size)
        return CGRect(x: room.minX, y: room.minY + Self.headHeight + 12, width: room.width, height: room.height - Self.headHeight - 12)
    }

    /// In the head, from the left: the next page and the one before, and what this one is part of.
    func keys(_ size: CGSize) -> [DiaryLink] {
        let room = room(size)
        var x = room.minX, keys: [DiaryLink] = []
        func add(_ title: String, _ page: DiaryPage?, width: CGFloat) {
            if let page { keys.append(DiaryLink(title: title, rect: CGRect(x: x, y: room.minY + 4, width: width, height: 44), target: .page(page))) }
            x += width + 8
        }
        guard kind != .year else { return [] }
        add("‹", beside(1), width: 44)
        add("›", beside(-1), width: 44)
        let first = max(day, diary.start) // the first week may begin before the diary
        let month = first + (1 - first.parts.day)
        if kind != .month { add(Day.months[month.parts.month - 1], diary.page(.month, month), width: 84) }
        if kind == .day { add("שבוע \(diary.weekNumber(diary.week(of: day)))", diary.page(.week, diary.week(of: day)), width: 84) }
        return keys
    }

    /// The days of a month laid in `rect`, seven to a row from the right, in six rows.
    func grid(_ month: Day, in rect: CGRect) -> [(day: Day, rect: CGRect)] {
        let first = diary.week(of: month), (_, number, _) = month.parts
        let cell = CGSize(width: rect.width / 7, height: rect.height / 6)
        return (0..<42).compactMap { i in
            let day = first + i
            guard day >= month, day.parts.month == number else { return nil }
            return (day, CGRect(x: rect.maxX - CGFloat(i % 7 + 1) * cell.width, y: rect.minY + CGFloat(i / 7) * cell.height, width: cell.width, height: cell.height))
        }
    }

    /// A year's months, three to a row: the name over the letters of the week over the days.
    func small(_ size: CGSize) -> [(month: Day, name: CGRect, letters: CGRect, days: CGRect)] {
        let content = content(size), gap: CGFloat = 24
        let width = (content.width - 2 * gap) / 3, height = content.height / 4
        return (0..<12).map { i in
            let box = CGRect(x: content.maxX - CGFloat(i % 3 + 1) * width - CGFloat(i % 3) * gap, y: content.minY + CGFloat(i / 3) * height, width: width, height: height - 14)
            return (diary.month(i), CGRect(x: box.minX, y: box.minY, width: width, height: 30), CGRect(x: box.minX, y: box.minY + 30, width: width, height: 18),
                    CGRect(x: box.minX, y: box.minY + 48, width: width, height: box.height - 48))
        }
    }

    /// A month's own parts: the numbers of its weeks at the right, the names of the days, the days, and room under them.
    func large(_ size: CGSize) -> (weeks: CGRect, names: CGRect, days: CGRect, under: CGRect) {
        let content = content(size), weeks: CGFloat = 34, names: CGFloat = 28, days = content.height * 0.72
        return (CGRect(x: content.maxX - weeks, y: content.minY + names, width: weeks, height: days),
                CGRect(x: content.minX, y: content.minY, width: content.width - weeks, height: names),
                CGRect(x: content.minX, y: content.minY + names, width: content.width - weeks, height: days),
                CGRect(x: content.minX, y: content.minY + names + days + 16, width: content.width, height: content.height - names - days - 16))
    }

    /// A week's days one under another, with room for notes after them.
    func rows(_ size: CGSize) -> (days: [(day: Day, rect: CGRect)], under: CGRect) {
        let content = content(size), height = content.height / 8
        return ((0..<7).map { (day + $0, CGRect(x: content.minX, y: content.minY + CGFloat($0) * height, width: content.width, height: height)) },
                CGRect(x: content.minX, y: content.minY + 7 * height + 10, width: content.width, height: height - 10))
    }

    /// The names of a week's days are at the right of their rows.
    static let rowHead: CGFloat = 128

    /// A day's hours at the right, and room for tasks and notes at the left.
    func hours(_ size: CGSize) -> (rows: [(hour: Int, rect: CGRect)], beside: CGRect) {
        let content = content(size), width = content.width * 0.56, height = content.height / CGFloat(Self.hours.count)
        return (Self.hours.enumerated().map { i, hour in
            (hour, CGRect(x: content.maxX - width, y: content.minY + CGFloat(i) * height, width: width, height: height))
        }, CGRect(x: content.minX, y: content.minY, width: content.width - width - 20, height: content.height))
    }

    /// The hour's own place, which is tapped; the rest of the row is to write on.
    static let hourWidth: CGFloat = 56

    /// All that can be tapped on it.
    func links(_ size: CGSize) -> [DiaryLink] {
        let days: [DiaryLink] = switch kind {
        case .year:
            small(size).flatMap { month in
                [DiaryLink(title: Day.months[month.month.parts.month - 1], rect: month.name, target: .page(diary.page(.month, month.month)))]
                    + grid(month.month, in: month.days).map { link(to: $0.day, $0.rect) }
            }
        case .month:
            weeks(size) + grid(day, in: large(size).days).map { cell in
                // The number at the head of the day; the rest of it is to write on.
                link(to: cell.day, CGRect(x: cell.rect.minX, y: cell.rect.minY, width: cell.rect.width, height: min(44, cell.rect.height)))
            }
        case .week:
            rows(size).days.filter { diary.holds($0.day) }.map { row in
                link(to: row.day, CGRect(x: row.rect.maxX - Self.rowHead, y: row.rect.minY, width: Self.rowHead, height: row.rect.height))
            }
        case .day:
            hours(size).rows.map { row in
                DiaryLink(title: "\(row.hour):00", rect: CGRect(x: row.rect.maxX - Self.hourWidth, y: row.rect.minY, width: Self.hourWidth, height: row.rect.height),
                          target: .event(day, hour: row.hour))
            }
        }
        return tabs(size) + keys(size) + days
    }

    private func link(to day: Day, _ rect: CGRect) -> DiaryLink {
        DiaryLink(title: "\(day.parts.day)", rect: rect, target: .page(diary.page(.day, day)))
    }

    /// The numbers of a month's weeks, one beside each of its rows.
    func weeks(_ size: CGSize) -> [DiaryLink] {
        let place = large(size).weeks, height = place.height / 6
        let last = (beside(1)?.day ?? diary.end) + -1
        return (0..<6).compactMap { i in
            let first = diary.week(of: day) + 7 * i
            guard first <= last else { return nil }
            return DiaryLink(title: "\(diary.weekNumber(first))", rect: CGRect(x: place.minX, y: place.minY + CGFloat(i) * height, width: place.width, height: height),
                             target: .page(diary.page(.week, first)))
        }
    }
}

nonisolated extension DiaryLink.Target {
    /// The page of a new event in a calendar on the web, an hour long. It says only when.
    var web: URL? {
        guard case .event(let day, let hour) = self else { return nil }
        func stamp(_ day: Day, _ hour: Int) -> String { day.name.replacingOccurrences(of: "-", with: "") + String(format: "T%02d0000", hour) }
        let end = hour == 23 ? stamp(day + 1, 0) : stamp(day, hour + 1)
        return URL(string: "https://calendar.google.com/calendar/render?action=TEMPLATE&dates=\(stamp(day, hour))/\(end)")
    }
}

nonisolated extension Diary {
    /// This year, the next, and the year of studies that `today` is in or comes before.
    static func offered(on today: Day) -> [Diary] {
        let (year, month, _) = today.parts
        return [Diary(year: year), Diary(year: year + 1), studies(from: month >= 7 ? year : year - 1)]
    }

    /// The pages of a new notebook: the diary's own, and after them pages to plan on.
    func sheets() -> [Page] {
        pages.map { $0.sheet() } + [PaperForm.goals, .habits, .todo, .trip, .budget].map {
            Page(id: UUID(), paper: $0.paper, paperColor: .white, form: $0.rawValue)
        }
    }
}

nonisolated extension DiaryPage {
    /// An empty page of a notebook that shows it. An earlier build shows a lined page.
    func sheet() -> Page { Page(id: UUID(), paper: .lined, paperColor: .white, form: form) }
}

nonisolated extension Page {
    var diary: DiaryPage? { isDiary ? DiaryPage(form: form) : nil }
}

nonisolated extension Notebook {
    /// The page a link leads to, as the diary is now: nil when the student deleted it.
    func page(for target: DiaryLink.Target, on diary: Diary, today: Day = Day(of: .now)) -> UUID? {
        let form: String
        switch target {
        case .page(let page): form = page.form
        case .today: form = diary.page(.day, today).form
        case .event: return nil
        }
        return livePages.first { $0.form == form }?.id
    }

    /// The page it opens on: a diary on today, any other notebook where the student left it.
    func opens(on today: Day = Day(of: .now)) -> UUID? {
        let live = livePages
        guard let diary = live.lazy.compactMap(\.diary).first?.diary else { return lastPage }
        return page(for: .today, on: diary, today: today) ?? lastPage
    }

    /// That page itself, or the first when it is gone.
    var openPage: Page? {
        let live = livePages
        return live.isEmpty ? nil : live[place(of: nil, among: live)]
    }

    /// Where `page` is among `live`, the notebook's live pages. Nil: where the page it opens on is.
    /// That is asked once and not for each page: `opens` itself goes over all of them, and a long
    /// notebook took many seconds to open.
    func place(of page: UUID?, among live: [Page], opens: (Notebook) -> UUID? = { $0.opens() }) -> Int {
        let shown = page ?? opens(self)
        return live.firstIndex { $0.id == shown } ?? 0
    }
}
