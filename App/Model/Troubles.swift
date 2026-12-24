import Foundation
import Observation

/// What went wrong, written down on the iPad so that it can be told: what kind of thing, when, in which
/// version, and the system's error by its number. Never the name of a notebook, a file or a path, nor
/// anything that is in one. It leaves the iPad only in a report the student sends (`ReportScreen`).
@Observable
final class Troubles {
    enum Kind: String {
        /// The list of the notebooks could not be opened, or was opened and could not be read.
        case indexUnopened, indexUnreadable, indexNotSaved
        /// Notebooks, or pages, that were on disk and not in the list, and are back in it.
        case notebooksRecovered, pagesRecovered
        case pageUnreadable, subjectsUnreadable, saveFailed, backupFailed
        /// A list that has a file of its own could not be opened (`KeptFile`).
        case listUnopened
        /// The app stopped in the middle (`CrashWatch`).
        case crashed
    }

    struct Line: Codable, Equatable {
        var date: Date
        /// `Kind`, as a word: a later version may know more of them.
        let kind: String
        let detail: String
        let version: String
        /// How many times in a row.
        var times = 1

        var text: String {
            let day = date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false))
            return ([day, kind, detail, version].filter { !$0.isEmpty } + (times > 1 ? ["x\(times)"] : [])).joined(separator: " | ")
        }
    }

    static let shared = Troubles()
    static let most = 60

    /// The oldest first.
    private(set) var lines: [Line] = []
    /// Nil: only in memory, as in a test.
    @ObservationIgnored private var file: URL?

    /// From now on they are kept in `file`, after those that are there.
    func keep(in file: URL) {
        let before = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Line].self, from: $0) } ?? []
        self.file = file
        lines = Array((before + lines).suffix(Self.most))
    }

    func note(_ kind: Kind, _ error: (any Error)? = nil, count: Int? = nil) {
        note(kind, detail: [error.map(Self.number), count.map(String.init)].compactMap(\.self).joined(separator: " "))
    }

    func note(_ kind: Kind, detail: String, version: String = Troubles.version, at date: Date = .now) {
        let line = Line(date: date, kind: kind.rawValue, detail: detail, version: version)
        if let last = lines.last, (last.kind, last.detail, last.version) == (line.kind, line.detail, line.version), kind != .crashed {
            (lines[lines.count - 1].times, lines[lines.count - 1].date) = (last.times + 1, date)
        } else {
            lines = Array((lines + [line]).suffix(Self.most))
        }
        guard let file else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(lines).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// When the app last stopped in the middle.
    var lastCrash: Date? { lines.last { $0.kind == Kind.crashed.rawValue }?.date }

    /// An error by its domain and code, and those of what is under it. Its words may name a file.
    nonisolated static func number(_ error: any Error) -> String {
        let error = error as NSError, under = error.userInfo[NSUnderlyingErrorKey] as? NSError
        return "\(error.domain) \(error.code)" + (under.map { " (\($0.domain) \($0.code))" } ?? "")
    }

    /// "0.4.0 (128)"
    nonisolated static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] as? String ?? "") (\(info["CFBundleVersion"] as? String ?? ""))"
    }

    /// The report as it is sent: what the student wrote, and under it what they let go along.
    func report(_ words: String, details: [(String, String)]?) -> String {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let details else { return words }
        return ([words, ""] + details.map { "\($0.0): \($0.1)" } + (lines.isEmpty ? [] : ["", "תקלות שנרשמו:"] + lines.suffix(Self.sent).map(\.text))).joined(separator: "\n")
    }
    /// How many of the lines go along: a mail that is opened by a link cannot be long.
    private static let sent = 30

    /// A letter to the team, for the iPad's mail app.
    static func mail(_ report: String) -> URL? {
        var link = URLComponents()
        (link.scheme, link.path) = ("mailto", "collaborate@seder.study")
        link.queryItems = [URLQueryItem(name: "subject", value: "מחברת סדר \(version)"), URLQueryItem(name: "body", value: report)]
        return link.url
    }
}
