import AppIntents
import SwiftUI

// What Shortcuts and Siri can ask of the app. All of it is in the app itself and does what a
// key of the app does. A locked notebook is not opened, read or written from here: the app asks
// for the password. The names of the notebooks are given, as in the library.
//
// What a request is made of belongs to no actor, which its protocols say by themselves: written
// out, it is refused for the parts the system wraps.

/// The way from a request to the library's screen, which opens the notebook it is given.
@Observable
final class Doorway {
    /// The notebook that was asked for. The library takes it and sets it back to nil.
    var asked: UUID?

    /// What is open now, told to the iPad, so that "remind me of this" leads back to the notebook.
    static let open = "study.seder.notebook.open"

    static func notebook(in activity: NSUserActivity) -> UUID? {
        (activity.userInfo?["notebook"] as? String).flatMap(UUID.init(uuidString:))
    }

    static func tell(_ notebook: Notebook, in activity: NSUserActivity) {
        activity.title = notebook.title
        activity.addUserInfoEntries(from: ["notebook": notebook.id.uuidString])
        activity.requiredUserInfoKeys = ["notebook"]
    }
}

/// What was asked for could not be done, and why.
nonisolated enum AskProblem: Error, CustomLocalizedStringResourceConvertible {
    case gone, locked, nothing, notRecording

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .gone: "המחברת לא נמצאה."
        case .locked: "המחברת נעולה. אפשר לפתוח אותה באפליקציה, עם הסיסמה."
        case .nothing: "אין טקסט להוסיף."
        case .notRecording: "ההקלטה לא התחילה."
        }
    }
}

// MARK: Notebooks and subjects, as a request names them

nonisolated struct NotebookEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "מחברת"
    static let defaultQuery = NotebookQuery()
    let id: UUID
    let title: String
    let subject: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)", subtitle: "\(subject)") }
}

extension NotebookEntity {
    @MainActor init(_ notebook: Notebook, in store: NotebookStore) {
        self.init(id: notebook.id, title: notebook.title, subject: Library.subject(of: notebook, in: store.subjects)?.name ?? Library.noSubject)
    }
}

struct NotebookQuery: EntityStringQuery {
    @Dependency private var store: NotebookStore

    @MainActor func entities(for identifiers: [UUID]) async throws -> [NotebookEntity] {
        store.liveNotebooks.filter { identifiers.contains($0.id) }.map { NotebookEntity($0, in: store) }
    }

    @MainActor func entities(matching string: String) async throws -> [NotebookEntity] {
        Library.shown(store.notebooks, subjects: store.subjects, query: string).map { NotebookEntity($0, in: store) }
    }

    @MainActor func suggestedEntities() async throws -> [NotebookEntity] {
        Library.shown(store.notebooks).prefix(20).map { NotebookEntity($0, in: store) }
    }
}

nonisolated struct SubjectEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "נושא"
    static let defaultQuery = SubjectQuery()
    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct SubjectQuery: EntityQuery {
    @Dependency private var store: NotebookStore

    @MainActor func entities(for identifiers: [UUID]) async throws -> [SubjectEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    @MainActor func suggestedEntities() async throws -> [SubjectEntity] {
        let paths = Library.paths(store.subjects)
        return store.subjects.map { SubjectEntity(id: $0.id, name: paths[$0.id] ?? $0.name) }
    }
}

extension NotebookStore {
    /// The notebook of a request, when it is here and open to whoever asks.
    func answering(_ asked: NotebookEntity) throws -> Notebook {
        guard let notebook = notebook(asked.id), notebook.deletedAt == nil else { throw AskProblem.gone }
        guard !isLocked(notebook) else { throw AskProblem.locked }
        return notebook
    }

    /// A notebook as one tap in the library makes it: named for today, on the paper of the last one.
    func createForToday(title: String? = nil) -> Notebook {
        let new = NewNotebook.saved()
        return create(title: Library.freeTitle(title ?? new.title(), among: liveNotebooks.map(\.title)),
                      style: new.page ?? Library.lastPaper(notebooks))
    }

    /// Puts a text at the end of a notebook, on a page of its own and on more when it is long: a
    /// page the student writes on is held by the canvas, and nothing is written under its hands.
    /// Returns whether all of it was written.
    func add(text: String, to id: UUID) -> Bool {
        var rest = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        while !rest.isEmpty {
            guard let made = addPage(to: id), let page = notebook(id)?.pages.first(where: { $0.id == made }) else { return false }
            let edge = Space.s9 * 2, room = CGSize(width: page.size.width - 2 * edge, height: page.size.height - 2 * edge)
            let part = TextBody.start(of: rest, fitting: room)
            let body = TextBody(string: String(part).trimmingCharacters(in: .newlines))
            let frame = CGRect(x: edge, y: edge, width: room.width, height: min(room.height, TextLayout(body, width: room.width).height))
            guard save([PageElement(frame: frame, kind: .text(body))], notebook: id, page: made) else { return false }
            rest = rest[part.endIndex...].drop { $0.isWhitespace }
        }
        return true
    }
}

extension TextBody {
    /// As much of the start of `text` as fits, ending between words where it can. Never empty
    /// for a text that is not.
    static func start(of text: Substring, fitting room: CGSize) -> Substring {
        func fits(_ count: Int) -> Bool { TextLayout(TextBody(string: String(text.prefix(count))), width: room.width).height <= room.height }
        let text = text.prefix(8000) // more than a page holds: a long text is not laid out whole for each page
        if fits(text.count) { return text }
        var (low, high) = (1, text.count) // `low` fits, `high` does not
        while high - low > 1 {
            let middle = (low + high) / 2
            if fits(middle) { low = middle } else { high = middle }
        }
        let part = text.prefix(low)
        guard let space = part.lastIndex(where: \.isWhitespace), space > part.startIndex else { return part }
        return part[..<space]
    }
}

// MARK: What can be asked

struct OpenNotebookIntent: AppIntent {
    static let title: LocalizedStringResource = "פתיחת מחברת"
    static let openAppWhenRun = true
    @Parameter(title: "מחברת") var notebook: NotebookEntity
    @Dependency private var doorway: Doorway

    @MainActor func perform() async throws -> some IntentResult {
        doorway.asked = notebook.id // the library asks for the password of a locked one
        return .result()
    }
}

struct NewNotebookIntent: AppIntent {
    static let title: LocalizedStringResource = "מחברת חדשה"
    static let openAppWhenRun = true
    @Parameter(title: "שם") var name: String?
    @Dependency private var store: NotebookStore
    @Dependency private var doorway: Doorway

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<NotebookEntity> {
        let typed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let made = store.createForToday(title: typed.isEmpty ? nil : typed)
        doorway.asked = made.id
        return .result(value: NotebookEntity(made, in: store))
    }
}

struct FindNotebooksIntent: AppIntent {
    static let title: LocalizedStringResource = "חיפוש מחברות"
    static let description: IntentDescription? = "מחברות לפי השם, הנושא או המילים שבדפים."
    @Parameter(title: "מה לחפש") var words: String
    @Dependency private var store: NotebookStore

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<[NotebookEntity]> {
        let readable = store.liveNotebooks.filter { !store.isLocked($0) }.map { FindNotebook($0, in: store.folder($0.id)) }
        let content = await Finder.shared.notebooks(with: words, in: readable)
        return .result(value: Library.shown(store.notebooks, subjects: store.subjects, query: words, content: content).map { NotebookEntity($0, in: store) })
    }
}

struct AddTextIntent: AppIntent {
    static let title: LocalizedStringResource = "הוספת טקסט למחברת"
    static let description: IntentDescription? = "הטקסט נכנס לדף חדש בסוף המחברת."
    @Parameter(title: "טקסט") var text: String
    @Parameter(title: "מחברת") var notebook: NotebookEntity
    @Dependency private var store: NotebookStore

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let notebook = try store.answering(notebook)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AskProblem.nothing }
        guard store.add(text: text, to: notebook.id) else { return .result(dialog: "הטקסט לא נשמר. \(store.lastError ?? "")") }
        return .result(dialog: "הטקסט נוסף בסוף המחברת.")
    }
}

struct RenameNotebookIntent: AppIntent {
    static let title: LocalizedStringResource = "שינוי שם של מחברת"
    @Parameter(title: "מחברת") var notebook: NotebookEntity
    @Parameter(title: "שם חדש") var name: String
    @Dependency private var store: NotebookStore

    @MainActor func perform() async throws -> some IntentResult {
        var notebook = try store.answering(notebook)
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { throw AskProblem.nothing }
        notebook.title = typed
        store.update(notebook)
        return .result()
    }
}

struct MoveNotebookIntent: AppIntent {
    static let title: LocalizedStringResource = "העברת מחברת לנושא"
    @Parameter(title: "מחברת") var notebook: NotebookEntity
    @Parameter(title: "נושא") var subject: SubjectEntity
    @Dependency private var store: NotebookStore

    @MainActor func perform() async throws -> some IntentResult {
        let notebook = try store.answering(notebook)
        // Into a locked subject it would be locked too, without the password.
        guard store.closed(notebooks: [], subjects: [subject.id]).isEmpty else { throw AskProblem.locked }
        store.setSubject(subject.id, notebooks: [notebook.id])
        return .result()
    }
}

struct StartRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "התחלת הקלטה"
    static let description: IntentDescription? = "ההקלטה מתחילה במחברת שבחרת, או במחברת חדשה."
    static let openAppWhenRun = true // the microphone is given only to an app on screen
    @Parameter(title: "מחברת") var notebook: NotebookEntity?
    @Dependency private var store: NotebookStore
    @Dependency private var sound: SoundDesk
    @Dependency private var doorway: Doorway

    @MainActor func perform() async throws -> some IntentResult {
        // One that runs goes on: a second request does not end it.
        guard !sound.recorder.isOn else { return .result() }
        let id = try notebook.map { try store.answering($0).id } ?? store.createForToday().id
        doorway.asked = id
        await sound.record(in: id)
        guard sound.recorder.isOn else { throw AskProblem.notRecording }
        return .result()
    }
}

struct StopRecordingIntent: AppIntent {
    static let title: LocalizedStringResource = "סיום ההקלטה"
    @Dependency private var sound: SoundDesk

    @MainActor func perform() async throws -> some IntentResult {
        if sound.recorder.isOn { sound.recorder.stop() }
        return .result()
    }
}

/// Those that are in Shortcuts from the start, each with words to say. The words are in English
/// too: Siri does not listen in Hebrew on every iPad.
nonisolated struct NotebookShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NewNotebookIntent(), phrases: ["מחברת חדשה ב\(.applicationName)", "New notebook in \(.applicationName)"],
                    shortTitle: "מחברת חדשה", systemImageName: "square.and.pencil")
        AppShortcut(intent: OpenNotebookIntent(), phrases: ["פתיחת מחברת ב\(.applicationName)", "Open a notebook in \(.applicationName)"],
                    shortTitle: "פתיחת מחברת", systemImageName: "book")
        AppShortcut(intent: FindNotebooksIntent(), phrases: ["חיפוש ב\(.applicationName)", "Search in \(.applicationName)"],
                    shortTitle: "חיפוש מחברות", systemImageName: "magnifyingglass")
        AppShortcut(intent: AddTextIntent(), phrases: ["הוספת טקסט ב\(.applicationName)", "Add text in \(.applicationName)"],
                    shortTitle: "הוספת טקסט", systemImageName: "text.badge.plus")
        AppShortcut(intent: StartRecordingIntent(), phrases: ["התחלת הקלטה ב\(.applicationName)", "Start recording in \(.applicationName)"],
                    shortTitle: "התחלת הקלטה", systemImageName: "mic")
        AppShortcut(intent: StopRecordingIntent(), phrases: ["סיום ההקלטה ב\(.applicationName)", "Stop recording in \(.applicationName)"],
                    shortTitle: "סיום ההקלטה", systemImageName: "stop.circle")
    }
}
