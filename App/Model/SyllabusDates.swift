import Foundation

/// A day the student has to be ready for: an exam, something to hand in. From a syllabus, or by hand.
nonisolated struct OwnDate: Identifiable, Hashable, Codable, Sendable {
    var id = UUID()
    var title = ""
    var course = ""
    /// "2027-01-15": a day has no time zone.
    var day: String
    /// Minutes from midnight, when an hour is known.
    var minute: Int?
    /// How many days before it a reminder comes, in the evening. Nil: none does.
    var remind: Int?

    var isReady: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && Day(name: day) != nil }

    /// Six in the evening, that many days before.
    func reminder(calendar: Calendar = .current) -> Date? {
        guard let remind, let on = Day(name: day) else { return nil }
        let parts = (on + -remind).parts
        return calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: 18))
    }
}

/// The dates that are written in a syllabus. Read by plain rules on the iPad itself, so the student
/// goes over them before anything is kept.
nonisolated enum SyllabusDates {
    struct Found: Identifiable, Sendable {
        let id = UUID()
        var title: String
        var day: Day
        var minute: Int?
        /// The words around it speak of an exam or of something to hand in.
        var isLikely: Bool
    }

    /// What is still to come, by its day, and how many dates have passed.
    struct Reading: Sendable {
        var coming: [Found] = []
        var past = 0
    }

    // ponytail: a list of words, not an understanding of the text. A date it does not know is shown unticked.
    private static let hebrew = ["מבחן", "מבחנ", "בחינה", "בחינת", "בחינות", "מועד א", "מועד ב", "מועד ג", "בוחן", "בחנים", "הגשה", "הגשת", "הגשות", "להגיש", "יוגש", "תוגש",
                                 "מטלה", "מטלת", "מטלות", "תרגיל", "עבודה", "עבודת", "עבודות", "פרויקט", "פרוייקט", "רפרט"]
    private static let english: Set<String> = ["exam", "midterm", "final", "quiz", "test", "due", "submit", "submission", "deadline", "assignment", "homework", "project"]
    private static let monthsInEnglish = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    private static func rule(_ pattern: String) -> NSRegularExpression {
        // The patterns are written here, and each is run by a test.
        try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
    }

    private static let yearFirst = rule(#"(?<![\d./-])(\d{4})([./-])(\d{1,2})\2(\d{1,2})(?![\d/])"#)
    private static let dayFirst = rule(#"(?<![\d./:-])(\d{1,2})\s?([./-])\s?(\d{1,2})(?:\s?\2\s?(\d{4}|\d{2}))?(?![\d/:]|\.\d)"#)
    private static let inHebrew = rule(#"(?<!\d)(\d{1,2})\s*(?:ב|ל)?-?(ינואר|פברואר|מרץ|מרס|אפריל|מאי|יוני|יולי|אוגוסט|ספטמבר|אוקטובר|נובמבר|דצמבר)(?:,?\s*(\d{4}))?"#)
    private static let name = #"(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)(?:[a-z]{0,6})\.?"#
    private static let inEnglish = rule(#"(?<!\d)(\d{1,2})(?:st|nd|rd|th)?\s+(?:of\s+)?\b"# + name + #"(?![a-z])(?:,?\s*(\d{4}))?"#)
    private static let monthFirst = rule(#"\b"# + name + #"\s+(\d{1,2})(?:st|nd|rd|th)?(?!\d)(?:,?\s*(\d{4}))?"#)
    private static let hour = rule(#"(?<![\d:])([01]?\d|2[0-3]):([0-5]\d)(?![\d:])"#)
    /// After a number that is no date: a share of the grade, points, hours.
    private static let measure = rule(#"^\s*(%|אחוז|נק|נ["״]ז|ש["״]ס|שעות|points|credits|hours)"#)
    /// What is left of a line around a date once the date is out of it.
    private static let around = rule(#"\bב?יום\s+(ראשון|שני|שלישי|רביעי|חמישי|שישי|[א-ו]['׳]?)(?=\s*,?\s*$)|\b[א-ו]['׳](?=\s*,?\s*$)|\b(בתאריך|תאריך|בשעה|בשעות|עד|on|by|at)\b\s*[:,-]?(?=\s*$)|^(בשעה|בשעות|עד|at)\b"#)

    private struct Mark { let range: NSRange, day: Day, hasYear: Bool, isPlain: Bool }

    static func read(_ text: String, today: Day) -> Reading {
        var reading = Reading(), seen: Set<String> = [], above = ""
        let isBackwards = isBackwards(text)
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = isBackwards ? turned(clean(String(raw))) : clean(String(raw)), marks = Self.marks(in: line, today: today)
            guard !marks.isEmpty else {
                if hasLetters(line) { above = line }
                continue
            }
            for (at, mark) in marks.enumerated() {
                let part = Self.part(of: line, around: at, of: marks)
                var title = Self.title(of: part)
                if title.isEmpty { title = Self.title(of: line) }
                // The cells of a table may come one under the other.
                if title.isEmpty { title = Self.title(of: above) }
                let isWork = speaksOfWork(title + " " + part), isUntil = Self.isUntil(line, mark)
                // With no year it may be any number with a point in it.
                guard mark.hasYear || isWork || isUntil else { continue }
                guard seen.insert("\(mark.day.number) \(title)").inserted else { continue }
                if mark.day < today {
                    reading.past += 1
                    continue
                }
                // "2.1 מטלות" is a heading's number more often than a day in January.
                let isHeading = !mark.hasYear && mark.isPlain && mark.range.location == 0 && marks.count == 1 && hours(in: line).isEmpty
                reading.coming.append(Found(title: title, day: mark.day, minute: hours(in: after(line, at, of: marks)).min(), isLikely: !isHeading && (isWork || isUntil && !(mark.isPlain && !mark.hasYear))))
            }
        }
        // A file may be a whole book. What is ticked is not pushed out by what is not.
        if reading.coming.count > 200 { reading.coming = Array((reading.coming.filter(\.isLikely) + reading.coming.filter { !$0.isLikely }).prefix(200)) }
        reading.coming.sort { ($0.day, $0.minute ?? 0) < ($1.day, $1.minute ?? 0) }
        return reading
    }

    /// The name of the course as the file's name gives it: "סילבוס סטטיסטיקה 2027" is "סטטיסטיקה".
    static func course(of file: String) -> String {
        file.split { !$0.isLetter && !$0.isNumber && !"\"'׳״".contains($0) }
            .filter { !["סילבוס", "סילבוסים", "syllabus", "final", "copy", "עותק"].contains($0.lowercased()) && !$0.allSatisfy(\.isNumber) }
            .joined(separator: " ")
    }

    // MARK: A line

    /// Some files give each line of Hebrew from its end to its beginning: the letters that only end a
    /// word then stand at the heads of words.
    private static func isBackwards(_ text: String) -> Bool {
        let last: Set<Character> = ["ם", "ן", "ץ", "ף", "ך"], words = text.split { !$0.isLetter }.filter { $0.count > 1 }
        return words.count { last.contains($0.first ?? " ") } > words.count { last.contains($0.last ?? " ") }
    }

    /// The line from its other end, but for its numbers and its English.
    private static func turned(_ line: String) -> String {
        var made = "", run = ""
        for letter in line.reversed() {
            if letter.isASCII, letter.isLetter || letter.isNumber || (!run.isEmpty && "./:-".contains(letter)) {
                run.append(letter)
            } else {
                made += String(run.reversed())
                run = ""
                made.append(letter)
            }
        }
        return made + String(run.reversed())
    }

    /// "עד 5.1": the last day of something.
    private static func isUntil(_ line: String, _ mark: Mark) -> Bool {
        let before = (line as NSString).substring(to: mark.range.location).lowercased().split { !$0.isLetter && !$0.isNumber }
        return before.suffix(3).contains { ["עד", "until", "by"].contains($0) }
    }

    /// Without the marks of direction a file has between its letters, and in plain letters.
    private static func clean(_ line: String) -> String {
        let hidden: Set<Unicode.Scalar> = ["\u{200E}", "\u{200F}", "\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}", "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}", "\u{FEFF}"]
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: line.precomposedStringWithCompatibilityMapping.unicodeScalars.filter { !hidden.contains($0) }.map { ["–", "—", "־"].contains($0) ? "-" : $0 })
        return String(scalars).trimmingCharacters(in: .whitespaces)
    }

    private static func hasLetters(_ text: String) -> Bool { text.contains { $0.isLetter } }

    private static func marks(in line: String, today: Day) -> [Mark] {
        guard line.contains(where: \.isNumber) else { return [] }
        let whole = line as NSString, all = NSRange(location: 0, length: whole.length)
        var marks: [Mark] = []
        func number(_ match: NSTextCheckingResult, _ at: Int) -> Int? {
            match.range(at: at).location == NSNotFound ? nil : Int(whole.substring(with: match.range(at: at)))
        }
        func add(_ match: NSTextCheckingResult, _ year: Int?, _ month: Int, _ day: Int, isPlain: Bool = false) {
            guard !marks.contains(where: { NSIntersectionRange($0.range, match.range).length > 0 }), let found = Self.day(year, month, day, today: today) else { return }
            let after = whole.substring(from: NSMaxRange(match.range))
            guard year != nil || measure.firstMatch(in: after, range: NSRange(location: 0, length: (after as NSString).length)) == nil else { return }
            marks.append(Mark(range: match.range, day: found, hasYear: year != nil, isPlain: isPlain))
        }
        for match in yearFirst.matches(in: line, range: all) {
            if let year = number(match, 1), let month = number(match, 3), let day = number(match, 4) { add(match, year, month, day) }
        }
        for match in dayFirst.matches(in: line, range: all) {
            guard var day = number(match, 1), var month = number(match, 3) else { continue }
            let year = number(match, 4).map { $0 < 100 ? 2000 + $0 : $0 }, sign = whole.substring(with: match.range(at: 2))
            // "3-5" are pages or hours.
            if year == nil, sign == "-" { continue }
            if month > 12, day <= 12 { swap(&day, &month) }
            add(match, year, month, day, isPlain: sign == ".")
        }
        for match in inHebrew.matches(in: line, range: all) {
            let word = whole.substring(with: match.range(at: 2))
            if let day = number(match, 1), let month = Day.months.firstIndex(of: word == "מרס" ? "מרץ" : word) { add(match, number(match, 3), month + 1, day) }
        }
        for (rule, dayAt, monthAt) in [(inEnglish, 1, 2), (monthFirst, 2, 1)] {
            for match in rule.matches(in: line, range: all) {
                if let day = number(match, dayAt), let month = monthsInEnglish.firstIndex(of: whole.substring(with: match.range(at: monthAt)).lowercased()) {
                    add(match, number(match, 3), month + 1, day)
                }
            }
        }
        return marks.sorted { $0.range.location < $1.range.location }
    }

    /// Nil for a day there is not, and for a year that no course of now is in. With no year it is the
    /// one of this year, or of the next when that one was half a year ago and more.
    private static func day(_ year: Int?, _ month: Int, _ day: Int, today: Day) -> Day? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        let now = today.parts.year
        if let year, !(now - 1...now + 2).contains(year) { return nil }
        var found = Day(year ?? now, month, day)
        if year == nil, found.number < today.number - 180 { found = Day(now + 1, month, day) }
        return found.parts.day == day ? found : nil
    }

    /// What a date among others in its line is about: what stands before each of them when the line
    /// begins with words, and what stands after it when the line begins with a date.
    private static func part(of line: String, around at: Int, of marks: [Mark]) -> String {
        guard marks.count > 1 else { return line }
        let whole = line as NSString
        if hasLetters(whole.substring(to: marks[0].range.location)) {
            let from = at == 0 ? 0 : NSMaxRange(marks[at - 1].range)
            return whole.substring(with: NSRange(location: from, length: NSMaxRange(marks[at].range) - from))
        }
        let to = at == marks.count - 1 ? whole.length : marks[at + 1].range.location
        return whole.substring(with: NSRange(location: marks[at].range.location, length: to - marks[at].range.location))
    }

    /// Where the hour of a date is looked for: the whole line when the date is alone in it, else what
    /// stands between it and the next one.
    private static func after(_ line: String, _ at: Int, of marks: [Mark]) -> String {
        guard marks.count > 1 else { return line }
        let whole = line as NSString, from = NSMaxRange(marks[at].range)
        let to = at == marks.count - 1 ? whole.length : marks[at + 1].range.location
        return whole.substring(with: NSRange(location: from, length: to - from))
    }

    private static func hours(in text: String) -> [Int] {
        let whole = text as NSString
        return hour.matches(in: text, range: NSRange(location: 0, length: whole.length)).compactMap { match in
            guard let hours = Int(whole.substring(with: match.range(at: 1))), let minutes = Int(whole.substring(with: match.range(at: 2))) else { return nil }
            return hours * 60 + minutes
        }
    }

    private static func title(of text: String) -> String {
        var title = text
        for rule in [yearFirst, dayFirst, inHebrew, inEnglish, monthFirst, hour] {
            title = rule.stringByReplacingMatches(in: title, range: NSRange(location: 0, length: (title as NSString).length), withTemplate: " ")
        }
        let edges = CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",;:.-|/•*()[]"))
        title = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacingOccurrences(of: #"([,;:|-])(\s*[,;:|-])+"#, with: "$1", options: .regularExpression).trimmingCharacters(in: edges)
        // "מבחן ביום ה׳ בתאריך": one comes off after the other.
        for _ in 0..<3 {
            title = around.stringByReplacingMatches(in: title, range: NSRange(location: 0, length: (title as NSString).length), withTemplate: "").trimmingCharacters(in: edges)
        }
        guard hasLetters(title) else { return "" }
        // A sentence that begins after it is not of its name.
        if let end = title.range(of: ". "), title.distance(from: title.startIndex, to: end.lowerBound) > 8 { title = String(title[..<end.lowerBound]) }
        guard title.count > 60 else { return title }
        let cut = title.prefix(60)
        return String(cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut) + "…"
    }

    private static func speaksOfWork(_ text: String) -> Bool {
        hebrew.contains { text.contains($0) } || !english.isDisjoint(with: text.lowercased().split { !$0.isLetter }.map(String.init))
    }
}
