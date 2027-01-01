import Foundation
import Testing
import UniformTypeIdentifiers
@testable import SederNotebook

/// A folder the student brings in: every file of a kind the app reads is found once, whatever
/// lies beside it, and its notebook ends up in a subject for each folder it was in.
@MainActor
struct FolderTests {
    let dir = tempDirectory()

    private func write(_ path: String) throws {
        let url = dir.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url)
    }

    @Test func findsTheFilesOfEveryFolderByName() async throws {
        for path in ["מיקרו/2 היצע.pdf", "מיקרו/10 שיווי משקל.pdf", "מיקרו/תרגולים/1.PDF", "מיקרו/תרגולים/פתרונות/1.pdf",
                     "מיקרו/סרטון.mp4", "מיקרו/.DS_Store", "מיקרו/חבילה.app/בפנים.pdf"] { try write(path) }
        let folder = dir.appending(path: "מיקרו")
        // A link back to the folder it is in would go round for ever.
        try FileManager.default.createSymbolicLink(at: folder.appending(path: "שוב"), withDestinationURL: folder)

        let found = await FolderFile.all(in: folder, of: [.pdf])
        #expect(found.files.map(\.url.lastPathComponent) == ["2 היצע.pdf", "10 שיווי משקל.pdf", "1.PDF", "1.pdf"])
        #expect(found.files.map(\.folders) == [["מיקרו"], ["מיקרו"], ["מיקרו", "תרגולים"], ["מיקרו", "תרגולים", "פתרונות"]])
        #expect(found.left.map(\.url.lastPathComponent).sorted() == ["חבילה.app", "סרטון.mp4"] && found.left.allSatisfy { $0.why == .notTaken })

        let few = await FolderFile.all(in: folder, of: [.pdf], most: 3)
        #expect(few.files.count == 3 && few.left.filter { $0.why == .notTaken }.count == 2 && few.left.filter { $0.why == .tooMany }.map(\.url.lastPathComponent) == ["1.pdf"])
        #expect(FolderFile.isFolder(folder) && !FolderFile.isFolder(folder.appending(path: "2 היצע.pdf")))
    }

    @Test func eachFolderIsASubjectInTheOneBeforeIt() throws {
        let store = NotebookStore(directory: dir)
        let term = store.createSubject(name: "סמסטר א")
        let there = store.createSubject(name: "מיקרו", in: term.id)
        let (lecture, exercise, deep) = (store.create(title: "הרצאה"), store.create(title: "תרגול"), store.create(title: "עמוק"))
        store.setSubject(term.id, notebooks: [lecture.id, exercise.id])

        store.goInside(["מיקרו"], notebook: lecture.id)
        store.goInside(["מיקרו", "תרגולים"], notebook: exercise.id)
        #expect(store.notebook(lecture.id)?.subject == there.id) // the one that was there, not another of its name
        #expect(store.chain(to: store.notebook(exercise.id)?.subject).map(\.name) == ["סמסטר א", "מיקרו", "תרגולים"])

        // Deeper than subjects go: it stays in the innermost.
        store.goInside((1...9).map { "\($0)" }, notebook: deep.id)
        #expect(store.chain(to: store.notebook(deep.id)?.subject).map(\.name) == (1...Library.levels).map { "\($0)" })
        store.goInside([], notebook: deep.id)
        #expect(store.chain(to: store.notebook(deep.id)?.subject).count == Library.levels)
    }
}
