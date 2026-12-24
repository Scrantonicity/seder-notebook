import Foundation

/// Whether the app is dark or light: as the iPad is, always one of the two, or dark between two
/// hours. The page has a choice of its own (`Page.shown(night:)`).
nonisolated enum AppLook: String, CaseIterable, Sendable {
    case system, light, dark, hours

    static let key = "view.look", from = "view.darkFrom", to = "view.darkTo"
    /// In minutes from midnight: from seven in the evening to seven in the morning.
    static let usual = (from: 19 * 60, to: 7 * 60)

    var name: String {
        switch self {
        case .system: "כמו באייפד"
        case .light: "בהיר"
        case .dark: "כהה"
        case .hours: "כהה לפי שעות"
        }
    }

    /// Nil: as the iPad is. The hours may go past midnight.
    func isDark(at minute: Int, from: Int, to: Int) -> Bool? {
        switch self {
        case .system: nil
        case .light: false
        case .dark: true
        case .hours: from <= to ? minute >= from && minute < to : minute >= from || minute < to
        }
    }

    static func minute(of date: Date, in calendar: Calendar = .current) -> Int {
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }

    /// Some day at this minute, for the wheel that chooses it.
    static func date(at minute: Int, in calendar: Calendar = .current) -> Date {
        calendar.startOfDay(for: .now).addingTimeInterval(TimeInterval(minute * 60))
    }
}
