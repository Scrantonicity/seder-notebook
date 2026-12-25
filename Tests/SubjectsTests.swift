import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// Subjects: the library's one level of order. The student names them and puts notebooks under
/// them. A subject is a label and never a holder: whatever happens to it, the notebooks stay.
@MainActor
struct SubjectsTests {
    let dir = tempDirectory()
    let fm = FileManager.default
    let start = Date(timeIntervalSince1970: 1_796_000_000)
    var indexURL: URL { dir.appending(path: "notebooks.json") }
    var subjectsURL: URL { dir.appending(path: "subjects.json") }
    private func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path(percentEncoded: false)) }
    private func text(_ url: URL) throws -> String { String(decoding: try Data(contentsOf: url), as: UTF8.self) }
    private func names() throws -> [String] { try fm.contentsOfDirectory(atPath: dir.path(percentEncoded: false)).sorted() }

    @Test func subjectsAndWhatIsUnderThemSurviveARelaunch() throws {
        var clock = start
        let store = NotebookStore(directory: dir, now: { clock })
        let (a, b, c) = (store.create(title: "סטטיסטיקה א"), store.create(title: "הסתברות"), store.create(title: "מבוא לכלכלה"))
        #expect(store.subjects.isEmpty)
        // Until there is a subject, the index is written as it always was.
        #expect(!String(decoding: try Data(contentsOf: indexURL), as: UTF8.self).contains("subject"))
        // And there is no file of subjects: none is the same as no subjects.
        #expect(!exists(subjectsURL))

        clock += 3600
        let maths = store.createSubject(name: "  מתמטיקה ", colour: "blue")
        let economics = store.createSubject(name: "כלכלה")
        #expect(maths == Subject(id: maths.id, name: "מתמטיקה", colour: "blue", created: clock))
        #expect(economics.colour == nil)
        #expect(store.subjects == [maths, economics])
        store.setSubject(maths.id, notebooks: [a.id, b.id, UUID()])
        store.setSubject(economics.id, notebooks: [c.id])
        #expect(store.notebooks.map(\.subject) == [maths.id, maths.id, economics.id])
        // Putting a notebook under a subject is not writing in it.
        #expect(store.notebooks.map(\.modified) == [a, b, c].map(\.modified))
        // They are kept in a file of their own. The index, which an older build writes over, has none of it.
        #expect(exists(subjectsURL))
        #expect(try !text(indexURL).contains("subject"))

        let reopened = NotebookStore(directory: dir, now: { clock })
        #expect(reopened.lastError == nil)
        #expect(reopened.subjects == store.subjects)
        #expect(reopened.notebooks == store.notebooks)

        // Renamed, recoloured, and taken out from under a subject.
        reopened.renameSubject(maths.id, to: "מתמטיקה ב")
        reopened.renameSubject(economics.id, to: "   ") // no name is no change
        reopened.setSubjectColour("green", subject: economics.id)
        reopened.setSubjectColour(nil, subject: maths.id)
        reopened.setSubject(nil, notebooks: [b.id])
        #expect(reopened.subjects.map(\.name) == ["מתמטיקה ב", "כלכלה"])
        #expect(reopened.subjects.map(\.colour) == [nil, "green"])
        #expect(reopened.subjects.map(\.created) == [clock, clock])
        #expect(reopened.notebooks.map(\.subject) == [maths.id, nil, economics.id])
        #expect(NotebookStore(directory: dir, now: { clock }).subjects == reopened.subjects)

        // What is not a subject or a colour is not taken.
        reopened.setSubject(UUID(), notebooks: [a.id])
        #expect(reopened.notebook(a.id)?.subject == maths.id)
        reopened.setSubjectColour("mauve", subject: economics.id)
        #expect(reopened.subjects[1].colour == nil)
        #expect(reopened.createSubject(name: " ", colour: "mauve") == Subject(id: reopened.subjects[2].id, name: "נושא חדש", colour: nil, created: clock))
        reopened.renameSubject(UUID(), to: "אין כזה")
        #expect(reopened.subjects.count == 3)
        #expect(Set(Subject.palette).count == 8)
    }

    @Test func theSubjectsKeepTheOrderTheStudentSet() throws {
        let store = NotebookStore(directory: dir, now: { start })
        let made = ["א", "ב", "ג", "ד"].map { store.createSubject(name: $0) }
        func names() -> [String] { store.subjects.map(\.name) }
        #expect(names() == ["א", "ב", "ג", "ד"])

        // As a list on screen reports a move: the place is counted before the move.
        store.moveSubject(fromOffsets: [3], toOffset: 0)
        #expect(names() == ["ד", "א", "ב", "ג"])
        store.moveSubject(fromOffsets: [0], toOffset: 4)
        #expect(names() == ["א", "ב", "ג", "ד"])
        store.moveSubject(fromOffsets: [0, 2], toOffset: 4) // two together, in their order
        #expect(names() == ["ב", "ד", "א", "ג"])
        store.moveSubject(fromOffsets: [1], toOffset: 1) // onto itself
        store.moveSubject(fromOffsets: [1], toOffset: 2)
        store.moveSubject(fromOffsets: [9], toOffset: 0) // no such place
        store.moveSubject(fromOffsets: [], toOffset: 0)
        #expect(names() == ["ב", "ד", "א", "ג"])
        store.moveSubject(fromOffsets: [0], toOffset: 99)
        #expect(names() == ["ד", "א", "ג", "ב"])

        let reopened = NotebookStore(directory: dir, now: { start })
        #expect(reopened.subjects.map(\.name) == ["ד", "א", "ג", "ב"])
        #expect(Set(reopened.subjects.map(\.id)) == Set(made.map(\.id)))
    }

    @Test func deletingASubjectKeepsItsNotebooksAndTheirInk() throws {
        let store = NotebookStore(directory: dir, now: { start })
        let subject = store.createSubject(name: "מתמטיקה", colour: "red")
        let other = store.createSubject(name: "כלכלה")
        let (live, trashed, elsewhere) = (store.create(title: "סטטיסטיקה א"), store.create(title: "הסתברות"), store.create(title: "מאקרו"))
        for notebook in [live, trashed, elsewhere] { store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id) }
        store.save([PageElement(frame: CGRect(x: 80, y: 120, width: 400, height: 60), kind: .text(TextBody(string: "שונות")))],
                   notebook: live.id, page: live.pages[0].id)
        store.setSubject(subject.id, notebooks: [live.id, trashed.id])
        store.setSubject(other.id, notebooks: [elsewhere.id])
        store.trashNotebook(trashed.id)
        store.lastTrashed = nil
        let root = dir.path(percentEncoded: false)
        let files = try fm.subpathsOfDirectory(atPath: root).filter { $0 != "notebooks.json" }.sorted()
        let changed = store.notebooks.map(\.modified)

        store.deleteSubject(subject.id)
        store.deleteSubject(UUID()) // no such subject
        #expect(store.subjects == [other])
        // Every notebook is where it was: the live ones live, the one in the trash in the trash. None was sent there.
        #expect(store.liveNotebooks.map(\.id) == [live.id, elsewhere.id])
        #expect(store.trashedNotebooks.map(\.id) == [trashed.id])
        #expect(store.lastTrashed == nil)
        #expect(store.notebooks.map(\.subject) == [nil, nil, other.id])
        #expect(store.notebooks.map(\.modified) == changed)
        #expect(try fm.subpathsOfDirectory(atPath: root).filter { $0 != "notebooks.json" }.sorted() == files)

        let reopened = NotebookStore(directory: dir, now: { start })
        #expect(reopened.lastError == nil)
        #expect(reopened.subjects == [other])
        for notebook in [live, trashed, elsewhere] {
            #expect(reopened.drawing(notebook: notebook.id, page: notebook.pages[0].id).strokes.count == 1)
        }
        #expect(reopened.elements(notebook: live.id, page: live.pages[0].id).count == 1)
        // Out of the trash it is under no subject, not under one that is gone.
        reopened.restoreNotebook(trashed.id)
        #expect(reopened.notebook(trashed.id)?.subject == nil)
        // With the last subject gone the index is as it was before there were any.
        reopened.deleteSubject(other.id)
        #expect(!String(decoding: try Data(contentsOf: indexURL), as: UTF8.self).contains("subject"))
    }

    @Test func theTrashACopyAndARecoveredNotebook() throws {
        var clock = start
        let store = NotebookStore(directory: dir, now: { clock })
        let subject = store.createSubject(name: "מתמטיקה")
        let notebook = store.create(title: "סטטיסטיקה א")
        store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id)
        store.setSubject(subject.id, notebooks: [notebook.id])

        // A copy is under the same subject. Through the trash and back a notebook keeps its subject.
        let copy = try #require(store.duplicateNotebook(notebook.id))
        #expect(store.notebook(copy)?.subject == subject.id)
        store.trashNotebook(notebook.id)
        #expect(store.notebook(notebook.id)?.subject == subject.id)
        store.undoTrash()
        #expect(store.liveNotebooks.map(\.subject) == [subject.id, subject.id])
        // Deleted for good after its 30 days, a notebook goes and its subject stays.
        store.trashNotebook(copy)
        clock += 31 * 24 * 3600
        let later = NotebookStore(directory: dir, now: { clock })
        #expect(later.notebooks.map(\.id) == [notebook.id])
        #expect(later.subjects == [subject])

        // A notebook the index lost comes back by its name, and under its subject: the subjects are not in the index.
        try fm.removeItem(at: indexURL)
        let recovered = NotebookStore(directory: dir, now: { clock })
        #expect(recovered.lastError == nil)
        #expect(recovered.notebooks.map(\.title) == ["סטטיסטיקה א"])
        #expect(recovered.notebooks.map(\.subject) == [subject.id])
        #expect(recovered.subjects == [subject])
        #expect(recovered.drawing(notebook: notebook.id, page: notebook.pages[0].id).strokes.count == 1)
    }

    // MARK: The file of subjects

    /// The file exactly as this build writes it. A later build must still read this text. The
    /// second notebook in it is under a subject that is not in the list.
    static let subjectsFileV1 = """
    {
      "of" : {
        "0A6B7C8D-1111-4222-8333-944455566677" : "DEADBEEF-0000-4000-8000-000000000000",
        "70ED8696-E879-48A3-AD17-60A4CB811FE2" : "5E0F1C2A-7B11-4D0E-9A53-1C6D2E8F0A01"
      },
      "subjects" : [
        {
          "colour" : "blue",
          "created" : "2026-12-08T07:00:00Z",
          "id" : "5E0F1C2A-7B11-4D0E-9A53-1C6D2E8F0A01",
          "name" : "מתמטיקה"
        },
        {
          "created" : "2026-12-08T07:05:00Z",
          "id" : "5E0F1C2A-7B11-4D0E-9A53-1C6D2E8F0A02",
          "name" : "כלכלה"
        }
      ],
      "version" : 1
    }
    """

    /// The index beside it: the three notebooks, as any build since 0.2.0 writes them.
    private var plainIndex: String {
        get throws {
            let lines = Self.indexWithSubjects.components(separatedBy: "\n")
            let cut = try #require(lines.firstIndex { $0.contains("\"subjects\"") })
            let kept = lines[..<cut].filter { !$0.contains("\"subject\"") } + ["}"]
            return kept.joined(separator: "\n").replacingOccurrences(of: "\"schemaVersion\" : 2,", with: "\"schemaVersion\" : 2")
        }
    }

    @Test func theFileOfSubjectsIsReadAndWrittenInItsOneShape() throws {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(try plainIndex.utf8).write(to: indexURL)
        try Data(Self.subjectsFileV1.utf8).write(to: subjectsURL)
        let store = NotebookStore(directory: dir, now: { start })
        #expect(store.lastError == nil)
        try #require(store.subjects.map(\.name) == ["מתמטיקה", "כלכלה"])
        #expect(store.subjects.map(\.colour) == ["blue", nil])
        #expect(store.subjects[0].created == ISO8601DateFormatter().date(from: "2026-12-08T07:00:00Z"))
        #expect(store.notebooks.map(\.title) == ["סטטיסטיקה א", "טיוטה", "מאקרו"])
        #expect(store.notebooks.map(\.subject) == [store.subjects[0].id, nil, UUID(uuidString: "DEADBEEF-0000-4000-8000-000000000000")])
        // Opening wrote nothing.
        #expect(try text(subjectsURL) == Self.subjectsFileV1)
        #expect(try text(indexURL) == plainIndex)
        #expect(try names() == ["notebooks.json", "subjects.json"])

        // A change and its opposite write the same text back, and leave the index as it is.
        store.setSubject(store.subjects[1].id, notebooks: [store.notebooks[1].id])
        #expect(try text(subjectsURL) != Self.subjectsFileV1)
        store.setSubject(nil, notebooks: [store.notebooks[1].id])
        #expect(try text(subjectsURL) == Self.subjectsFileV1)
        #expect(try text(indexURL) == plainIndex)
        // A change to a notebook that is no change of subject leaves the file of subjects as it is.
        store.setPinned(true, notebook: store.notebooks[0].id)
        #expect(try text(subjectsURL) == Self.subjectsFileV1)
        #expect(try !text(indexURL).contains("subject"))
    }

    /// An older build knows nothing of subjects and writes the index whole. What the student
    /// named is not in the index, so it is all there after.
    @Test func anOlderBuildThatRewritesTheIndexCannotDropTheSubjects() throws {
        let store = NotebookStore(directory: dir, now: { start })
        let (a, b) = (store.create(title: "סטטיסטיקה א"), store.create(title: "מאקרו"))
        let maths = store.createSubject(name: "מתמטיקה", colour: "blue")
        let economics = store.createSubject(name: "כלכלה")
        store.setSubject(maths.id, notebooks: [a.id])
        store.setSubject(economics.id, notebooks: [b.id])
        let copy = try #require(store.duplicateNotebook(a.id)) // a copy is under its original's subject
        let filed = try Data(contentsOf: subjectsURL)

        #expect(try Build020.read(dir).notebooks.map(\.id) == [a.id, copy, b.id])
        try Build020.rewrite(dir)
        #expect(try Data(contentsOf: subjectsURL) == filed)
        let back = NotebookStore(directory: dir, now: { start })
        #expect(back.lastError == nil)
        #expect(back.subjects == [maths, economics])
        #expect(back.notebooks.map(\.subject) == [maths.id, maths.id, economics.id])
        #expect(back.notebooks == store.notebooks)
    }

    @Test func aFileOfSubjectsThatCannotBeReadIsSetAsideAndNeverWrittenOver() throws {
        // What a bad shutdown can leave, and what a later build may write.
        let later = Self.subjectsFileV1.replacingOccurrences(of: "\"version\" : 1", with: "\"version\" : 2")
        for damaged in [Data(count: 4096), Data(later.utf8)] {
            let dir = tempDirectory()
            let url = dir.appending(path: "subjects.json")
            func names() throws -> [String] { try fm.contentsOfDirectory(atPath: dir.path(percentEncoded: false)).sorted() }
            let made = NotebookStore(directory: dir, now: { start })
            let notebook = made.create(title: "סטטיסטיקה א")
            made.setSubject(made.createSubject(name: "מתמטיקה").id, notebooks: [notebook.id])
            try damaged.write(to: url)

            // A relaunch: no subjects, the student is told, every notebook is there, and the file has not moved.
            let store = NotebookStore(directory: dir, now: { start })
            #expect(store.subjects.isEmpty)
            #expect(store.lastError != nil)
            #expect(store.notebooks.map(\.id) == [notebook.id])
            #expect(store.notebooks.map(\.subject) == [nil])
            #expect(try Data(contentsOf: url) == damaged)
            // Whatever else changes leaves it alone.
            store.setPinned(true, notebook: notebook.id)
            store.setSubject(nil, notebooks: [notebook.id])
            store.deleteSubject(UUID())
            #expect(try Data(contentsOf: url) == damaged)
            #expect(try names() == ["notebooks.earlier.json", "notebooks.json", "subjects.json"])

            // The student makes a subject. What was there is kept beside the new file.
            let subject = store.createSubject(name: "כלכלה")
            #expect(try names() == ["notebooks.earlier.json", "notebooks.json", "subjects.json", "subjects.json.corrupt-\(Int(start.timeIntervalSince1970))"])
            #expect(try Data(contentsOf: url.appendingPathExtension("corrupt-\(Int(start.timeIntervalSince1970))")) == damaged)
            #expect(NotebookStore(directory: dir, now: { start }).subjects == [subject])
            // Once only.
            store.renameSubject(subject.id, to: "מאקרו")
            #expect(try names().count == 4)
        }
    }

    // MARK: Subjects that were written into the index

    /// The index as the builds before the file of subjects wrote it once there were subjects:
    /// the subjects in a list of their own, and each notebook's subject in its record. This
    /// build still reads this text, once. The third notebook is under a subject that is not
    /// in the list.
    static let indexWithSubjects = """
    {
      "notebooks" : [
        {
          "created" : "2026-12-07T21:41:03Z",
          "id" : "70ED8696-E879-48A3-AD17-60A4CB811FE2",
          "isSample" : false,
          "modified" : "2026-12-07T22:00:00Z",
          "pages" : [
            {
              "id" : "D95EE000-5D55-42B7-93CE-ED7C7FF2EFF3",
              "paper" : "grid",
              "paperColor" : "dark",
              "revision" : 3,
              "size" : [
                768,
                1086
              ]
            }
          ],
          "subject" : "5E0F1C2A-7B11-4D0E-9A53-1C6D2E8F0A01",
          "title" : "סטטיסטיקה א"
        },
        {
          "created" : "2026-12-07T21:45:00Z",
          "id" : "8FE840AB-64E4-42DD-AC1F-487D3A49C879",
          "isSample" : false,
          "modified" : "2026-12-07T21:45:00Z",
          "pages" : [

          ],
          "title" : "טיוטה"
        },
        {
          "created" : "2026-12-07T21:50:00Z",
          "id" : "0A6B7C8D-1111-4222-8333-944455566677",
          "isSample" : false,
          "modified" : "2026-12-07T21:50:00Z",
          "pages" : [

          ],
          "subject" : "DEADBEEF-0000-4000-8000-000000000000",
          "title" : "מאקרו"
        }
      ],
      "schemaVersion" : 2,
      "subjects" : [
        {
          "colour" : "blue",
          "created" : "2026-12-08T07:00:00Z",
          "id" : "5E0F1C2A-7B11-4D0E-9A53-1C6D2E8F0A01",
          "name" : "מתמטיקה"
        },
        {
          "created" : "2026-12-08T07:05:00Z",
          "id" : "5E0F1C2A-7B11-4D0E-9A53-1C6D2E8F0A02",
          "name" : "כלכלה"
        }
      ]
    }
    """

    private func withSubjects() throws -> (store: NotebookStore, maths: UUID, economics: UUID, ids: [UUID]) {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(Self.indexWithSubjects.utf8).write(to: indexURL)
        let store = NotebookStore(directory: dir, now: { start.addingTimeInterval(24 * 3600) })
        return (store, try #require(UUID(uuidString: "5E0F1C2A-7B11-4D0E-9A53-1C6D2E8F0A01")),
                try #require(UUID(uuidString: "5E0F1C2A-7B11-4D0E-9A53-1C6D2E8F0A02")), store.notebooks.map(\.id))
    }

    @Test func subjectsThatWereInTheIndexAreMovedToTheirFileAndBuild020CannotDropThem() throws {
        let (store, maths, economics, ids) = try withSubjects()
        #expect(store.lastError == nil)
        #expect(store.subjects.map(\.id) == [maths, economics])
        #expect(store.subjects.map(\.name) == ["מתמטיקה", "כלכלה"])
        #expect(store.subjects.map(\.colour) == ["blue", nil])
        #expect(store.subjects[0].created == ISO8601DateFormatter().date(from: "2026-12-08T07:00:00Z"))
        #expect(store.notebooks.map(\.title) == ["סטטיסטיקה א", "טיוטה", "מאקרו"])
        #expect(store.notebooks[0].subject == maths && store.notebooks[1].subject == nil)
        // Opening moved them: all of it is in the file, the notebook under a subject that is
        // gone too, and the index holds the notebooks and nothing of subjects.
        #expect(try text(subjectsURL) == Self.subjectsFileV1)
        #expect(try text(indexURL) == plainIndex)
        #expect(try names() == ["notebooks.earlier.json", "notebooks.json", "subjects.json"])
        // A change and its opposite write the same text back.
        store.setSubject(economics, notebooks: [ids[1]])
        store.setSubject(nil, notebooks: [ids[1]])
        #expect(try text(subjectsURL) == Self.subjectsFileV1)
        #expect(try text(indexURL) == plainIndex)

        // Build 0.2.0 reads the index: every notebook and page, in its own shape. The schema is still 2.
        let old = try Build020.read(dir)
        #expect(old.schemaVersion == 2)
        #expect(old.notebooks.map(\.id) == ids)
        #expect(old.notebooks.map(\.title) == ["סטטיסטיקה א", "טיוטה", "מאקרו"])
        #expect(old.notebooks[0].pages == [Build020.Page(id: store.notebooks[0].pages[0].id, paper: .grid, paperColor: .dark, revision: 3)])

        // When that build writes the index, every subject and every notebook's subject is still there.
        try Build020.rewrite(dir)
        let back = NotebookStore(directory: dir, now: { start.addingTimeInterval(24 * 3600) })
        #expect(back.lastError == nil)
        #expect(back.subjects == store.subjects)
        #expect(back.notebooks.map(\.id) == ids)
        #expect(back.notebooks.map(\.subject) == store.notebooks.map(\.subject))
        #expect(back.notebooks.map(\.pages) == store.notebooks.map(\.pages))
        #expect(try text(subjectsURL) == Self.subjectsFileV1)
    }

    /// The move is not done until the file is written. Until then the index keeps what was in
    /// it, through every write of the index, so that the next start can move it.
    @Test func subjectsStayInTheIndexUntilTheirFileIsWritten() throws {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(Self.indexWithSubjects.utf8).write(to: indexURL)
        // A file of subjects that cannot be read, and that cannot be set aside: its place is taken.
        let clock = start.addingTimeInterval(24 * 3600)
        let taken = dir.appending(path: "subjects.json.corrupt-\(Int(clock.timeIntervalSince1970))")
        try Data(count: 64).write(to: subjectsURL)
        try Data("in the way".utf8).write(to: taken)

        let store = NotebookStore(directory: dir, now: { clock })
        #expect(store.lastError != nil)
        try #require(store.subjects.map(\.name) == ["מתמטיקה", "כלכלה"]) // from the index, as before
        #expect(try Data(contentsOf: subjectsURL) == Data(count: 64)) // not written over
        // The index is written, with a change to a notebook and one to a subject: it still holds them.
        store.setPinned(true, notebook: store.notebooks[0].id)
        store.renameSubject(store.subjects[1].id, to: "מאקרו")
        store.setPinned(false, notebook: store.notebooks[0].id)
        #expect(try text(indexURL) == Self.indexWithSubjects.replacingOccurrences(of: "כלכלה", with: "מאקרו"))

        // The way is clear at the next start: now they are moved.
        try fm.removeItem(at: taken)
        let next = NotebookStore(directory: dir, now: { clock })
        #expect(next.lastError != nil) // the file that cannot be read is still there to be told of
        #expect(next.subjects.map(\.name) == ["מתמטיקה", "מאקרו"])
        #expect(next.notebooks.map(\.subject) == store.notebooks.map(\.subject))
        #expect(try text(subjectsURL) == Self.subjectsFileV1.replacingOccurrences(of: "כלכלה", with: "מאקרו"))
        #expect(try text(indexURL) == plainIndex)
        #expect(try Data(contentsOf: taken) == Data(count: 64)) // what could not be read, kept
    }

    @Test func aNotebookUnderASubjectThatIsGoneIsUnderNone() throws {
        let (store, maths, economics, ids) = try withSubjects()
        let dangling = try #require(store.notebook(ids[2]))
        #expect(dangling.subject != nil)
        #expect(Library.subject(of: dangling, in: store.subjects) == nil)
        #expect(Library.subject(of: store.notebooks[0], in: store.subjects)?.name == "מתמטיקה")
        // It is shown with the notebooks that have no subject, and counted there.
        #expect(Library.notebooks(store.notebooks, on: .noSubject, subjects: store.subjects).map(\.id) == [ids[1], ids[2]])
        #expect(Library.notebooks(store.notebooks, on: .subject(maths), subjects: store.subjects).map(\.id) == [ids[0]])
        #expect(Library.sidebar(store.notebooks, subjects: store.subjects).map(\.label) == ["הכול · 3", "מתמטיקה · 1", "כלכלה · 0", "ללא נושא · 2"])
        // It is kept as it is, here and in the file; another change leaves it so; and it can be put under a subject.
        #expect(try text(subjectsURL).contains("DEADBEEF-0000-4000-8000-000000000000"))
        store.setPinned(true, notebook: ids[0])
        store.renameSubject(maths, to: "מתמטיקה ב")
        #expect(store.notebook(ids[2])?.subject == dangling.subject)
        #expect(NotebookStore(directory: dir).notebook(ids[2])?.subject == dangling.subject)
        store.setSubject(economics, notebooks: [ids[2]])
        #expect(Library.notebooks(store.notebooks, on: .subject(economics), subjects: store.subjects).map(\.id) == [ids[2]])
        #expect(store.lastError == nil)
    }

    // MARK: The side bar and the shelf

    /// Notebooks with these titles, each changed a minute after the one before.
    private func notebooks(_ titles: [String]) -> [Notebook] {
        titles.enumerated().map { i, title in
            Notebook(id: UUID(), title: title, created: start, modified: start.addingTimeInterval(60 * Double(i)), pages: [])
        }
    }

    @Test func theSideBarCountsWhatIsNotInTheTrash() {
        let (maths, economics, empty) = (Subject(id: UUID(), name: "מתמטיקה", colour: "blue", created: start),
                                         Subject(id: UUID(), name: "כלכלה", colour: nil, created: start),
                                         Subject(id: UUID(), name: "פיזיקה", colour: "red", created: start))
        var list = notebooks(["סטטיסטיקה א", "הסתברות", "מאקרו", "טיוטה", "אלגברה"])
        // No subjects: one line, and no "without a subject".
        #expect(Library.sidebar(list, subjects: []).map(\.label) == ["הכול · 5"])
        #expect(Library.sidebar([], subjects: []).map(\.label) == ["הכול · 0"])

        (list[0].subject, list[1].subject, list[4].subject, list[2].subject) = (maths.id, maths.id, maths.id, economics.id)
        let subjects = [economics, maths, empty] // the student's order, not the alphabet's
        var rows = Library.sidebar(list, subjects: subjects)
        #expect(rows.map(\.label) == ["הכול · 5", "כלכלה · 1", "מתמטיקה · 3", "פיזיקה · 0", "ללא נושא · 1"])
        #expect(rows.map(\.shelf) == [.all, .subject(economics.id), .subject(maths.id), .subject(empty.id), .noSubject])
        #expect(rows.map(\.colour) == [nil, nil, "blue", "red", nil])
        #expect(Set(rows.map(\.id)).count == 5)

        // A notebook in the trash is counted nowhere.
        list[1].deletedAt = start
        list[3].deletedAt = start
        rows = Library.sidebar(list, subjects: subjects)
        // Every notebook that is left has a subject: there is no line for those without.
        #expect(rows.map(\.label) == ["הכול · 3", "כלכלה · 1", "מתמטיקה · 2", "פיזיקה · 0"])
        #expect(Library.notebooks(list, on: .all, subjects: subjects).map(\.title) == ["סטטיסטיקה א", "מאקרו", "אלגברה"])
        #expect(Library.notebooks(list, on: .subject(maths.id), subjects: subjects).map(\.title) == ["סטטיסטיקה א", "אלגברה"])
        #expect(Library.notebooks(list, on: .noSubject, subjects: subjects).isEmpty)
        #expect(Library.notebooks(list, on: .subject(UUID()), subjects: subjects).isEmpty)
    }

    @Test func searchOrderAndPinsWorkInsideASubjectAndAcrossAll() {
        let (maths, economics) = (Subject(id: UUID(), name: "מתמטיקה", colour: nil, created: start), Subject(id: UUID(), name: "כלכלה", colour: nil, created: start))
        var list = notebooks(["סטטיסטיקה א", "הסתברות", "מאקרו", "טיוטה", "אלגברה", "סטטיסטיקה ב"])
        for i in [0, 1, 4, 5] { list[i].subject = maths.id }
        list[2].subject = economics.id
        list[1].pinned = true
        list[5].deletedAt = start
        let subjects = [maths, economics]

        // Inside a subject: its notebooks only, pinned first, then by the order chosen.
        #expect(Library.shown(list, on: .subject(maths.id), subjects: subjects).map(\.title) == ["הסתברות", "אלגברה", "סטטיסטיקה א"])
        #expect(Library.shown(list, on: .subject(maths.id), subjects: subjects, sort: .name).map(\.title) == ["הסתברות", "אלגברה", "סטטיסטיקה א"])
        #expect(Library.shown(list, on: .subject(maths.id), subjects: subjects, query: "סטט").map(\.title) == ["סטטיסטיקה א"])
        #expect(Library.shown(list, on: .subject(economics.id), subjects: subjects, query: "סטט").isEmpty)
        #expect(Library.shown(list, on: .noSubject, subjects: subjects).map(\.title) == ["טיוטה"])
        // Across all: every notebook that is not in the trash.
        #expect(Library.shown(list, on: .all, subjects: subjects, sort: .name).map(\.title) == ["הסתברות", "אלגברה", "טיוטה", "מאקרו", "סטטיסטיקה א"])
        #expect(Library.shown(list, query: "סטטיסטיקה").map(\.title) == ["סטטיסטיקה א"])
        #expect(Library.shown(list).map(\.title) == ["הסתברות", "אלגברה", "טיוטה", "מאקרו", "סטטיסטיקה א"])
    }
}
