import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// Copies of the notebooks outside the app, and the way back.
struct CopiesTests {
    private let place = tempDirectory()
    private var target: URL { place.appending(path: "copy", directoryHint: .isDirectory) }

    /// A notebook with ink, text, a picture, a recording, a subject inside a subject and a mark.
    private func full(_ store: NotebookStore) throws -> Notebook {
        let notebook = store.create(title: "הרצאה 3/4: מבוא"), page = try #require(notebook.livePages.first).id
        store.save(testInk(at: 40, to: 200), notebook: notebook.id, page: page)
        let media = store.mediaFolder(notebook.id), audio = store.audioFolder(notebook.id)
        for folder in [media, audio] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        try Data("picture".utf8).write(to: media.appending(path: "a.jpg"))
        try Data("sound".utf8).write(to: audio.appending(path: "b.aac"))
        try Data("[]".utf8).write(to: audio.appending(path: "recordings.json"))
        store.save([PageElement(frame: CGRect(x: 10, y: 10, width: 90, height: 40), kind: .text(TextBody(string: "שלום"))),
                    PageElement(frame: CGRect(x: 10, y: 90, width: 90, height: 40), kind: .picture(PictureBody(file: "a.jpg")))],
                   notebook: notebook.id, page: page)
        store.setSubject(store.createSubject(name: "סטטיסטיקה").id, notebooks: [notebook.id])
        store.setBookmark(true, page: page, in: notebook.id)
        return try #require(store.notebook(notebook.id))
    }

    /// Every file of a notebook, by its path, but for what a copy leaves behind.
    private func files(_ folder: URL) -> [String: Data] {
        var files: [String: Data] = [:]
        for case let path as String in FileManager.default.enumerator(atPath: folder.path(percentEncoded: false)) ?? .init()
        where path != CopyRecord.file && !path.hasPrefix("thumbs") && !path.hasPrefix("history") {
            files[path] = try? Data(contentsOf: folder.appending(path: path))
        }
        return files
    }

    private func copy(_ notebook: Notebook, of store: NotebookStore, with copier: Copier) async throws -> Int {
        try await copier.copy(notebook, under: store.chain(to: notebook.subject), from: store.folder(notebook.id), to: target)
    }

    @Test func aCopyIsOfferedOnceThereIsSomethingToLose() throws {
        let store = NotebookStore(directory: place.appending(path: "a"))
        var notebook = store.create(title: "הרצאה 1")
        #expect(!BackupLine.isDue([]) && !BackupLine.isDue(store.liveNotebooks))
        store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id)
        store.addPage(to: notebook.id)
        #expect(BackupLine.isDue(store.liveNotebooks))
        // The page the app made for trying the pen is nothing to lose.
        notebook = try #require(store.notebook(notebook.id))
        notebook.isSample = true
        #expect(!BackupLine.isDue([notebook]))
    }

    @Test func aCopyComesBackWholeOnAnotherIPad() async throws {
        let store = NotebookStore(directory: tempDirectory()), copier = Copier()
        let notebook = try full(store)
        _ = try await copy(notebook, of: store, with: copier)

        let other = NotebookStore(directory: tempDirectory())
        let found = try await copier.find(in: place) // the folder over the copy will do
        #expect(found.map(\.id) == [notebook.id])
        #expect(other.standing(of: found[0].record) == .absent)
        #expect(try await other.bringBack(found[0], with: copier) == notebook.id)
        #expect(!files(store.folder(notebook.id)).isEmpty)
        #expect(files(other.folder(notebook.id)) == files(store.folder(notebook.id)))
        #expect(other.notebook(notebook.id)?.pages == notebook.pages)
        #expect(other.notebook(notebook.id)?.subject == notebook.subject)
        #expect(other.subjects.map(\.name) == ["סטטיסטיקה"])
        // And after the app is opened again.
        #expect(NotebookStore(directory: other.directory).notebook(notebook.id)?.pages == notebook.pages)
    }

    @Test func onlyWhatChangedIsCopiedAgain() async throws {
        let store = NotebookStore(directory: tempDirectory()), copier = Copier()
        let notebook = try full(store), page = notebook.livePages[0].id
        #expect(try await copy(notebook, of: store, with: copier) > 3)
        #expect(try await copy(notebook, of: store, with: copier) == 0)
        store.save(testInk(at: 40, to: 500), notebook: notebook.id, page: page)
        var renamed = try #require(store.notebook(notebook.id))
        renamed.title = "שם אחר"
        store.update(renamed)
        let now = try #require(store.notebook(notebook.id))
        #expect(try await copy(now, of: store, with: copier) == 1)
        let there = try FileManager.default.contentsOfDirectory(atPath: target.path(percentEncoded: false))
        #expect(there.count == 1 && there[0].hasPrefix("שם אחר"))
    }

    @Test func bringingBackNeverWritesOverWhatIsHere() async throws {
        let store = NotebookStore(directory: tempDirectory()), copier = Copier()
        let notebook = try full(store), page = notebook.livePages[0].id
        _ = try await copy(notebook, of: store, with: copier)
        let found = try await copier.find(in: target)[0]
        #expect(store.standing(of: found.record) == .same)

        store.save(testInk(at: 40, to: 500), notebook: notebook.id, page: page)
        #expect(store.standing(of: found.record) == .different)
        let before = files(store.folder(notebook.id))
        let back = try await store.bringBack(found, with: copier)
        #expect(back != notebook.id)
        #expect(files(store.folder(notebook.id)) == before)
        let brought = try #require(store.notebook(back))
        #expect(brought.livePages[0].id != page && brought.livePages.count == notebook.livePages.count)
        #expect(brought.livePages[0].isBookmarked && brought.subject == notebook.subject)
        #expect(store.elements(notebook: back, page: brought.livePages[0].id).count == 2)
        #expect(!store.drawing(notebook: back, page: brought.livePages[0].id).strokes.isEmpty)
    }

    @Test func aCopyThatIsNotWholeBringsNothing() async throws {
        let store = NotebookStore(directory: tempDirectory()), copier = Copier()
        let notebook = try full(store)
        _ = try await copy(notebook, of: store, with: copier)
        let found = try await copier.find(in: target)[0]
        try FileManager.default.removeItem(at: found.folder.appending(path: "media/a.jpg"))
        let other = NotebookStore(directory: tempDirectory())
        await #expect(throws: CopyError.self) { try await other.bringBack(found, with: copier) }
        #expect(other.notebooks.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: other.folder(notebook.id).path(percentEncoded: false)))
    }

    @Test func aPDFGoesAlongWhenAskedForAndIsMadeAgainOnlyAfterAChange() async throws {
        let name = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = NotebookStore(directory: tempDirectory()), desk = CopyDesk(store: store, defaults: defaults)
        let notebook = try full(store), page = notebook.livePages[0].id
        var made = 0, reads = true
        desk.make = { extra, _ in
            #expect(extra == .pdf)
            made += 1
            guard reads else { return .unread }
            let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
            try Data("pdf \(made)".utf8).write(to: file)
            return .file(file)
        }
        func pdf() async throws -> String? {
            let folder = try await desk.copier.find(in: place)[0].folder
            return (try? Data(contentsOf: folder.appending(path: CopyExtra.pdf.file))).map { String(decoding: $0, as: UTF8.self) }
        }
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        await desk.keep(in: place)
        #expect(made == 0)
        #expect(try await pdf() == nil)
        desk.extras = [.pdf]
        await desk.run()
        await desk.run()
        #expect(made == 1)
        #expect(try await pdf() == "pdf 1")
        store.save(testInk(at: 40, to: 500), notebook: notebook.id, page: page)
        await desk.run()
        #expect(try await pdf() == "pdf 2")
        // A page that does not read: the older PDF stays, everything else is copied, and it is said.
        reads = false
        store.save(testInk(at: 40, to: 600), notebook: notebook.id, page: page)
        await desk.run()
        #expect(try await pdf() == "pdf 2")
        #expect(desk.failure?.contains(notebook.title) == true && desk.last != nil)
        // The PDF is no part of what comes back.
        let other = NotebookStore(directory: tempDirectory())
        try await other.bringBack(try await desk.copier.find(in: place)[0], with: desk.copier)
        #expect(files(other.folder(notebook.id)) == files(store.folder(notebook.id)))
    }

    /// What an open notebook has not saved yet is in the copy, the automatic one and the one that is asked for.
    @Test func theLastStrokesAreInTheCopy() async throws {
        let name = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = NotebookStore(directory: tempDirectory()), desk = CopyDesk(store: store, defaults: defaults)
        let notebook = try full(store), page = notebook.livePages[0].id
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        var to: CGFloat = 500
        desk.takeOut.settle = {
            to += 10
            store.save(testInk(at: 40, to: to), notebook: notebook.id, page: page)
        }
        await desk.keep(in: place)
        let kept = try #require(try await desk.copier.find(in: place).first)
        #expect(kept.record.notebook.livePages[0].revision == store.notebook(notebook.id)?.livePages[0].revision)
        let folder = place.appending(path: try await desk.copyNow(to: place), directoryHint: .isDirectory)
        let now = try #require(try await desk.copier.find(in: folder).first)
        #expect(now.record.notebook.livePages[0].revision == store.notebook(notebook.id)?.livePages[0].revision)
        #expect(now.record.notebook.livePages[0].revision > kept.record.notebook.livePages[0].revision)
    }

    /// A new place waits for the password only when locked notebooks would go there, and it is asked for each time.
    @Test func aPlaceForLockedNotebooksWaitsForThePassword() throws {
        let name = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = NotebookStore(directory: tempDirectory()), desk = CopyDesk(store: store, defaults: defaults)
        desk.takesLocked = true
        #expect(!desk.asksFirst) // no password, and nothing is locked
        try store.locks.setPassword("א", hint: "", face: false)
        let notebook = store.create(title: "יומן")
        try store.locks.lock(notebooks: [notebook.id])
        #expect(desk.asksFirst)
        store.locks.open([notebook.id])
        #expect(desk.asksFirst) // one that is open on the screen is still not open in a folder
        desk.takesLocked = false
        #expect(!desk.asksFirst && desk.going(locked: false).isEmpty)
    }

    @Test func theTextAndTheRecordingsGoAlongWhereThereAreAny() async throws {
        let name = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = NotebookStore(directory: tempDirectory()), desk = CopyDesk(store: store, defaults: defaults)
        let notebook = try full(store)
        var made: [CopyExtra: Int] = [:]
        desk.make = { extra, _ in
            made[extra, default: 0] += 1
            guard extra == .sound else { return .nothing }
            let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).zip")
            try Data("sound".utf8).write(to: file)
            return .file(file)
        }
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        desk.extras = [.text, .sound]
        await desk.keep(in: place)
        let folder = try await desk.copier.find(in: place)[0].folder
        func has(_ extra: CopyExtra) -> Bool { FileManager.default.fileExists(atPath: folder.appending(path: extra.file).path(percentEncoded: false)) }
        #expect(!has(.pdf) && !has(.text) && has(.sound))
        #expect(desk.failure == nil && made == [.text: 1, .sound: 1])
        // The recordings are made again when their list changes, not when the ink does.
        store.save(testInk(at: 40, to: 500), notebook: notebook.id, page: notebook.livePages[0].id)
        await desk.run()
        #expect(made == [.text: 2, .sound: 1])
        // And the next run of the app remembers what was asked for.
        #expect(CopyDesk(store: store, defaults: defaults).extras == [.text, .sound])
    }

    @Test func aSubjectThatIsLeftOutIsNotCopiedAndNeitherIsWhatIsInsideIt() async throws {
        let name = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = NotebookStore(directory: tempDirectory()), desk = CopyDesk(store: store, defaults: defaults)
        let notebook = try full(store), above = try #require(notebook.subject)
        let inner = store.createSubject(name: "תרגולים", in: above), inside = store.create(title: "תרגיל 1"), alone = store.create(title: "בלי נושא")
        store.setSubject(inner.id, notebooks: [inside.id])
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        func copied() async throws -> Set<UUID> { Set(try await desk.copier.find(in: place).map(\.record.notebook.id)) }

        desk.leaving = [above]
        await desk.keep(in: place)
        #expect(!desk.keeps(inner.id) && desk.keeps(nil))
        #expect(try await copied() == [alone.id])
        // The next run of the app remembers it.
        #expect(CopyDesk(store: store, defaults: defaults).leaving == [above])

        desk.leaving = [inner.id]
        await desk.run()
        #expect(try await copied() == [alone.id, notebook.id])
        // Left out later on, it stays in the copy as it was.
        desk.leaving = [above, inner.id]
        await desk.run()
        #expect(try await copied() == [alone.id, notebook.id])
    }

    @Test func nothingIsCopiedUntilAFolderIsChosen() async throws {
        let name = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = NotebookStore(directory: tempDirectory()), desk = CopyDesk(store: store, defaults: defaults)
        let notebook = try full(store)
        await desk.run()
        #expect(desk.last == nil && desk.place == nil && desk.brief == "כבוי")

        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        await desk.keep(in: place)
        #expect(desk.failure == nil && desk.last != nil)
        #expect(try await desk.copier.find(in: place).map(\.id) == [notebook.id])
        // The next run of the app knows the folder, and says so when it is gone.
        try FileManager.default.removeItem(at: place)
        let next = CopyDesk(store: store, defaults: defaults)
        await next.run()
        #expect(next.place == place.lastPathComponent && next.failure != nil && next.last == desk.last)
        #expect(next.brief == "לא הושלם")
    }

    @Test func theCircleOfACopyFillsOnceAlsoWithPDFs() {
        typealias Progress = CopyDesk.Progress
        #expect([0, 1, 2].map { Progress(done: $0, of: 2).share } == [0, 0.5, 1])
        let copies = [0, 1, 2].map { Progress(done: $0, of: 2, hasPDF: true).share }
        let pages = [0, 1].map { Progress(done: $0, of: 2, making: true, hasPDF: true).share }
        #expect(copies + pages == [0, 0.25, 0.5, 0.5, 0.75])
        #expect(Progress(done: 0, of: 0).share == 0)
    }

    /// One notebook that cannot be copied does not keep the others out, is named, and is tried again.
    @Test func oneNotebookThatCannotBeCopiedDoesNotStopTheOthers() async throws {
        let name = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: name)), fm = FileManager.default
        defer { defaults.removePersistentDomain(forName: name) }
        let store = NotebookStore(directory: tempDirectory()), desk = CopyDesk(store: store, defaults: defaults)
        let bad = store.create(title: "התקולה"), good = store.create(title: "התקינה")
        for notebook in [bad, good] { store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id) }
        let ink = store.pageURL(notebook: bad.id, page: bad.pages[0].id).path(percentEncoded: false)
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: ink)
        try fm.createDirectory(at: place, withIntermediateDirectories: true)
        await desk.keep(in: place)
        #expect(try await desk.copier.find(in: place).map(\.id) == [good.id])
        #expect(desk.failure?.contains("התקולה") == true && desk.failure?.contains("התקינה") == false && desk.last == nil)
        #expect(desk.isBehind())

        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: ink)
        await desk.run()
        #expect(Set(try await desk.copier.find(in: place).map(\.id)) == [good.id, bad.id])
        #expect(desk.failure == nil && !desk.isBehind())
        #expect(desk.cloud == .none) // a folder on the machine is not in iCloud
    }

    @Test func aCopyIsBehindAfterADayThatItMissed() async throws {
        let name = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = NotebookStore(directory: tempDirectory()), desk = CopyDesk(store: store, defaults: defaults)
        let notebook = try full(store), day = 24 * 3600.0
        #expect(!desk.isBehind()) // there is none
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        await desk.keep(in: place)
        // Nothing changed: however long ago it was, everything is in it.
        #expect(!desk.isBehind() && !desk.isBehind(now: .now + 9 * day))
        store.save(testInk(at: 40, to: 300), notebook: notebook.id, page: notebook.livePages[0].id)
        #expect(!desk.isBehind() && desk.isBehind(now: .now + 2 * day))
        // The folder went.
        try FileManager.default.removeItem(at: place)
        await desk.run()
        #expect(desk.failure != nil && desk.isBehind(now: .now + 2 * day))
    }

    @Test func theWayToICloudIsToldAsItIs() {
        let full = CocoaError(.ubiquitousFileNotUploadedDueToQuota)
        #expect(CloudState.of([]) == .none)
        #expect(CloudState.of([(true, nil), (true, nil)]) == .sent)
        #expect(CloudState.of([(true, nil), (false, nil)]) == .waiting(1))
        #expect(CloudState.of([(false, nil), (false, full)]) == .full)
    }

    /// Without a folder being chosen the copy goes to the app's place in iCloud, a folder for each iPad.
    @Test func withNoFolderChosenTheCopyGoesToICloudByItself() async throws {
        let name = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: name)), root = target
        defer { defaults.removePersistentDomain(forName: name) }
        func own(_ mine: String) -> CloudPlace { CloudPlace(mine: mine) { root } }
        let store = NotebookStore(directory: tempDirectory()), desk = CopyDesk(store: store, defaults: defaults, own: own("iPad A"))
        let notebook = try full(store)
        await desk.run()
        #expect(desk.isInCloud && desk.hasCloud && desk.place != nil && desk.last != nil && desk.failure == nil)
        #expect(try await desk.copier.find(in: root.appending(path: "iPad A")).map(\.id) == [notebook.id])

        // A second iPad, new and empty, finds it there, and what it copies lies beside it.
        let second = UUID().uuidString, others = try #require(UserDefaults(suiteName: second))
        defer { others.removePersistentDomain(forName: second) }
        let new = NotebookStore(directory: tempDirectory()), there = CopyDesk(store: new, defaults: others, own: own("iPad B"))
        try await new.bringBack(try #require(try await there.findInCloud().copies.first), with: there.copier)
        #expect(files(new.folder(notebook.id)) == files(store.folder(notebook.id)))
        new.save(testInk(at: 40, to: 900), notebook: notebook.id, page: notebook.livePages[0].id)
        let first = files(root.appending(path: "iPad A"))
        await there.run()
        #expect(files(root.appending(path: "iPad A")) == first)
        #expect(try await there.findInCloud().copies.map(\.folder.path).allSatisfy { $0.contains("iPad B") })
    }

    @Test func aChosenFolderAndAStopComeBeforeICloud() async throws {
        let name = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: name)), root = target, chosen = place.appending(path: "chosen")
        defer { defaults.removePersistentDomain(forName: name) }
        let own = CloudPlace(mine: "iPad") { root }
        func isThere() -> Bool { FileManager.default.fileExists(atPath: root.path(percentEncoded: false)) }
        let store = NotebookStore(directory: tempDirectory()), desk = CopyDesk(store: store, defaults: defaults, own: own)
        _ = try full(store)
        try FileManager.default.createDirectory(at: chosen, withIntermediateDirectories: true)
        await desk.keep(in: chosen)
        await desk.run()
        #expect(!desk.isInCloud && !isThere() && desk.last != nil)
        // Stopped is stopped, also at the next launch.
        desk.stop()
        await desk.run()
        await CopyDesk(store: store, defaults: defaults, own: own).run()
        #expect(desk.place == nil && !isThere())
        await desk.keepInCloud()
        #expect(desk.isInCloud && isThere())
        #expect(CopyDesk(store: store, defaults: defaults, own: own).isInCloud)
    }

    @Test func withoutICloudNothingIsPromisedAndOneThatWentIsSaid() async throws {
        let name = UUID().uuidString, defaults = try #require(UserDefaults(suiteName: name)), root = target
        defer { defaults.removePersistentDomain(forName: name) }
        let store = NotebookStore(directory: tempDirectory())
        _ = try full(store)
        let never = CopyDesk(store: store, defaults: defaults, own: CloudPlace(mine: "iPad") { nil })
        await never.run()
        #expect(never.place == nil && never.failure == nil && !never.hasCloud)
        await #expect(throws: CopyError.self) { try await never.findInCloud() }

        await CopyDesk(store: store, defaults: defaults, own: CloudPlace(mine: "iPad") { root }).run()
        let signedOut = CopyDesk(store: store, defaults: defaults, own: CloudPlace(mine: "iPad") { nil })
        await signedOut.run()
        #expect(signedOut.isInCloud && signedOut.failure != nil && signedOut.brief == "לא הושלם")
    }

    /// On a new iPad the files are there by name only, ".name.icloud", until they are asked for.
    @Test func aCopyThatIsStillInTheCloudIsWaitedFor() async throws {
        let store = NotebookStore(directory: tempDirectory()), copier = Copier(), fm = FileManager.default
        let notebook = try full(store)
        try await copier.copy(notebook, under: [], from: store.folder(notebook.id), to: target)
        let folder = try await copier.find(in: target)[0].folder
        let record = folder.appending(path: CopyRecord.file), away = folder.appending(path: ".\(CopyRecord.file).icloud")
        try fm.moveItem(at: record, to: away)
        await #expect(throws: CopyError.self) { try await copier.find(in: target, patience: .milliseconds(100)) }
        async let found = copier.find(in: target)
        try await Task.sleep(for: .milliseconds(300))
        try fm.moveItem(at: away, to: record)
        #expect(try await found.map(\.id) == [notebook.id])
    }

    @Test func theOfferOfACopyComesBackAfterTwoWeeks() {
        let day = 24 * 3600.0, now = Date.now
        #expect(BackupLine.isOffered(told: false, at: 0, now: now))
        #expect(!BackupLine.isOffered(told: true, at: now.timeIntervalSince1970 - 3 * day, now: now))
        #expect(BackupLine.isOffered(told: true, at: now.timeIntervalSince1970 - 15 * day, now: now))
    }
}
