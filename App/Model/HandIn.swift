import Foundation

/// What is known of a notebook that answers an assignment: which one, the file that last went out of
/// it, and the student's own mark. Nothing here comes from the course's site, or goes to it.
nonisolated struct HandIn: Codable, Hashable, Sendable {
    /// The assignment, as the platform calls it among what is due (`CourseDate.id`).
    var key: String
    /// The name the student gave the file, without its version. Absent: the course's and the assignment's.
    var name: String?
    /// Absent until a file goes out.
    var out: Out?
    /// Absent until the student says it was handed in.
    var mark: Mark?

    /// A page as it was. The app counts every change to what a page shows, so a mark that was taken
    /// back counts too: it may say that something changed when it looks the same, never the other way.
    struct Stamp: Codable, Hashable, Sendable {
        let page: UUID
        let revision: Int
        var elements: Int?
    }

    struct Out: Codable, Hashable, Sendable {
        var at: Date
        var version: Int
        var pages: [Stamp]
    }

    struct Mark: Codable, Hashable, Sendable {
        var at: Date
        var pages: [Stamp]
    }

    enum State: Equatable {
        case fresh, out(Date), changed(Date), marked(Date)

        var isMarked: Bool { if case .marked = self { true } else { false } }
        /// What went out is not what the notebook holds now.
        var isBehind: Bool { if case .changed = self { true } else { false } }
    }

    /// Where the assignment stands while its pages are as `pages` says.
    func state(_ pages: [Stamp]) -> State {
        if let mark, mark.pages == pages { return .marked(mark.at) }
        guard let out else { return .fresh }
        return out.pages == pages ? .out(out.at) : .changed(out.at)
    }

    /// The number of the file that goes out now. The same pages again are the same file.
    func version(_ pages: [Stamp]) -> Int {
        guard let out else { return 1 }
        return out.pages == pages ? out.version : out.version + 1
    }

    /// "סטטיסטיקה א - מטלה 4", and from the second file on "סטטיסטיקה א - מטלה 4 גרסה 2"
    static func title(_ name: String, version: Int) -> String { version > 1 ? name + ending(version) : name }

    /// The name the student wrote, without the version it came with. Nil when it is the one it would have anyway.
    static func kept(_ written: String, version: Int, usual: String) -> String? {
        var name = written.trimmingCharacters(in: .whitespacesAndNewlines)
        if version > 1, name.hasSuffix(ending(version)) { name.removeLast(ending(version).count) }
        return name.isEmpty || name == usual ? nil : name
    }

    private static func ending(_ version: Int) -> String { " גרסה \(version)" }
}

nonisolated extension Notebook {
    /// The pages as they are now. The empty ones the app keeps at the end are not pages yet.
    var stamps: [HandIn.Stamp] { ownPages.map { HandIn.Stamp(page: $0.id, revision: $0.revision, elements: $0.elementsRevision) } }

    /// Nil for a notebook that answers no assignment.
    var handInState: HandIn.State? { handIn?.state(stamps) }
}

extension NotebookStore {
    /// The notebook that answers the assignment. Nil also when it is in the trash: the assignment then starts anew.
    func notebook(answering key: String) -> Notebook? { liveNotebooks.first { $0.handIn?.key == key } }

    /// The pages a file to hand in is made of: every page of the original and every cover, and of
    /// the others those with something on them.
    func pagesToHandIn(of notebook: Notebook) -> [UUID] {
        notebook.livePages.filter { !$0.isOwn && $0.background != nil || $0.isCover || isWritten($0.id, in: notebook.id) }.map(\.id)
    }

    /// A file with the pages as `stamps` says went out. What was marked was another file.
    func wentOut(_ id: UUID, pages stamps: [HandIn.Stamp], name: String?) {
        guard var handIn = notebook(id)?.handIn else { return }
        handIn.out = HandIn.Out(at: now(), version: handIn.version(stamps), pages: stamps)
        (handIn.name, handIn.mark) = (name, nil)
        setHandIn(handIn, in: id)
    }

    /// The student says it was handed in, or takes that back.
    func markHandedIn(_ on: Bool, in id: UUID) {
        guard let notebook = notebook(id), var handIn = notebook.handIn else { return }
        handIn.mark = on ? HandIn.Mark(at: now(), pages: notebook.stamps) : nil
        setHandIn(handIn, in: id)
    }
}

extension Words {
    /// "215 ק״ב", "2.4 מ״ב". In the app's own words whatever the iPad's language is, so that it keeps
    /// its place in a line that has more numbers.
    nonisolated static func size(_ bytes: Int) -> String {
        bytes >= 1_000_000 ? String(format: "%.1f מ״ב", Double(bytes) / 1_000_000) : "\(max(1, bytes / 1000)) ק״ב"
    }

    /// "היום, 14:20", "אתמול, 9:05", "ב־3 בינואר, 14:20". `joint`: what stands before the hour.
    static func moment(_ date: Date, now: Date, joint: String = ", ") -> String {
        let days = Day(of: now).number - Day(of: date).number
        let day = days == 0 ? "היום" : days == 1 ? "אתמול" : "ב־" + Day(of: date).title
        return day + joint + SaveState.time(date)
    }

    /// Where an assignment stands, as far as the iPad was told. Nil when there is nothing to say.
    /// `brief`: on a card, beside the key that says the rest.
    static func handIn(_ state: HandIn.State, now: Date, brief: Bool = false) -> String? {
        switch state {
        case .fresh: nil
        case .out(let at): "יצא " + moment(at, now: now)
        case .changed(let at): brief ? "השתנה מאז שיצא" : "השתנה מאז שיצא " + moment(at, now: now)
        case .marked(let at): Day(of: at) == Day(of: now) ? "סימנת שהוגש, " + SaveState.time(at) : "סימנת שהוגש " + moment(at, now: now)
        }
    }

    /// The pages of the notebook that are not in the file, said before it goes out. Nil when all are.
    static func leftOut(_ count: Int, atEnd: Bool) -> String? {
        switch count {
        case 0: nil
        case 1: "דף ריק אחד \(atEnd ? "שנוסף בסוף " : "")נשאר בחוץ."
        default: "\(count) דפים ריקים \(atEnd ? "שנוספו בסוף " : "")נשארו בחוץ."
        }
    }

    /// The pages, by number, whose original could not be read.
    static func bare(_ places: [Int]) -> String {
        places.count == 1 ? "הדף המקורי של עמוד \(places[0]) לא נקרא, ובקובץ יש רק את מה שנכתב עליו."
            : "הדפים המקוריים של עמודים \(places.map(String.init).joined(separator: ", ")) לא נקראו, ובקובץ יש רק את מה שנכתב עליהם."
    }

    static let marks = "סימון: הוגש"
    static let takesMarkBack = "ביטול הסימון"
}
