import Foundation

/// A day of the calendar, with no hour and no time zone: the days since the first of January 1970.
nonisolated struct Day: Hashable, Comparable, Sendable {
    let number: Int

    static let months = ["ינואר", "פברואר", "מרץ", "אפריל", "מאי", "יוני", "יולי", "אוגוסט", "ספטמבר", "אוקטובר", "נובמבר", "דצמבר"]
    static let weekdays = ["ראשון", "שני", "שלישי", "רביעי", "חמישי", "שישי", "שבת"]
    static let weekdayLetters = ["א", "ב", "ג", "ד", "ה", "ו", "ש"]

    private static let gregorian = calendar(.gregorian)
    private static let hebrewCalendar = calendar(.hebrew)

    private static func calendar(_ kind: Calendar.Identifier) -> Calendar {
        var calendar = Calendar(identifier: kind)
        calendar.timeZone = .gmt
        return calendar
    }

    init(number: Int) { self.number = number }

    init(_ year: Int, _ month: Int, _ day: Int) {
        let date = Self.gregorian.date(from: DateComponents(year: year, month: month, day: day)) ?? Date(timeIntervalSince1970: 0)
        number = Int((date.timeIntervalSince1970 / 86400).rounded(.down))
    }

    /// The day it is where the student is.
    init(of date: Date, in zone: TimeZone = .current) {
        var calendar = Self.gregorian
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }

    /// From a name such as "2027-03-14".
    init?(name: some StringProtocol) {
        let parts = name.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(parts[0], parts[1], parts[2])
        guard self.name == name else { return nil }
    }

    var name: String {
        let (year, month, day) = parts
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    static func < (a: Day, b: Day) -> Bool { a.number < b.number }
    static func + (day: Day, days: Int) -> Day { Day(number: day.number + days) }

    /// Noon, so that no rounding can move it to another day.
    private var date: Date { Date(timeIntervalSince1970: Double(number) * 86400 + 43200) }

    var parts: (year: Int, month: Int, day: Int) {
        let parts = Self.gregorian.dateComponents([.year, .month, .day], from: date)
        return (parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }

    /// 0 is Sunday.
    var weekday: Int { ((number + 4) % 7 + 7) % 7 }

    /// "14 במרץ"
    var title: String {
        let (_, month, day) = parts
        return "\(day) ב\(Self.months[month - 1])"
    }

    // MARK: The Hebrew calendar

    /// The Hebrew day that began on the evening before. Months are counted from Tishri; the sixth,
    /// the first Adar, is there in a leap year alone, and the seventh is Adar or the second Adar.
    var hebrew: (year: Int, month: Int, day: Int) {
        let parts = Self.hebrewCalendar.dateComponents([.year, .month, .day], from: date)
        return (parts.year ?? 1, parts.month ?? 1, parts.day ?? 1)
    }

    private static let hebrewMonths = ["תשרי", "חשוון", "כסלו", "טבת", "שבט", "אדר א׳", "אדר", "ניסן", "אייר", "סיוון", "תמוז", "אב", "אלול"]

    var hebrewMonth: String {
        let (year, month, _) = hebrew
        return month == 7 && (7 * year + 1) % 19 < 7 ? "אדר ב׳" : Self.hebrewMonths[month - 1]
    }

    /// "ה׳"
    var hebrewDay: String { Self.letters(hebrew.day) }

    /// "תשפ״ז"
    var hebrewYear: String { Self.letters(hebrew.year % 1000) }

    /// "ה׳ באדר ב׳ תשפ״ז"
    var hebrewTitle: String { "\(hebrewDay) ב\(hebrewMonth) \(hebrewYear)" }

    /// A number below a thousand in Hebrew letters.
    static func letters(_ number: Int) -> String {
        var rest = number, word = ""
        let values: [(Int, String)] = [(400, "ת"), (300, "ש"), (200, "ר"), (100, "ק"), (90, "צ"), (80, "פ"), (70, "ע"), (60, "ס"), (50, "נ"), (40, "מ"), (30, "ל"), (20, "כ"),
                                       (10, "י"), (9, "ט"), (8, "ח"), (7, "ז"), (6, "ו"), (5, "ה"), (4, "ד"), (3, "ג"), (2, "ב"), (1, "א")]
        for (value, letter) in values {
            // Fifteen and sixteen are written nine and six, nine and seven.
            if value == 10, rest == 15 || rest == 16 { continue }
            while rest >= value {
                word += letter
                rest -= value
            }
        }
        if word.count > 1 { word.insert("״", at: word.index(before: word.endIndex)) } else { word += "׳" }
        return word
    }

    // MARK: Holidays

    struct Occasion: Hashable, Sendable {
        let title: String
        /// No lessons and no work on it.
        var off = false
    }

    /// The holidays and memorial days of Israel that fall on it, from the Hebrew date and the
    /// rules that move some of them off the Sabbath or away from it.
    var occasion: Occasion? {
        let (_, month, day) = hebrew
        switch (month, day) {
        case (1, 1), (1, 2): return Occasion(title: "ראש השנה", off: true)
        case (1, 3) where weekday != 6, (1, 4) where weekday == 0: return Occasion(title: "צום גדליה")
        case (1, 9): return Occasion(title: "ערב יום כיפור")
        case (1, 10): return Occasion(title: "יום כיפור", off: true)
        case (1, 14): return Occasion(title: "ערב סוכות")
        case (1, 15): return Occasion(title: "סוכות", off: true)
        case (1, 16...20): return Occasion(title: "חול המועד סוכות")
        case (1, 21): return Occasion(title: "הושענא רבה")
        case (1, 22): return Occasion(title: "שמחת תורה", off: true)
        case (3, 24): return Occasion(title: "ערב חנוכה")
        case (3, 25...): return Occasion(title: "חנוכה")
        // Eight days, and the month they begin in has 29 or 30.
        case (4, 1...3): return (self + -day).hebrew.day - 25 + day < 8 ? Occasion(title: "חנוכה") : nil
        case (4, 10): return Occasion(title: "צום עשרה בטבת")
        case (5, 15): return Occasion(title: "ט״ו בשבט")
        case (7, 11) where weekday == 4, (7, 13) where weekday != 6: return Occasion(title: "תענית אסתר")
        case (7, 14): return Occasion(title: "פורים")
        case (7, 15): return Occasion(title: "שושן פורים")
        case (8, 14): return Occasion(title: "ערב פסח")
        case (8, 15): return Occasion(title: "פסח", off: true)
        case (8, 16...20): return Occasion(title: "חול המועד פסח")
        case (8, 21): return Occasion(title: "שביעי של פסח", off: true)
        case (8, 26) where weekday == 4, (8, 27) where weekday != 5 && weekday != 0, (8, 28) where weekday == 1:
            return Occasion(title: "יום הזיכרון לשואה ולגבורה")
        case (9, 18): return Occasion(title: "ל״ג בעומר")
        case (9, 28): return Occasion(title: "יום ירושלים")
        case (10, 5): return Occasion(title: "ערב שבועות")
        case (10, 6): return Occasion(title: "שבועות", off: true)
        case (11, 17) where weekday != 6, (11, 18) where weekday == 0: return Occasion(title: "צום י״ז בתמוז")
        case (12, 9) where weekday != 6, (12, 10) where weekday == 0: return Occasion(title: "תשעה באב")
        case (12, 15): return Occasion(title: "ט״ו באב")
        case (13, 29): return Occasion(title: "ערב ראש השנה")
        default:
            if isIndependenceDay { return Occasion(title: "יום העצמאות", off: true) }
            return (self + 1).isIndependenceDay ? Occasion(title: "יום הזיכרון") : nil
        }
    }

    /// The fifth of Iyar, but never on a Friday or a Sabbath, nor on a Monday, whose eve would
    /// be the Sabbath's.
    private var isIndependenceDay: Bool {
        let (_, month, day) = hebrew
        guard month == 9 else { return false }
        return switch day {
        case 3, 4: weekday == 4
        case 5: weekday != 1 && weekday != 5 && weekday != 6
        case 6: weekday == 2
        default: false
        }
    }
}
