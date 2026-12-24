import Foundation

/// What the library's screen decides beyond finding and ordering: which shelf stands, where a
/// new notebook lands, and where notebooks can be moved. Pure functions, tested without a screen.
extension Library {
    /// The shelf to show when `shelf` was the one chosen: itself while the side bar still lists
    /// it, else everything. A subject can be deleted while it is on screen, and the line for
    /// notebooks under none goes when the last of them is given a subject.
    static func standing(_ shelf: Shelf, notebooks: [Notebook], subjects: [Subject]) -> Shelf {
        sidebar(notebooks, subjects: subjects).contains { $0.shelf == shelf } ? shelf : .all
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
        case rename, duplicate, pin, unpin, move, trash

        var title: String {
            switch self {
            case .rename: "שינוי שם"
            case .duplicate: "שכפול"
            case .pin: "הצמדה"
            case .unpin: "ביטול הצמדה"
            case .move: "העברה לנושא"
            case .trash: "העברה לסל"
            }
        }

        /// The name of the system's picture for it.
        var icon: String {
            switch self {
            case .rename: "pencil"
            case .duplicate: "plus.square.on.square"
            case .pin: "pin"
            case .unpin: "pin.slash"
            case .move: "folder"
            case .trash: "trash"
            }
        }
    }

    /// What a long press on `notebook` offers, in order: a pinned notebook is offered to be let go.
    static func cardMenu(for notebook: Notebook) -> [CardAction] {
        [.rename, .duplicate, notebook.isPinned ? .unpin : .pin, .move, .trash]
    }

    /// A place notebooks can be moved to: a subject, or none.
    nonisolated struct Target: Identifiable, Hashable, Sendable {
        /// Nil: under no subject.
        let subject: UUID?
        let title: String
        let colour: String?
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
        return subjects.map { Target(subject: $0.id, title: $0.name, colour: $0.colour, on: on($0.id)) }
            + [Target(subject: nil, title: noSubject, colour: nil, on: on(nil))]
    }
}

extension Words {
    /// What is asked before something goes: the question, and what will happen.
    nonisolated struct Question: Equatable, Sendable {
        let title: String
        let message: String
    }

    /// Before a subject is deleted: its notebooks stay, and how many they are.
    static func subjectDeletion(_ subject: Subject, notebooks: [Notebook]) -> Question {
        let count = Library.notebooks(notebooks, on: .subject(subject.id), subjects: [subject]).count
        let message = switch count {
        case 0: "אין בו מחברות"
        case 1: "המחברת שבו נשארת בספרייה, ללא נושא"
        default: "\(count) המחברות שבו נשארות בספרייה, ללא נושא"
        }
        return Question(title: "למחוק את הנושא ״\(subject.name)״?", message: message)
    }

    /// The one line where no notebook is shown: nothing answers what was typed, or the shelf is empty.
    nonisolated static func nothingHere(on shelf: Library.Shelf, query: String = "") -> String {
        if !query.trimmingCharacters(in: .whitespaces).isEmpty { return "אין מחברת בשם הזה" }
        if case .subject = shelf { return "אין עדיין מחברות בנושא הזה" }
        return "אין כאן מחברות"
    }

    /// Where a notebook was left: "עמוד 3 מתוך 12 · לפני שעה". A notebook of one page, or one
    /// whose page is not known, says its age and length.
    static func leftAt(_ notebook: Notebook, now: Date) -> String {
        let pages = notebook.livePages
        guard pages.count > 1, let at = pages.firstIndex(where: { $0.id == notebook.lastPage }) else { return card(notebook, now: now) }
        return "\(pageCount(at + 1, of: pages.count)) · \(age(of: notebook.modified, now: now))"
    }
}
