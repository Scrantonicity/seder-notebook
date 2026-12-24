import Foundation
import Testing
@testable import SederNotebook

/// Subjects inside subjects: how they are read, moved and deleted, and what an earlier build left.
@MainActor struct SubjectTreeTests {
    private func names(_ store: NotebookStore, closed: Set<UUID> = []) -> [String] {
        Library.tree(store.subjects, closed: closed).map { String(repeating: "-", count: $0.level) + $0.subject.name }
    }

    @Test func subjectsGoInsideSubjectsSixDeepAndNeverIntoThemselves() throws {
        // A file keeps a moment to the second.
        let directory = tempDirectory(), store = NotebookStore(directory: directory, now: { Date(timeIntervalSince1970: 1_800_000_000) })
        let a = store.createSubject(name: "א"), b = store.createSubject(name: "ב"), c = store.createSubject(name: "ג", in: a.id)
        #expect(names(store) == ["א", "-ג", "ב"])
        store.moveSubject(b.id, into: c.id)
        #expect(names(store) == ["א", "-ג", "--ב"])
        store.moveSubject(a.id, into: b.id) // a ring
        #expect(names(store) == ["א", "-ג", "--ב"])
        #expect(names(store, closed: [c.id]) == ["א", "-ג"])
        var deepest = b.id
        for name in ["4", "5", "6"] { deepest = store.createSubject(name: name, in: deepest).id }
        #expect(store.chain(to: deepest).count == 6)
        #expect(store.createSubject(name: "7", in: deepest).parent == nil) // too deep: it stands by itself
        let other = store.createSubject(name: "אחר")
        store.moveSubject(other.id, into: deepest)
        #expect(store.chain(to: other.id).count == 1)
        store.moveSubject(c.id, into: other.id)
        #expect(store.chain(to: deepest).map(\.name) == ["אחר", "ג", "ב", "4", "5", "6"])
        #expect(Library.paths(store.subjects)[b.id] == "אחר › ג › ב")
        #expect(NotebookStore(directory: directory).subjects == store.subjects)
    }

    @Test func draggingInTheListKeepsASubjectInItsPlaceOrPutsItWhereItLands() {
        let store = NotebookStore(directory: tempDirectory())
        let a = store.createSubject(name: "א"), b = store.createSubject(name: "ב")
        _ = store.createSubject(name: "1", in: a.id)
        _ = store.createSubject(name: "2", in: a.id)
        func drag(_ from: Int, _ to: Int) { store.moveSubject(fromOffsets: [from], toOffset: to, among: Library.tree(store.subjects).map(\.subject)) }
        #expect(names(store) == ["א", "-1", "-2", "ב"])
        drag(1, 3) // to the end of its own
        #expect(names(store) == ["א", "-2", "-1", "ב"])
        drag(3, 2) // from outside, between the two
        #expect(names(store) == ["א", "-2", "-ב", "-1"])
        drag(2, 0) // out, before everything
        #expect(names(store) == ["ב", "א", "-2", "-1"])
        drag(1, 0) // with what is in it
        #expect(names(store) == ["א", "-2", "-1", "ב"])
        store.sortSubjects()
        #expect(names(store) == ["א", "-1", "-2", "ב"])
        #expect(store.subjects.first { $0.id == b.id }?.parent == nil)
    }

    @Test func deletingASubjectLeavesWhatIsInItOrSendsItsNotebooksToTheTrash() {
        let store = NotebookStore(directory: tempDirectory())
        let a = store.createSubject(name: "א"), b = store.createSubject(name: "ב", in: a.id), c = store.createSubject(name: "ג", in: b.id)
        let one = store.create(title: "1"), two = store.create(title: "2"), out = store.create(title: "3")
        store.setSubject(b.id, notebooks: [one.id])
        store.setSubject(c.id, notebooks: [two.id])
        #expect(Library.shown(store.notebooks, on: .subject(a.id), subjects: store.subjects).isEmpty) // its own only
        #expect(Set(Library.shown(store.notebooks, on: .subject(a.id), subjects: store.subjects, query: "ב").map(\.id)) == [one.id, two.id])
        store.deleteSubject(b.id)
        #expect(names(store) == ["א", "-ג"])
        #expect(store.notebook(one.id)?.subject == a.id)
        store.deleteSubject(a.id, withNotebooks: true)
        #expect(store.subjects.isEmpty)
        #expect(store.liveNotebooks.map(\.id) == [out.id])
        #expect(store.trashItems.count == 2)
    }

    @Test func aFileOfSubjectsFromAnEarlierBuildStandsAsItWas() throws {
        let old = Data(#"{"id":"4F3B1D52-7C2A-4B53-9C41-0B2B8F6E1D10","name":"חדו״א","colour":"blue","created":"2026-10-01T08:00:00Z"}"#.utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let subject = try decoder.decode(Subject.self, from: old)
        #expect((subject.parent, subject.shade, subject.emoji) == (nil, nil, nil))
        #expect(Library.tree([subject]).map(\.level) == [0])
        // A place that is gone, and a ring: every subject is still listed.
        var a = subject, b = Subject(id: UUID(), name: "ב", colour: nil, created: .now)
        a.parent = UUID()
        #expect(Library.tree([a, b]).count == 2)
        (a.parent, b.parent) = (b.id, a.id)
        #expect(Library.tree([a, b]).count == 2)
        #expect(Library.inside(a.id, [a, b]).count == 2)
    }

    @Test func seventyShadesEachWithAName() {
        #expect(Shade.all.count == 70)
        #expect(Set(Shade.all.map(Shade.title)).count == 70)
        // The lively ones come after them, so that a number on disk stays the colour it was.
        #expect(Shade.vivid == 70..<79)
        #expect(Set((Array(Shade.all) + Array(Shade.vivid)).map(Shade.title)).count == 79)
        #expect(Shade.vivid.compactMap(Shade.stored).filter(Subject.palette.contains).count == 9)
        #expect(Shade.patches.count == 27 && Set(Shade.patches).count == 27 && Shade.patches.allSatisfy(Shade.has))
        #expect(!Shade.has(79) && !Shade.has(-1))
        // A new subject is offered a lively one of the colour that comes next.
        for colour in SubjectColour.allCases { #expect(Shade.vivid.contains { Shade.stored($0) == colour.stored }) }
        #expect(Shade.all.compactMap(Shade.stored).allSatisfy(Subject.palette.contains))
    }
}
