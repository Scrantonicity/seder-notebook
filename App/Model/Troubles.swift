import Foundation
import Observation

/// What went wrong, written down on the iPad so that it can be told: what kind of thing, when, in which
/// version, and the system's error by its number. Never the name of a notebook, a file or a path, nor
/// anything that is in one. It goes to the team by itself (`tell`), unless the student turned that off,
/// and in a report the student sends (`ReportScreen`).
@Observable
final class Troubles {
    enum Kind: String {
        /// The list of the notebooks could not be opened, or was opened and could not be read.
        case indexUnopened, indexUnreadable, indexNotSaved
        /// Notebooks, or pages, that were on disk and not in the list, and are back in it.
        case notebooksRecovered, pagesRecovered
        case pageUnreadable, subjectsUnreadable, saveFailed, backupFailed
        /// The app stopped in the middle (`CrashWatch`).
        case crashed
        /// The app stood still, and went on or was closed (`CrashWatch`).
        case froze
    }

    nonisolated struct Line: Codable, Equatable {
        var date: Date
        /// `Kind`, as a word: a later version may know more of them.
        let kind: String
        let detail: String
        let version: String
        /// How many times in a row.
        var times = 1
        var id: UUID? = UUID()
        /// How many of the times the team was told of.
        var told: Int?

        var text: String {
            let day = date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false))
            // A line runs from the left: the Hebrew keeps to itself, and the numbers beside it to theirs.
            let kind = kind == Kind.froze.rawValue ? "\u{2068}האפליקציה נתקעה\u{2069}" : kind
            return ([day, kind, detail, version].filter { !$0.isEmpty } + (times > 1 ? ["x\(times)"] : [])).joined(separator: " | ")
        }
    }

    static let shared = Troubles()
    static let most = 60
    /// How many of them may be freezes, which can come many in a day: a crash is not pushed out by them.
    static let mostFreezes = 20

    /// The oldest first.
    private(set) var lines: [Line] = []
    /// Nil: only in memory, as in a test.
    @ObservationIgnored private var file: URL?

    /// From now on they are kept in `file`, after those that are there.
    func keep(in file: URL) {
        let before = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Line].self, from: $0) } ?? []
        self.file = file
        lines = (before + lines).suffix(Self.most).map { line in
            var line = line
            line.id = line.id ?? UUID()
            return line
        }
    }

    func note(_ kind: Kind, _ error: (any Error)? = nil, count: Int? = nil) {
        note(kind, detail: [error.map(Self.number), count.map(String.init)].compactMap(\.self).joined(separator: " "))
    }

    func note(_ kind: Kind, detail: String, version: String = Troubles.version, at date: Date = .now) {
        let line = Line(date: date, kind: kind.rawValue, detail: detail, version: version)
        if let last = lines.last, (last.kind, last.detail, last.version) == (line.kind, line.detail, line.version), kind != .crashed {
            (lines[lines.count - 1].times, lines[lines.count - 1].date) = (last.times + 1, date)
        } else {
            if kind == .froze, lines.count(where: { $0.kind == line.kind }) >= Self.mostFreezes,
               let oldest = lines.firstIndex(where: { $0.kind == line.kind }) { lines.remove(at: oldest) }
            lines = Array((lines + [line]).suffix(Self.most))
        }
        write()
    }

    private func write() {
        guard let file else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(lines).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: To the team

    /// The student's choice, in the app's defaults. Never set: they are sent.
    static let sendsKey = "faults.send"
    private static let address = URL(string: "https://eu.i.posthog.com/batch/")!
    @ObservationIgnored private var isTelling = false

    /// Sends what the team was not told of yet. What does not get through waits for the next time.
    func tell(key: String, model: String, system: String, post: (Data) async -> Bool = Troubles.post) async {
        let fresh = lines.filter { $0.times > $0.told ?? 0 }
        guard !key.isEmpty, !fresh.isEmpty, !isTelling,
              let letter = try? JSONEncoder().encode(Letter(fresh, key: key, model: model, system: system)) else { return }
        isTelling = true
        defer { isTelling = false }
        guard await post(letter) else { return }
        for line in fresh {
            if let at = lines.firstIndex(where: { $0.id == line.id }) { lines[at].told = line.times }
        }
        write()
    }

    static func post(_ letter: Data) async -> Bool {
        var request = URLRequest(url: address, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard let (_, answer) = try? await URLSession.shared.upload(for: request, from: letter) else { return false }
        return (answer as? HTTPURLResponse)?.statusCode == 200
    }

    /// What is sent, and nothing but it. Each fault goes under a name made up for it alone: neither the
    /// iPad nor the student can be told from it, nor that two came from one iPad.
    nonisolated struct Letter: Encodable {
        struct Event: Encodable {
            let event = "notebook_fault", distinct_id = UUID().uuidString
            let timestamp: String
            let properties: Properties
        }
        struct Properties: Encodable {
            let kind, detail, version, model, system: String
            let times: Int
            let noProfile = false, noPlace = true, address = "0.0.0.0"

            enum CodingKeys: String, CodingKey {
                case kind, detail, version, model, system, times
                case noProfile = "$process_person_profile", noPlace = "$geoip_disable", address = "$ip"
            }
        }
        let api_key: String
        let batch: [Event]

        init(_ lines: [Line], key: String, model: String, system: String) {
            api_key = key
            batch = lines.map {
                Event(timestamp: $0.date.formatted(.iso8601),
                      properties: Properties(kind: $0.kind, detail: $0.detail, version: $0.version, model: model, system: system, times: $0.times - ($0.told ?? 0)))
            }
        }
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
        link.queryItems = [URLQueryItem(name: "subject", value: "סדר נוטבוק \(version)"), URLQueryItem(name: "body", value: report)]
        return link.url
    }
}
