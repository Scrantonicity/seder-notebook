import Foundation

/// What a new notebook begins with, as chosen in the settings: its name and its first page.
nonisolated struct NewNotebook: Codable, Equatable {
    /// Where today's date stands in the name.
    enum DatePlace: String, Codable, CaseIterable, Identifiable {
        case after, before, none
        var id: Self { self }

        var title: String {
            switch self {
            case .after: "אחרי השם"
            case .before: "לפני השם"
            case .none: "בלי תאריך"
            }
        }
    }

    static let plainWord = "מחברת"

    var word = NewNotebook.plainWord
    var date = DatePlace.after
    var time = false
    /// The page. Nil: as in the notebook made last.
    var page: PageStyle?

    /// "מחברת 6 בדצמ׳"
    func title(at now: Date = .now) -> String {
        let he = Locale(identifier: "he")
        let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let day = now.formatted(.dateTime.day().month(.abbreviated).locale(he))
        var parts = [word]
        switch date {
        case .after: parts.append(day)
        case .before: parts.insert(day, at: 0)
        case .none: break
        }
        if time { parts.append(now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().locale(he))) }
        let title = parts.filter { !$0.isEmpty }.joined(separator: " ")
        return title.isEmpty ? Self.plainWord : title
    }

    // MARK: Kept on the iPad

    private static let key = "new.notebook"

    static func saved(in defaults: UserDefaults = .standard) -> NewNotebook {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(NewNotebook.self, from: $0) } ?? NewNotebook()
    }

    func save(in defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}
