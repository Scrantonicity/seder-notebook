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
    /// capitals, no marks of a short form (חדו״א is חדוא), a final letter as the letter it is
    /// (ם is מ), and every run of anything else that is not a letter or a digit as one space.
    nonisolated static func folded(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        var gap = false
        for scalar in text.decomposedStringWithCompatibilityMapping.lowercased().unicodeScalars {
            // Nearly all of what is typed, and it costs nothing to know: every name is folded
            // again at each letter of a search.
            if ("a"..."z").contains(scalar) || ("א"..."ת").contains(scalar) {
                if gap, !out.isEmpty { out.append(" ") }
                gap = false
                out.append(finalLetters[scalar] ?? scalar)
                continue
            }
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

    /// How `a` and `b` stand by name: by letters alone (points, accents and capitals
    /// do not count), with a number in a name read as a number.
    nonisolated static func nameOrder(_ a: String, _ b: String) -> ComparisonResult {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive, .numeric], range: nil, locale: hebrew)
    }

    private nonisolated static let hebrew = Locale(identifier: "he")
    /// Gershayim and geresh, and the quotation marks typed in their place.
    private nonisolated static let shortFormMarks: Set<Unicode.Scalar> = ["\u{05F4}", "\u{05F3}", "\"", "'", "\u{2019}", "\u{2018}", "\u{201D}", "\u{201C}"]
    /// The letters that are written another way at the end of a word, so that part of a word is
    /// found in it: "תרגילים" by "תרגילימ" and the other way.
    private nonisolated static let finalLetters: [Unicode.Scalar: Unicode.Scalar] = ["ך": "כ", "ם": "מ", "ן": "נ", "ף": "פ", "ץ": "צ"]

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
        let known = Set(subjects.map(\.id))
        return notebooks.filter { notebook in
            guard notebook.deletedAt == nil else { return false }
            return switch shelf {
            case .all: true
            case .subject(let id): notebook.subject == id && known.contains(id)
            case .noSubject: !(notebook.subject.map(known.contains) ?? false)
            }
        }
    }

    /// The side bar's lines: everything, then each subject in the student's order, then the
    /// notebooks under none. That last line is there only when there are subjects and some
    /// notebook is under none of them. Notebooks in the trash are not counted.
    static func sidebar(_ notebooks: [Notebook], subjects: [Subject]) -> [Row] {
        // Counted in one pass: the side bar is drawn again on every change to a notebook.
        let live = notebooks.filter { $0.deletedAt == nil }
        let counts = Dictionary(live.map { ($0.subject, 1) }, uniquingKeysWith: +)
        var rows = [Row(shelf: .all, title: everything, count: live.count, colour: nil)]
        rows += subjects.map { Row(shelf: .subject($0.id), title: $0.name, count: counts[$0.id] ?? 0, colour: $0.colour) }
        let rest = live.count - rows.dropFirst().reduce(0) { $0 + $1.count }
        if !subjects.isEmpty, rest > 0 { rows.append(Row(shelf: .noSubject, title: noSubject, count: rest, colour: nil)) }
        return rows
    }

    /// The notebooks the library shows: those on the chosen shelf that answer what was typed by
    /// their name and their subject's together, in the chosen order, pinned ones first. Every
    /// word typed must be there, whole or as part of a word; nothing typed finds everything.
    /// Give it the store's notebooks and subjects; notebooks in the trash are left out.
    static func shown(_ notebooks: [Notebook], on shelf: Shelf = .all, subjects: [Subject] = [], query: String = "",
                      sort: Sort = .recent) -> [Notebook] {
        var found = self.notebooks(notebooks, on: shelf, subjects: subjects)
        let words = folded(query).split(separator: " ")
        if !words.isEmpty {
            let names = Dictionary(subjects.map { ($0.id, folded($0.name)) }) { first, _ in first }
            found = found.filter { notebook in
                let text = folded(notebook.title) + " " + (notebook.subject.flatMap { names[$0] } ?? "")
                return words.allSatisfy { text.contains($0) }
            }
        }
        return found.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            switch sort {
            case .recent:
                if a.modified != b.modified { return a.modified > b.modified }
            case .name:
                let order = nameOrder(a.title, b.title)
                if order != .orderedSame { return order == .orderedAscending }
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
