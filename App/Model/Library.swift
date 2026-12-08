import Foundation

/// How the library finds and orders notebooks. Pure functions of the list, so that they are
/// tested without a screen; a library is some hundreds of notebooks at the most, all in memory.
enum Library {
    /// The order of the library. The raw value is what is kept in the iPad's settings.
    nonisolated enum Sort: String, CaseIterable, Identifiable, Sendable {
        /// The notebook changed last comes first.
        case recent
        /// By name, as a Hebrew index orders names.
        case name

        var id: Self { self }

        var title: String {
            switch self {
            case .recent: "אחרונות"
            case .name: "לפי שם"
            }
        }
    }

    /// The settings key the chosen order is kept under.
    nonisolated static let sortKey = "library.sort"

    /// A text as searching sees it: no vowel points or accents (Hebrew, Arabic or Latin), no
    /// capitals, no marks of a short form (חדו״א is חדוא), and every run of anything else that
    /// is not a letter or a digit as one space.
    nonisolated static func folded(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        var gap = false
        for scalar in text.decomposedStringWithCompatibilityMapping.lowercased().unicodeScalars {
            let properties = scalar.properties
            if properties.generalCategory == .nonspacingMark || properties.generalCategory == .enclosingMark { continue }
            if shortFormMarks.contains(scalar) { continue }
            if properties.isAlphabetic || properties.numericType != nil {
                if gap, !out.isEmpty { out.append(" ") }
                gap = false
                out.append(scalar)
            } else {
                gap = true
            }
        }
        return String(out)
    }

    /// Whether a title answers what was typed: every word typed is somewhere in the title,
    /// whole or as part of a word. Nothing typed finds everything.
    nonisolated static func matches(_ title: String, query: String) -> Bool {
        let title = folded(title)
        return folded(query).split(separator: " ").allSatisfy { title.contains($0) }
    }

    /// Whether `a` comes before `b` by name: by letters alone (points, accents and capitals
    /// do not count), with a number in a name read as a number.
    nonisolated static func nameComesFirst(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive, .numeric], range: nil, locale: hebrew) == .orderedAscending
    }

    private nonisolated static let hebrew = Locale(identifier: "he")
    /// Gershayim and geresh, and the quotation marks typed in their place.
    private nonisolated static let shortFormMarks: Set<Unicode.Scalar> = ["\u{05F4}", "\u{05F3}", "\"", "'", "\u{2019}", "\u{2018}", "\u{201D}", "\u{201C}"]

    /// What the side bar chooses between: every notebook, those under one subject, or those under none.
    nonisolated enum Shelf: Hashable, Sendable {
        case all, subject(UUID), noSubject
    }

    /// One line of the side bar: "הכול · 12", "סטטיסטיקה · 4", "ללא נושא · 3".
    nonisolated struct Row: Identifiable, Hashable, Sendable {
        let shelf: Shelf
        let title: String
        /// The notebooks there that are not in the trash.
        let count: Int
        /// The subject's colour, by its name in `Subject.palette`. Nil: none.
        let colour: String?

        var id: Shelf { shelf }
        var label: String { "\(title) · \(count)" }
    }

    static let everything = "הכול"
    static let noSubject = "ללא נושא"

    /// The subject a notebook is under, when that subject is still in the list.
    static func subject(of notebook: Notebook, in subjects: [Subject]) -> Subject? {
        notebook.subject.flatMap { id in subjects.first { $0.id == id } }
    }

    /// The notebooks on a shelf: those not in the trash, in the order they are given. A
    /// notebook whose subject is no longer in the list is under none.
    static func notebooks(_ notebooks: [Notebook], on shelf: Shelf, subjects: [Subject]) -> [Notebook] {
        notebooks.filter { notebook in
            guard notebook.deletedAt == nil else { return false }
            switch shelf {
            case .all: return true
            case .subject(let id): return subject(of: notebook, in: subjects)?.id == id
            case .noSubject: return subject(of: notebook, in: subjects) == nil
            }
        }
    }

    /// The side bar's lines: everything, then each subject in the student's order, then the
    /// notebooks under none. That last line is there only when there are subjects and some
    /// notebook is under none of them. Notebooks in the trash are not counted.
    static func sidebar(_ notebooks: [Notebook], subjects: [Subject]) -> [Row] {
        func count(_ shelf: Shelf) -> Int { self.notebooks(notebooks, on: shelf, subjects: subjects).count }
        var rows = [Row(shelf: .all, title: everything, count: count(.all), colour: nil)]
        rows += subjects.map { Row(shelf: .subject($0.id), title: $0.name, count: count(.subject($0.id)), colour: $0.colour) }
        if !subjects.isEmpty, count(.noSubject) > 0 {
            rows.append(Row(shelf: .noSubject, title: noSubject, count: count(.noSubject), colour: nil))
        }
        return rows
    }

    /// The notebooks the library shows: those on the chosen shelf that answer what was typed,
    /// in the chosen order, pinned ones first. Give it the store's notebooks and subjects;
    /// notebooks in the trash are left out.
    static func shown(_ notebooks: [Notebook], on shelf: Shelf = .all, subjects: [Subject] = [], query: String = "",
                      sort: Sort = .recent) -> [Notebook] {
        self.notebooks(notebooks, on: shelf, subjects: subjects).filter { matches($0.title, query: query) }.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            switch sort {
            case .recent:
                if a.modified != b.modified { return a.modified > b.modified }
            case .name:
                if nameComesFirst(a.title, b.title) { return true }
                if nameComesFirst(b.title, a.title) { return false }
            }
            // Never by chance: two that are equal so far keep one order.
            return (a.created, a.id.uuidString) < (b.created, b.id.uuidString)
        }
    }
}

extension Notebook {
    /// The pages the strip shows: the live ones, or of them only those the student marked.
    func stripPages(onlyBookmarks: Bool) -> [Page] {
        onlyBookmarks ? livePages.filter(\.isBookmarked) : livePages
    }
}
