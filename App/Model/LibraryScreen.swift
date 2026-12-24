import Foundation

/// What the library's screen decides beyond finding and ordering: which shelf stands, where a
/// new notebook lands, and where notebooks can be moved. Pure functions, tested without a screen.
extension Library {
    /// The shelf to show when `shelf` was the one chosen: itself while the side bar still lists
    /// it, else everything. A subject can be deleted while it is on screen, and the line for
    /// notebooks under none goes when the last of them is given a subject.
    static func standing(_ shelf: Shelf, notebooks: [Notebook], subjects: [Subject], opened: [UUID] = []) -> Shelf {
        (sidebar(notebooks, subjects: subjects) + quickRows(notebooks, opened: opened)).contains { $0.shelf == shelf } ? shelf : .all
    }

    /// The subject a notebook made while `shelf` is on screen is put under. Nil: under none.
    nonisolated static func landing(on shelf: Shelf) -> UUID? {
        if case .subject(let id) = shelf { id } else { nil }
    }

    /// The colour a new subject is given, so that two subjects are told apart at a glance: the
    /// first of the six that no subject has, and by turn once all are taken.
    nonisolated static func nextColour(after subjects: [Subject]) -> String {
        let taken = Set(subjects.compactMap { SubjectColour(stored: $0.colour) })
        let all = SubjectColour.allCases
        return (all.first { !taken.contains($0) } ?? all[subjects.count % all.count]).stored
    }

    /// `name`, or "name 2", "name 3" and on when a notebook has it already: two made on one day
    /// are told apart.
    nonisolated static func freeTitle(_ name: String, among titles: [String]) -> String {
        let taken = Set(titles)
        guard taken.contains(name) else { return name }
        return (2...).lazy.map { "\(name) \($0)" }.first { !taken.contains($0) } ?? name
    }

    /// The paper a new notebook begins with: that of the notebook made last, as the student has
    /// it now. A notebook that begins with a page of a file says nothing about paper, and neither
    /// does the sample. A cover is passed over, to the page after it. White and lined until there
    /// is one. `shelf`: a template of the student's own that is no longer there is not begun with.
    static func lastPaper(_ notebooks: [Notebook], shelf: TemplateShelf? = nil) -> PageStyle {
        func paper(of notebook: Notebook) -> Page? {
            guard !notebook.isSample, let page = notebook.livePages.first(where: { !$0.isCover }), !page.isDiary else { return nil }
            guard page.isOwn else { return page.background == nil ? page : nil }
            return page.form.flatMap { shelf?.template($0) } == nil ? nil : page
        }
        let made = notebooks.compactMap { one in paper(of: one).map { (one.created, $0) } }
        return made.max { $0.0 < $1.0 }.map { PageStyle(of: $0.1) } ?? PageStyle()
    }

    /// How the notebooks are laid out. The raw value is what is kept in the iPad's settings.
    nonisolated enum Layout: String, CaseIterable, Sendable {
        /// Pictures of first pages.
        case grid
        /// A line for each.
        case list

        var other: Self { self == .grid ? .list : .grid }
        /// The key that turns to this layout: its words and its picture.
        var title: String { self == .grid ? "תצוגת תמונות" : "תצוגת רשימה" }
        var icon: String { self == .grid ? "square.grid.2x2" : "list.bullet" }
    }

    /// The settings key the chosen layout is kept under.
    nonisolated static let layoutKey = "library.layout"

    /// The settings key the notebook opened last is kept under, by its id.
    nonisolated static let lastKey = "library.last"

    /// The notebook the library offers to go on with: the one opened last while it is still
    /// here, else the one changed last. Nil when there are not two to choose between.
    static func last(_ notebooks: [Notebook], opened: UUID?) -> Notebook? {
        let live = notebooks.filter { $0.deletedAt == nil }
        guard live.count > 1 else { return nil }
        return live.first { $0.id == opened } ?? live.max { $0.modified < $1.modified }
    }

    /// What a long press on a notebook offers.
    nonisolated enum CardAction: Hashable, Sendable {
        case rename, duplicate, pin, unpin, move, cover, export, lock, unlock, details, trash

        var title: String {
            switch self {
            case .rename: "שינוי שם"
            case .duplicate: "שכפול"
            case .pin: "הוספה למועדפות"
            case .unpin: "הסרה מהמועדפות"
            case .move: "העברה לנושא"
            case .cover: "כריכה"
            case .export: "ייצוא"
            case .lock: "נעילה"
            case .unlock: "הסרת הנעילה"
            case .details: "פרטים"
            case .trash: "העברה לסל"
            }
        }

        /// The name of the system's picture for it.
        var icon: String {
            switch self {
            case .rename: "pencil"
            case .duplicate: "plus.square.on.square"
            case .pin: "star"
            case .unpin: "star.slash"
            case .move: "folder"
            case .cover: "book.closed"
            case .export: "square.and.arrow.up"
            case .lock: "lock"
            case .unlock: "lock.open"
            case .details: "info.circle"
            case .trash: "trash"
            }
        }
    }

    /// What a long press on `notebook` offers, in order: a pinned notebook is offered to be let go.
    /// `locked`: it has a lock of its own.
    static func cardMenu(for notebook: Notebook, locked: Bool = false) -> [CardAction] {
        [.rename, .duplicate, notebook.isPinned ? .unpin : .pin, .move, .cover, .export, locked ? .unlock : .lock, .details, .trash]
    }

    /// What the pin does to several notebooks at once: lets go only when all of them are pinned.
    static func pinAction(for notebooks: [Notebook]) -> CardAction {
        !notebooks.isEmpty && notebooks.allSatisfy(\.isPinned) ? .unpin : .pin
    }

    /// The notebooks that go when `id` is dragged: all the chosen ones, in the order on screen,
    /// when it is one of them, else it alone.
    nonisolated static func dragged(_ id: UUID, chosen: Set<UUID>?, order: [UUID]) -> [UUID] {
        guard let chosen, chosen.contains(id) else { return [id] }
        return order.filter(chosen.contains)
    }

    /// What is chosen once two fingers went from one notebook to another: all of those between
    /// them, in the order on screen, join the choice. When the first was chosen already, they leave it.
    nonisolated static func swept(from first: UUID, to last: UUID, order: [UUID], chosen: Set<UUID>) -> Set<UUID> {
        guard let a = order.firstIndex(of: first), let b = order.firstIndex(of: last) else { return chosen }
        let between = order[min(a, b)...max(a, b)]
        return chosen.contains(first) ? chosen.subtracting(between) : chosen.union(between)
    }

    /// Notebooks as a drag carries them, inside the app only, and read back where they are let go.
    nonisolated static func dragText(_ ids: [UUID]) -> String { ids.map(\.uuidString).joined(separator: "\n") }
    nonisolated static func notebooks(inDrag text: String) -> [UUID] {
        text.split(separator: "\n").compactMap { UUID(uuidString: String($0)) }
    }

    /// A place notebooks can be moved to: a subject, or none.
    nonisolated struct Target: Identifiable, Hashable, Sendable {
        /// Nil: under no subject.
        let subject: UUID?
        let title: String
        let colour: String?
        var shade: Int?
        var emoji: String?
        /// Whether every notebook being moved is there now.
        let on: Bool

        var id: UUID? { subject }
    }

    /// Where `notebooks` can be moved: each subject in the student's order, then none. Empty
    /// while there is no subject: then the only way is a new one.
    static func targets(for notebooks: [Notebook], subjects: [Subject]) -> [Target] {
        guard !subjects.isEmpty else { return [] }
        let now = Set(notebooks.map { subject(of: $0, in: subjects)?.id })
        func on(_ id: UUID?) -> Bool { now == [id] }
        let paths = paths(subjects)
        return tree(subjects).map(\.subject).map { Target(subject: $0.id, title: paths[$0.id] ?? $0.name, colour: $0.colour, shade: $0.shade, emoji: $0.emoji, on: on($0.id)) }
            + [Target(subject: nil, title: noSubject, colour: nil, on: on(nil))]
    }
}

extension Words {
    /// "אין מחברות", "מחברת אחת", "4 מחברות"
    nonisolated static func notebooks(_ count: Int) -> String {
        switch count {
        case 0: "אין מחברות"
        case 1: "מחברת אחת"
        default: "\(count) מחברות"
        }
    }

    /// What is asked before something goes: the question, and what will happen.
    nonisolated struct Question: Equatable, Sendable {
        let title: String
        let message: String
    }

    /// Before a subject is deleted: how much is in it, at any depth. The notebooks stay, or go to
    /// the trash with it, as the student says.
    static func subjectDeletion(_ subject: Subject, notebooks: [Notebook], subjects: [Subject]) -> Question {
        let count = Library.notebooks(notebooks, on: .subject(subject.id), subjects: subjects, deep: true).count
        let inner = Library.inside(subject.id, subjects).count - 1
        var message = count == 0 && inner == 0 ? "אין בו מחברות" : "יש בו \(count == 0 ? "" : Words.notebooks(count))"
        if inner > 0 { message += (count == 0 ? "" : " ו") + (inner == 1 ? "נושא אחד" : (count == 0 ? "" : "־") + "\(inner) נושאים") }
        return Question(title: "למחוק את הנושא ״\(subject.name)״?", message: message)
    }

    /// The one line where no notebook is shown: nothing answers what was typed, or the shelf is empty.
    nonisolated static func nothingHere(on shelf: Library.Shelf, query: String = "") -> String {
        let typed = query.trimmingCharacters(in: .whitespaces)
        if !typed.isEmpty { return "לא נמצאה מחברת לפי ״\(typed)״" }
        if case .subject = shelf { return "אין עדיין מחברות בנושא הזה" }
        return "אין כאן מחברות"
    }

    /// Where a notebook was left: "עמוד 3 מתוך 12 · לפני שעה". A notebook of one page, or one
    /// whose page is not known, says its age and length.
    static func leftAt(_ notebook: Notebook, now: Date) -> String {
        let pages = notebook.livePages
        guard notebook.pageCount > 1, let at = pages.firstIndex(where: { $0.id == notebook.lastPage }) else { return card(notebook, now: now) }
        return "\(pageCount(at + 1, of: max(notebook.pageCount, at + 1))) · \(age(of: notebook.modified, now: now))"
    }
}
