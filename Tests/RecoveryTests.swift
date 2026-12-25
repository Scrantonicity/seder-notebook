import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// A notebook whose ink is on disk and that no index lists comes back when the store opens.
/// Build 0.1 could leave such folders: on a device it did not find its own index at launch, and
/// the next change wrote a new one that listed only the notebooks made since.
@MainActor
struct RecoveryTests {
    let dir = tempDirectory()
    let fm = FileManager.default
    /// A whole second: the dates in the index drop fractions.
    let start = Date(timeIntervalSince1970: 1_796_000_000)
    var indexURL: URL { dir.appending(path: "notebooks.json") }

    /// The index as build 0.1 writes it, with one notebook of one page.
    static let listed = (notebook: UUID(uuidString: "8FE840AB-64E4-42DD-AC1F-487D3A49C879")!,
                         page: UUID(uuidString: "02DFBBAD-7CE1-42F6-932F-359491AFFF41")!)
    static let v1Index = """
    [
      {
        "created" : "2026-12-07T21:41:03Z",
        "id" : "8FE840AB-64E4-42DD-AC1F-487D3A49C879",
        "modified" : "2026-12-07T21:41:03Z",
        "pages" : [
          "02DFBBAD-7CE1-42F6-932F-359491AFFF41"
        ],
        "paper" : "grid",
        "paperColor" : "cream",
        "title" : "סטטיסטיקה א"
      }
    ]
    """

    /// A page file with `strokes` strokes where a save puts it, made `made` seconds after `start`
    /// and changed half a minute later.
    @discardableResult
    private func inkFile(_ notebook: UUID, _ page: UUID = UUID(), strokes: Int = 1, made: TimeInterval = 0) throws -> UUID {
        let ink = PKDrawing(strokes: (0..<strokes).flatMap { testInk(at: CGPoint(x: 100, y: 100 + 60 * CGFloat($0))).strokes })
        try file(ink.dataRepresentation(), in: dir.appending(path: notebook.uuidString), named: "\(page.uuidString).drawing", made: made)
        return page
    }

    private func file(_ data: Data, in folder: URL, named name: String, made: TimeInterval = 0) throws {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try data.write(to: url, options: .atomic)
        let date = start.addingTimeInterval(made)
        try fm.setAttributes([.creationDate: date, .modificationDate: date.addingTimeInterval(30)],
                             ofItemAtPath: url.path(percentEncoded: false))
    }

    /// Every file and folder under the store's folder, with what the files hold.
    private func disk() throws -> [String: Data?] {
        let root = dir.path(percentEncoded: false)
        return Dictionary(uniqueKeysWithValues: try fm.subpathsOfDirectory(atPath: root).map { ($0, fm.contents(atPath: root + $0)) })
    }

    /// What is on an iPad that ran build 0.1: its index lists the one notebook made since it was
    /// last started, and an older notebook is a folder of two page files that no index lists.
    @Test func aNotebookBuild01DroppedFromItsIndexComesBackWithItsInk() throws {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(Self.v1Index.utf8).write(to: indexURL)
        try inkFile(Self.listed.notebook, Self.listed.page)
        // The page written first has the later name: the order is by date, not by name.
        let lost = UUID()
        let first = try inkFile(lost, #require(UUID(uuidString: "FFFFFFFF-0000-4000-8000-000000000001")), strokes: 2, made: 100)
        let second = try inkFile(lost, #require(UUID(uuidString: "00000000-0000-4000-8000-000000000002")), strokes: 3, made: 200)
        let before = try disk()

        let store = NotebookStore(directory: dir, now: { start.addingTimeInterval(1000) })
        #expect(store.lastError == nil)
        #expect(store.notebooks.map(\.id) == [Self.listed.notebook, lost])
        #expect(store.liveNotebooks.map(\.title) == ["סטטיסטיקה א", "מחברת ששוחזרה"])
        let kept = try #require(store.notebook(Self.listed.notebook))
        #expect(kept.pages.map(\.id) == [Self.listed.page])
        #expect(kept.pages.map(\.paper) == [.grid])
        #expect(kept.pages.map(\.paperColor) == [.cream])
        #expect(store.drawing(notebook: kept.id, page: Self.listed.page).strokes.count == 1)

        let recovered = try #require(store.notebook(lost))
        #expect(recovered.deletedAt == nil)
        #expect(!recovered.isSample)
        #expect(recovered.created == start.addingTimeInterval(100))
        #expect(recovered.modified == start.addingTimeInterval(230))
        #expect(recovered.pages.map(\.id) == [first, second])
        for page in recovered.pages {
            #expect(page.size == CGSize(width: 768, height: 1086))
            #expect(page.paper == .lined)
            #expect(page.paperColor == .white)
            #expect(page.background == nil)
            #expect(page.deletedAt == nil)
        }
        #expect(recovered.pages.map { store.drawing(notebook: lost, page: $0.id).strokes.count } == [2, 3])
        #expect(store.lastError == nil)

        // On disk: every file as it was, the index written in this build's form, and what 0.1 wrote beside it.
        var after = try disk()
        #expect(after.removeValue(forKey: "notebooks.v1.json") == Data(Self.v1Index.utf8))
        let written = after.removeValue(forKey: "notebooks.json")
        #expect(written != before["notebooks.json"])
        #expect(after.removeValue(forKey: "notebooks.earlier.json") == written) // and once more, for a day it is lost
        #expect(after == before.filter { $0.key != "notebooks.json" })

        // The next launch reads it from the index, as any notebook.
        let relaunched = NotebookStore(directory: dir, now: { start.addingTimeInterval(2000) })
        #expect(relaunched.notebooks == store.notebooks)
        #expect(relaunched.notebook(lost)?.pages.map { relaunched.drawing(notebook: lost, page: $0.id).strokes.count } == [2, 3])
    }

    @Test func withNoIndexAtAllEveryFolderOfInkIsANotebookAgain() throws {
        let (older, newer) = (UUID(), UUID())
        let page = try inkFile(newer, strokes: 2, made: 500)
        let pages = [try inkFile(older, made: 10), try inkFile(older, made: 20)]

        let store = NotebookStore(directory: dir)
        #expect(store.lastError == nil)
        #expect(store.notebooks.map(\.id) == [older, newer])
        #expect(store.liveNotebooks.map(\.title) == ["מחברת ששוחזרה", "מחברת ששוחזרה"])
        #expect(store.notebook(older)?.pages.map(\.id) == pages)
        #expect(store.drawing(notebook: newer, page: page).strokes.count == 2)
        #expect(NotebookStore(directory: dir).notebooks == store.notebooks)
    }

    /// The sweep runs at every launch. The second time the notebook is in the index.
    @Test func openingAgainAndAgainAddsNothing() throws {
        let lost = UUID()
        try inkFile(lost)
        let first = NotebookStore(directory: dir)
        #expect(first.notebooks.map(\.id) == [lost])
        let written = try Data(contentsOf: indexURL)

        for _ in 1...2 {
            let again = NotebookStore(directory: dir)
            #expect(again.notebooks == first.notebooks)
            #expect(try Data(contentsOf: indexURL) == written) // and a launch that finds nothing writes nothing
        }

        // Written in, renamed and given a page, it is still one notebook.
        first.save(testInk(), notebook: lost, page: try #require(first.addPage(to: lost)))
        var renamed = try #require(first.notebook(lost))
        renamed.title = "מאקרו"
        first.update(renamed)
        let later = NotebookStore(directory: dir)
        #expect(later.notebooks.map(\.title) == ["מאקרו"])
        #expect(later.notebooks.first?.pages.count == 2)
    }

    @Test func aNotebookInTheTrashOrDeletedForGoodIsNotBroughtBack() throws {
        var clock = start
        let store = NotebookStore(directory: dir, now: { clock })
        let (trashed, deleted, old) = (store.create(title: "בסל"), store.create(title: "נמחקה"), store.create(title: "ישנה"))
        for notebook in [trashed, deleted, old] { store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id) }
        for notebook in [trashed, deleted, old] { store.trashNotebook(notebook.id) }
        store.deleteForever(notebook: deleted.id)

        let reopened = NotebookStore(directory: dir, now: { clock })
        #expect(reopened.liveNotebooks.isEmpty)
        #expect(reopened.trashedNotebooks.map(\.title) == ["בסל", "ישנה"])

        // Restored, one stays for good. The other's 30 days pass: the launch that removes it does not find it anew.
        reopened.restoreNotebook(trashed.id)
        clock += 31 * 24 * 3600
        for _ in 1...2 {
            let later = NotebookStore(directory: dir, now: { clock })
            #expect(later.notebooks.map(\.title) == ["בסל"])
            #expect(later.liveNotebooks.count == 1)
        }
    }

    /// Only a folder this store would read as a notebook is taken: named by an id, with a page file in it.
    /// Nothing in any folder is read, moved or removed, whether it is taken or not.
    @Test func foldersThatAreNotNotebooksAreLeftAloneAndAnUnreadablePageIsStillListed() throws {
        let (lost, page) = (UUID(), UUID())
        // What build 0.1 moved to its trash when a notebook was deleted.
        try file(testInk().dataRepresentation(), in: dir.appending(path: ".trash/\(UUID().uuidString)-1796000000"), named: "\(page.uuidString).drawing")
        try file(testInk().dataRepresentation(), in: dir.appending(path: "Inbox"), named: "\(page.uuidString).drawing")
        // A notebook's folder without ink: a file that was being imported, and a picture.
        let empty = UUID()
        try file(Data("%PDF".utf8), in: dir.appending(path: "\(empty.uuidString)/sources"), named: "ab12.pdf")
        try file(Data("png".utf8), in: dir.appending(path: "\(empty.uuidString)/thumbs"), named: "\(page.uuidString)-0.png")
        // A notebook with a page that reads, one that does not, and files that are not pages.
        let good = try inkFile(lost, made: 10)
        let unreadable = UUID()
        try file(Data(repeating: 0x41, count: 300), in: dir.appending(path: lost.uuidString), named: "\(unreadable.uuidString).drawing", made: 20)
        try file(Data("old".utf8), in: dir.appending(path: lost.uuidString), named: "\(page.uuidString).drawing.corrupt-1796000000", made: 30)
        try file(Data("note".utf8), in: dir.appending(path: lost.uuidString), named: "notes.drawing", made: 40)
        let before = try disk()

        let store = NotebookStore(directory: dir)
        #expect(store.lastError == nil)
        #expect(store.notebooks.map(\.id) == [lost])
        #expect(store.notebooks.first?.pages.map(\.id) == [good, unreadable])
        var after = try disk()
        let written = after.removeValue(forKey: "notebooks.json")
        #expect(written != nil && after.removeValue(forKey: "notebooks.earlier.json") == written)
        #expect(after == before)

        // The page that cannot be read is met as it is in any notebook: said, shown empty, and kept.
        #expect(store.drawing(notebook: lost, page: good).strokes.count == 1)
        #expect(store.drawing(notebook: lost, page: unreadable).strokes.isEmpty)
        #expect(store.lastError != nil)
        #expect(try disk().filter { !["notebooks.json", "notebooks.earlier.json"].contains($0.key) } == before)
    }

    // MARK: A page that a listed notebook does not name

    /// Pages were made and written on while the list could not be written, and then the app was
    /// closed. Their ink is in the notebook's folder and its record does not name them.
    @Test func aPageTheRecordDoesNotNameComesBackAtTheEndOnceOnly() throws {
        let made = NotebookStore(directory: dir, now: { start })
        let notebook = made.create(title: "סטטיסטיקה א", pages: [Page(id: UUID(), paper: .grid, paperColor: .cream)])
        let other = made.create(title: "מאקרו")
        made.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id)
        #expect(made.addWaitingPage(to: notebook.id))
        let later = try inkFile(notebook.id, strokes: 3, made: 200)
        let earlier = try inkFile(notebook.id, strokes: 2, made: 100)
        let onlyText = UUID()
        let text = PageElement(frame: CGRect(x: 80, y: 120, width: 400, height: 60), kind: .text(TextBody(string: "רק טקסט")))
        try file(PageElements.encode([text]), in: dir.appending(path: notebook.id.uuidString), named: "\(onlyText.uuidString).elements.json", made: 300)
        // Nothing is on these two: a page that was emptied, or one that a start took off the end.
        try file(PKDrawing().dataRepresentation(), in: dir.appending(path: notebook.id.uuidString), named: "\(UUID().uuidString).drawing")
        try file(PageElements.encode([]), in: dir.appending(path: notebook.id.uuidString), named: "\(UUID().uuidString).elements.json")

        let store = NotebookStore(directory: dir, now: { start })
        #expect(store.lastError == nil)
        #expect(store.notebooks.map(\.id) == [notebook.id, other.id])
        let pages = try #require(store.notebook(notebook.id)?.pages)
        #expect(pages.map(\.id) == [notebook.pages[0].id, earlier, later, onlyText])
        #expect(pages.map(\.paper) == [.grid, .grid, .grid, .grid])
        #expect(pages.map(\.paperColor) == [.cream, .cream, .cream, .cream])
        #expect(pages.allSatisfy { $0.deletedAt == nil })
        #expect(pages.map { store.drawing(notebook: notebook.id, page: $0.id).strokes.count } == [1, 2, 3, 0])
        #expect(store.elements(notebook: notebook.id, page: onlyText).count == 1)
        #expect(store.notebook(other.id)?.pages == other.pages)

        // Once only, and a start that finds nothing writes nothing.
        let written = try Data(contentsOf: indexURL)
        for _ in 1...2 {
            #expect(NotebookStore(directory: dir, now: { start }).notebooks == store.notebooks)
            #expect(try Data(contentsOf: indexURL) == written)
        }
    }

    @Test func aPageInTheTrashOrDeletedForGoodIsNotBroughtBack() throws {
        let made = NotebookStore(directory: dir, now: { start })
        let notebook = made.create(title: "סטטיסטיקה א")
        let (trashed, deleted) = (try #require(made.addPage(to: notebook.id)), try #require(made.addPage(to: notebook.id)))
        for page in [notebook.pages[0].id, trashed, deleted] { made.save(testInk(), notebook: notebook.id, page: page) }
        made.trashPages([trashed, deleted], in: notebook.id)
        made.deleteForever(page: deleted, in: notebook.id)

        for _ in 1...2 {
            let store = NotebookStore(directory: dir, now: { start })
            #expect(store.notebook(notebook.id)?.pages.map(\.id) == [notebook.pages[0].id, trashed])
            #expect(store.notebook(notebook.id)?.livePages.map(\.id) == [notebook.pages[0].id])
        }
    }

    /// A board has one page, so what is found beside it goes to its trash, where it is seen and
    /// can be put back.
    @Test func whatIsFoundBesideABoardGoesToItsTrash() throws {
        let made = NotebookStore(directory: dir, now: { start })
        let board = made.createBoard(title: "לוח")
        made.save(testInk(), notebook: board.id, page: board.pages[0].id)
        let beside = try inkFile(board.id, strokes: 2)

        let store = NotebookStore(directory: dir, now: { start })
        #expect(store.notebook(board.id)?.isBoard == true)
        #expect(store.notebook(board.id)?.livePages.map(\.id) == board.pages.map(\.id))
        #expect(store.trashedPages.map { $0.page.id } == [beside])
    }

    // MARK: An index that is lost, and an earlier one that knew the notebooks

    /// A notebook with a name, two pages of a paper of their own in an order of their own, and one in the trash.
    private func known(_ store: NotebookStore) throws -> Notebook {
        let made = store.create(title: "סטטיסטיקה א", paper: .grid, paperColor: .cream)
        store.addPage(to: made.id)
        for page in try #require(store.notebook(made.id)).livePages { store.save(testInk(), notebook: made.id, page: page.id) }
        store.movePages([made.pages[0].id], in: made.id, toLiveIndex: 2)
        let trashed = store.create(title: "ישנה")
        store.save(testInk(), notebook: trashed.id, page: trashed.pages[0].id)
        store.trashNotebook(trashed.id)
        return try #require(store.notebook(made.id))
    }

    /// Damaged, gone, or one record in it that this build cannot read: the names, the paper and the
    /// order come back from what knew them, and what was in the trash is still there.
    @Test(arguments: ["damaged", "gone", "one record"]) func aLostIndexGivesBackNamesAndOrder(_ how: String) throws {
        var clock = start
        let store = NotebookStore(directory: dir, now: { clock })
        let notebook = try known(store)
        clock += 2 * 3600 // so that the earlier index is written again, with all of it
        store.setPinned(true, notebook: notebook.id)
        switch how {
        case "damaged": try Data("not json".utf8).write(to: indexURL)
        case "gone": try fm.removeItem(at: indexURL)
        default:
            let index = try String(contentsOf: indexURL, encoding: .utf8)
            #expect(index.contains("\"grid\""))
            try Data(index.replacingOccurrences(of: "\"grid\"", with: "\"a later paper\"").utf8).write(to: indexURL)
        }
        let again = NotebookStore(directory: dir, now: { clock })
        let back = try #require(again.notebook(notebook.id))
        #expect(back.title == "סטטיסטיקה א" && back.pages.map(\.id) == notebook.pages.map(\.id) && back.pages.allSatisfy { $0.paper == .grid })
        #expect(again.trashedNotebooks.map(\.title) == ["ישנה"])
        #expect(again.trashedNotebooks.first?.deletedAt == clock)
        // And the next launch has it from the index.
        #expect(NotebookStore(directory: dir, now: { clock }).notebook(notebook.id)?.title == "סטטיסטיקה א")
    }

    /// A page made after the earlier index was written comes back too, at the notebook's end.
    @Test func whatWasWrittenAfterTheEarlierIndexIsStillThere() throws {
        let store = NotebookStore(directory: dir, now: { start })
        let notebook = store.create(title: "כלכלה")
        store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id)
        store.addPage(to: notebook.id)
        let late = try #require(store.notebook(notebook.id)?.livePages.last?.id)
        store.save(testInk(), notebook: notebook.id, page: late)
        try fm.removeItem(at: indexURL)
        let back = try #require(NotebookStore(directory: dir, now: { start }).notebook(notebook.id))
        #expect(back.title == "כלכלה" && back.pages.map(\.id) == [notebook.pages[0].id, late])
    }

    /// An index that could not be opened is not a damaged one: nothing is moved or written on its
    /// account, and the next launch finds everything. If something is written before that, it is set
    /// aside, and what it knew comes back at the next launch beside what was made since.
    @Test func anIndexThatCannotBeOpenedIsLeftAlone() throws {
        let first = NotebookStore(directory: dir, now: { start }), notebook = try known(first)
        let subject = first.createSubject(name: "סטטיסטיקה").id
        first.setSubject(subject, notebooks: [notebook.id])
        func close(_ closed: Bool, _ url: URL) throws { try fm.setAttributes([.posixPermissions: closed ? 0o000 : 0o644], ofItemAtPath: url.path(percentEncoded: false)) }
        try close(true, indexURL)
        let blind = NotebookStore(directory: dir, now: { start })
        #expect(blind.notebooks.isEmpty && blind.lastError != nil)
        try close(false, indexURL)
        #expect(NotebookStore(directory: dir, now: { start }).notebook(notebook.id)?.pages.map(\.id) == notebook.pages.map(\.id))

        try close(true, indexURL)
        let writes = NotebookStore(directory: dir, now: { start })
        let since = writes.create(title: "חדשה"), more = writes.create(title: "עוד אחת")
        writes.setSubject(writes.createSubject(name: "כלכלה").id, notebooks: [since.id])
        let aside = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("notebooks.json.corrupt-") }
        #expect(aside.count == 1) // once, and not at every write
        try close(false, aside[0])
        let again = NotebookStore(directory: dir, now: { start })
        #expect(again.notebook(notebook.id)?.title == "סטטיסטיקה א" && again.notebook(since.id) != nil && again.notebook(more.id) != nil)
        #expect(again.notebook(notebook.id)?.subject == subject && Set(again.subjects.map(\.name)) == ["סטטיסטיקה", "כלכלה"])
    }
}
