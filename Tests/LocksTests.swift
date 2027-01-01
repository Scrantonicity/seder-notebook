import Foundation
import PencilKit
import Testing
@testable import SederNotebook

struct LocksTests {
    private let directory = tempDirectory()
    private func locks(_ now: @escaping () -> Date = Date.init) -> Locks { Locks(directory: directory, now: now, rounds: 10) }

    init() throws { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }

    @Test func thePasswordIsKeptNowhereAndKnownInTheNextRun() throws {
        let locks = locks(), notebook = UUID()
        try locks.setPassword("כחול 12", hint: "צבע", face: false)
        try locks.lock(notebooks: [notebook])
        let text = String(decoding: try Data(contentsOf: directory.appending(path: "locks.json")), as: UTF8.self)
        #expect(!text.contains("כחול 12"))
        let next = self.locks()
        #expect(next.isOn(notebook) && next.kept?.hint == "צבע" && next.kept?.face == false)
        #expect(next.check("כחול 12") && !next.check("כחול 13"))
    }

    @Test func wrongPasswordsTakeLongerEachTimeAndTheRightOneEndsIt() throws {
        var time = Date(timeIntervalSince1970: 1_000_000)
        let locks = locks { time }
        try locks.setPassword("א", hint: "", face: false)
        for _ in 1..<Locks.free { #expect(!locks.check("ב")) }
        #expect(locks.wait == nil)
        #expect(!locks.check("ב"))
        #expect(locks.wait == 30)
        #expect(!locks.check("א")) // not even the right one, until then
        #expect(self.locks { time }.wait == 30) // and not by opening the app again
        time += 31
        #expect(!locks.check("ב"))
        #expect(locks.wait == 60)
        time += 61
        #expect(locks.check("א") && locks.wait == nil)
    }

    @Test func aNotebookIsBehindItsOwnLockAndThoseOfTheSubjectsItIsIn() throws {
        let store = NotebookStore(directory: directory)
        let outer = store.createSubject(name: "לימודים"), notebook = store.create(title: "הרצאה"), other = store.create(title: "אחרת")
        store.setSubject(outer.id, notebooks: [notebook.id])
        #expect(!store.isLocked(notebook.id))
        try store.locks.setPassword("א", hint: "", face: false)
        try store.locks.lock(notebooks: [notebook.id], subjects: [outer.id])
        #expect(store.isLocked(notebook.id) && !store.isLocked(other.id))
        let locks = store.closed(notebooks: [notebook.id])
        #expect(Set(locks) == [notebook.id, outer.id])
        store.locks.open([outer.id])
        #expect(store.isLocked(notebook.id))
        store.locks.open(locks)
        #expect(!store.isLocked(notebook.id))
        store.locks.closeAll(except: [notebook.id])
        #expect(store.closed(notebooks: [notebook.id]) == [outer.id])
    }

    @Test func aCopyOfALockedNotebookIsLocked() throws {
        let store = NotebookStore(directory: directory), notebook = store.create(title: "הרצאה")
        try store.locks.setPassword("א", hint: "", face: false)
        try store.locks.lock(notebooks: [notebook.id])
        #expect(store.isLocked(try #require(store.duplicateNotebook(notebook.id))))
    }

    /// Neither a lock nor a file of locks that is broken touches what was written.
    @Test func whatWasWrittenStaysWhateverHappensToTheLocks() throws {
        let store = NotebookStore(directory: directory), notebook = store.create(title: "הרצאה"), page = notebook.livePages[0].id
        store.save(testInk(at: 40, to: 200), notebook: notebook.id, page: page)
        try store.locks.setPassword("א", hint: "", face: false)
        try store.locks.lock(notebooks: [notebook.id])
        #expect(NotebookStore(directory: directory).isLocked(notebook.id))
        try Data("broken".utf8).write(to: directory.appending(path: "locks.json"))
        let next = NotebookStore(directory: directory)
        #expect(!next.isLocked(notebook.id) && next.lastError != nil)
        #expect(!next.drawing(notebook: notebook.id, page: page).strokes.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)).contains { $0.hasPrefix("locks.json.corrupt-") })
    }

    /// Locked stays locked: while the file does not open everything is, no password is taken for the right
    /// one and none is set or removed. Then it is as it was.
    @Test func locksThatDoNotOpenLeaveEverythingLockedUntilTheyDo() async throws {
        let store = NotebookStore(directory: directory), notebook = store.create(title: "יומן"), other = store.create(title: "הרצאה")
        try locks().setPassword("א", hint: "רמז", face: false)
        try locks().lock(notebooks: [notebook.id])
        let file = directory.appending(path: "locks.json"), held = try Data(contentsOf: file)
        try doesNotOpen(file)
        let next = NotebookStore(directory: directory, retryEvery: .milliseconds(20))
        #expect(next.isLocked(notebook.id) && next.isLocked(other.id) && next.lastError != nil)
        #expect(next.locks.hasPassword && !next.locks.check("א") && !next.locks.check(""))
        #expect(throws: ListNotOpened.self) { try next.locks.unlock(notebook.id) }
        #expect(throws: ListNotOpened.self) { try next.locks.lock(notebooks: [other.id]) }
        #expect(throws: ListNotOpened.self) { try next.locks.remove() }
        try opensAgain(file)
        try await until { !next.locks.isUnopened }
        #expect(try Data(contentsOf: file) == held)
        #expect(next.isLocked(notebook.id) && !next.isLocked(other.id) && next.locks.check("א"))
    }

    /// Whoever knows the iPad's passcode is not kept out by a file that never opens: another password is
    /// set, and that file is kept aside.
    @Test func aNewPasswordIsTheWayInWhenTheLocksNeverOpen() throws {
        let locks = locks(), notebook = UUID(), file = directory.appending(path: "locks.json")
        try locks.setPassword("א", hint: "", face: false)
        try locks.lock(notebooks: [notebook])
        try doesNotOpen(file)
        let next = self.locks()
        try next.setPassword("ב", hint: "", face: false)
        #expect(!next.isUnopened && !next.isOn(notebook) && next.check("ב"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false)).contains { $0.hasPrefix("locks.json.corrupt-") })
    }
}
