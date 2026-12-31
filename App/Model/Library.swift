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
        /// The notebook made last comes first.
        case created

        var id: Self { self }

        var title: String {
            switch self {
            case .recent: "אחרונות"
            case .name: "לפי שם"
            case .created: "לפי יצירה"
            }
        }
    }

    /// The settings key the chosen order is kept under.
    nonisolated static let sortKey = "library.sort"

    /// A text as searching sees it: no vowel points or accents (Hebrew, Arabic or Latin), no
    /// capitals, no marks of a short form (חדו״א is חדוא), a final letter as the letter it is
    /// (ם is מ), and every run of anything else that is not a letter or a digit as one space.
    nonisolated static func folded(_ text: String) -> String { FoldedText(text).string }

    /// Whether one name is the other, or is part of it.
    nonisolated static func areAlike(_ a: String, _ b: String) -> Bool {
        let (a, b) = (folded(a), folded(b))
        return !a.isEmpty && !b.isEmpty && (a.contains(b) || b.contains(a))
    }

    /// How `a` and `b` stand by name: by letters alone (points, accents and capitals
    /// do not count), with a number in a name read as a number.
    nonisolated static func nameOrder(_ a: String, _ b: String) -> ComparisonResult {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive, .numeric], range: nil, locale: hebrew)
    }

    private nonisolated static let hebrew = Locale(identifier: "he")
    /// Gershayim and geresh, and the quotation marks typed in their place.
    nonisolated static let shortFormMarks: Set<Unicode.Scalar> = ["\u{05F4}", "\u{05F3}", "\"", "'", "\u{2019}", "\u{2018}", "\u{201D}", "\u{201C}"]
    /// The letters that are written another way at the end of a word, so that part of a word is
    /// found in it: "תרגילים" by "תרגילימ" and the other way.
    nonisolated static let finalLetters: [Unicode.Scalar: Unicode.Scalar] = ["ך": "כ", "ם": "מ", "ן": "נ", "ף": "פ", "ץ": "צ"]

    /// What the side bar chooses between: every notebook, those opened last, the pinned ones,
    /// those under one subject, or those under none.
    nonisolated enum Shelf: Hashable, Sendable {
        case all, opened, pinned, subject(UUID), noSubject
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
    static let openedLast = "אחרונות"
    static let pinned = "מועדפות"

    /// The settings key the notebooks opened last are kept under, by their ids (`dragText`).
    nonisolated static let openedKey = "library.opened"

    /// The ids of the notebooks opened last once `id` is opened: it, and up to nine before it.
    nonisolated static func opening(_ id: UUID, after opened: [UUID]) -> [UUID] {
        Array(([id] + opened.filter { $0 != id }).prefix(10))
    }

    /// The side bar's lines between everything and the subjects: the notebooks opened last, and
    /// the pinned ones. Each is there only when it has notebooks. `opened`: their ids.
    static func quickRows(_ notebooks: [Notebook], opened: [UUID]) -> [Row] {
        [(Shelf.opened, openedLast), (.pinned, pinned)].compactMap { shelf, title in
            let count = self.notebooks(notebooks, on: shelf, subjects: [], opened: opened).count
            return count == 0 ? nil : Row(shelf: shelf, title: title, count: count, colour: nil)
        }
    }

    /// The notebooks of the first screen: those opened last, in that order, and after them those
    /// written in last. `opened`: the ids of the first.
    static func latest(_ notebooks: [Notebook], opened: [UUID], count: Int) -> [Notebook] {
        let known = shown(notebooks, on: .opened, opened: opened)
        let ids = Set(known.map(\.id))
        let rest = notebooks.filter { $0.deletedAt == nil && !ids.contains($0.id) }.sorted { $0.modified > $1.modified }
        return Array((known + rest).prefix(count))
    }

    /// The subject a notebook is under, when that subject is still in the list.
    static func subject(of notebook: Notebook, in subjects: [Subject]) -> Subject? {
        notebook.subject.flatMap { id in subjects.first { $0.id == id } }
    }

    /// The notebooks on a shelf: those not in the trash, in the order they are given. A
    /// notebook whose subject is no longer in the list is under none. `deep`: those in the
    /// subjects inside a subject too. `opened`: the ids of those opened last.
    static func notebooks(_ notebooks: [Notebook], on shelf: Shelf, subjects: [Subject], deep: Bool = false, opened: [UUID] = []) -> [Notebook] {
        let known = Set(subjects.map(\.id))
        var wanted: Set<UUID> = []
        if case .subject(let id) = shelf, known.contains(id) { wanted = deep ? inside(id, subjects) : [id] }
        return notebooks.filter { notebook in
            guard notebook.deletedAt == nil else { return false }
            return switch shelf {
            case .all: true
            case .opened: opened.contains(notebook.id)
            case .pinned: notebook.isPinned
            case .subject: notebook.subject.map(wanted.contains) ?? false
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
    /// `content` are the notebooks whose pages hold the words (`Finder`): they are found by that.
    /// Give it the store's notebooks and subjects; notebooks in the trash are left out. Those
    /// opened last stand in the order they were opened, whatever the chosen one.
    static func shown(_ notebooks: [Notebook], on shelf: Shelf = .all, subjects: [Subject] = [], query: String = "",
                      content: Set<UUID> = [], sort: Sort = .recent, opened: [UUID] = []) -> [Notebook] {
        let words = folded(query).split(separator: " ")
        // What is typed is looked for in the subjects inside too; what a subject shows is its own.
        var found = self.notebooks(notebooks, on: shelf, subjects: subjects, deep: !words.isEmpty, opened: opened)
        if !words.isEmpty {
            let names = paths(subjects).mapValues(folded)
            found = found.filter { notebook in
                if content.contains(notebook.id) { return true }
                let text = folded(notebook.title) + " " + (notebook.subject.flatMap { names[$0] } ?? "")
                return words.allSatisfy { text.contains($0) }
            }
        }
        if shelf == .opened { return opened.compactMap { id in found.first { $0.id == id } } }
        return found.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            switch sort {
            case .recent:
                if a.modified != b.modified { return a.modified > b.modified }
            case .name:
                let order = nameOrder(a.title, b.title)
                if order != .orderedSame { return order == .orderedAscending }
            case .created:
                if a.created != b.created { return a.created > b.created }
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
