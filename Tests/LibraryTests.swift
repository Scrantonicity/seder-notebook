import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// Finding a notebook and a page again: bookmarks, pinned notebooks, a copy of a notebook,
/// and the library's search and order.
@MainActor
struct LibraryTests {
    let dir = tempDirectory()
    let fm = FileManager.default
    let start = Date(timeIntervalSince1970: 1_796_000_000)

    private func names(_ notebook: UUID, _ sub: String = "") -> [String] {
        ((try? fm.contentsOfDirectory(atPath: dir.appending(path: notebook.uuidString).appending(path: sub).path(percentEncoded: false))) ?? []).sorted()
    }

    /// Notebooks with these titles, each changed a minute after the one before.
    private func notebooks(_ titles: [String]) -> [Notebook] {
        titles.enumerated().map { i, title in
            Notebook(id: UUID(), title: title, created: start, modified: start.addingTimeInterval(60 * Double(i)), pages: [])
        }
    }

    // MARK: Bookmarks

    @Test func aBookmarkStaysWithItsPage() throws {
        var clock = start
        let store = NotebookStore(directory: dir, now: { clock })
        let notebook = store.create(title: "סטטיסטיקה א")
        let pages = [notebook.pages[0].id] + (1...3).compactMap { _ in store.addPage(to: notebook.id) }
        store.save(testInk(), notebook: notebook.id, page: pages[1])
        let before = try #require(store.notebook(notebook.id))
        #expect(before.pages.allSatisfy { !$0.isBookmarked })

        clock += 3600
        store.setBookmark(true, page: pages[1], in: notebook.id)
        store.setBookmark(true, page: pages[3], in: notebook.id)
        store.setBookmark(true, page: UUID(), in: notebook.id) // no such page: nothing happens
        let marked = try #require(store.notebook(notebook.id))
        #expect(marked.pages.map(\.isBookmarked) == [false, true, false, true])
        // A mark is not writing: the notebook is not "changed just now", and no picture of the page is old.
        #expect(marked.modified == before.modified)
        #expect(marked.pages.map(\.revision) == before.pages.map(\.revision))

        // The strip's "only bookmarks": the marked pages that are not in the trash, in order.
        #expect(marked.stripPages(onlyBookmarks: false).map(\.id) == pages)
        #expect(marked.stripPages(onlyBookmarks: true).map(\.id) == [pages[1], pages[3]])
        store.trashPages([pages[3]], in: notebook.id)
        #expect(store.notebook(notebook.id)?.stripPages(onlyBookmarks: true).map(\.id) == [pages[1]])
        #expect(before.stripPages(onlyBookmarks: true).isEmpty)

        // Across a relaunch, through the trash and back, and off again.
        let reopened = NotebookStore(directory: dir, now: { clock })
        #expect(reopened.notebooks == store.notebooks)
        reopened.restorePage(pages[3], in: notebook.id)
        #expect(reopened.notebook(notebook.id)?.pages.map(\.isBookmarked) == [false, true, false, true])
        reopened.setBookmark(false, page: pages[1], in: notebook.id)
        #expect(reopened.notebook(notebook.id)?.pages.map(\.bookmarked) == [nil, nil, nil, true])
        #expect(reopened.drawing(notebook: notebook.id, page: pages[1]).strokes.count == 1)
        // A copy of a page is a new page: it is not marked.
        reopened.duplicatePages([pages[3]], in: notebook.id)
        #expect(reopened.notebook(notebook.id)?.pages.map(\.isBookmarked) == [false, false, false, true, false])
    }

    // MARK: Pinned notebooks

    @Test func aPinStaysWithItsNotebook() throws {
        var clock = start
        let store = NotebookStore(directory: dir, now: { clock })
        let (a, b) = (store.create(title: "סטטיסטיקה א"), store.create(title: "מבוא לכלכלה"))
        clock += 3600
        store.setPinned(true, notebook: a.id)
        store.setPinned(true, notebook: UUID())
        #expect(store.notebooks.map(\.isPinned) == [true, false])
        #expect(store.notebook(a.id)?.modified == a.modified)

        let reopened = NotebookStore(directory: dir, now: { clock })
        #expect(reopened.notebooks.map(\.isPinned) == [true, false])
        // Through the trash and back it is still pinned.
        reopened.trashNotebook(a.id)
        reopened.restoreNotebook(a.id)
        #expect(reopened.notebook(a.id)?.isPinned == true)
        reopened.setPinned(false, notebook: a.id)
        #expect(reopened.notebooks.map(\.pinned) == [nil, nil])
        #expect(NotebookStore(directory: dir, now: { clock }).notebook(b.id)?.isPinned == false)
    }

    // MARK: The index, in build 0.2.0 and after

    /// The index as this build writes it with a bookmark, a pin and a page that has elements.
    /// A later build must still read this text, and build 0.2.0 reads it in its own shape.
    static let indexWithMarks = """
    {
      "notebooks" : [
        {
          "created" : "2026-12-07T21:41:03Z",
          "id" : "70ED8696-E879-48A3-AD17-60A4CB811FE2",
          "isSample" : false,
          "modified" : "2026-12-07T22:00:00Z",
          "pages" : [
            {
              "bookmarked" : true,
              "elementsRevision" : 4,
              "id" : "D95EE000-5D55-42B7-93CE-ED7C7FF2EFF3",
              "paper" : "grid",
              "paperColor" : "dark",
              "revision" : 7,
              "size" : [
                768,
                1086
              ]
            },
            {
              "id" : "50FC771B-868E-44A8-9E76-A79B9D90C7DF",
              "paper" : "lined",
              "paperColor" : "white",
              "revision" : 0,
              "size" : [
                768,
                1086
              ]
            }
          ],
          "pinned" : true,
          "title" : "מבוא לכלכלה"
        }
      ],
      "schemaVersion" : 2
    }
    """

    @Test func anIndexWithMarksIsReadHereAndInBuild020() throws {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let indexURL = dir.appending(path: "notebooks.json")
        try Data(Self.indexWithMarks.utf8).write(to: indexURL)
        let id = try #require(UUID(uuidString: "70ED8696-E879-48A3-AD17-60A4CB811FE2"))
        let first = try #require(UUID(uuidString: "D95EE000-5D55-42B7-93CE-ED7C7FF2EFF3"))

        let store = NotebookStore(directory: dir, now: { start })
        #expect(store.lastError == nil)
        let notebook = try #require(store.notebook(id))
        #expect(notebook.isPinned)
        #expect(notebook.pages.map(\.isBookmarked) == [true, false])
        #expect(notebook.pages.map(\.elementsRevision) == [4, nil])
        #expect(notebook.pages[0] == Page(id: first, paper: .grid, paperColor: .dark, revision: 7, elementsRevision: 4, bookmarked: true))
        // And it writes the same text back: nothing is added for a page or a notebook without marks.
        store.setPinned(false, notebook: id)
        store.setPinned(true, notebook: id)
        #expect(String(decoding: try Data(contentsOf: indexURL), as: UTF8.self) == Self.indexWithMarks)

        // Build 0.2.0 reads it: the same notebook, pages, paper and revisions, in its own shape.
        let old = try Build020.read(dir)
        #expect(old.notebooks == [Build020.Notebook(
            id: id, title: "מבוא לכלכלה", created: notebook.created, modified: notebook.modified,
            pages: [Build020.Page(id: first, paper: .grid, paperColor: .dark, revision: 7),
                    Build020.Page(id: notebook.pages[1].id, paper: .lined, paperColor: .white)])])

        // When it writes the index, the marks are gone and nothing else is. The schema is still 2.
        try Build020.rewrite(dir)
        let back = NotebookStore(directory: dir, now: { start })
        #expect(back.lastError == nil)
        var expected = notebook
        expected.pinned = nil
        expected.pages[0].bookmarked = nil
        expected.pages[0].elementsRevision = nil
        #expect(back.notebooks == [expected])
    }

    // MARK: A copy of a notebook

    @Test func aCopyOfANotebookHasEveryPageWithItsInkTextPicturesAndSlides() throws {
        var clock = start
        let store = NotebookStore(directory: dir, now: { clock })
        let notebook = store.create(title: "מבוא לכלכלה", paper: .grid, paperColor: .cream)
        let id = notebook.id
        let pages = [notebook.pages[0].id] + (1...3).compactMap { _ in store.addPage(to: id) }
        // A slide page (an import writes the PDF; here a stand-in file), ink, a text and a picture.
        let source = dir.appending(path: "\(id.uuidString)/sources/ab12.pdf")
        try fm.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("%PDF".utf8).write(to: source)
        var slides = try #require(store.notebook(id))
        slides.pages[1].size = CGSize(width: 768, height: 432)
        slides.pages[1].background = PageBackground(source: "ab12.pdf", pageIndex: 3, slideRect: CGRect(x: 0, y: 0, width: 768, height: 432))
        store.update(slides)
        let picture = try store.addPicture(testPicture(40, 20), notebook: id)
        let elements = [PageElement(frame: CGRect(x: 80, y: 120, width: 400, height: 60), kind: .text(TextBody(string: "היצע וביקוש"))),
                        PageElement(frame: CGRect(x: 100, y: 300, width: 200, height: 100), kind: .picture(PictureBody(file: picture)), z: 1)]
        store.save(testInk(), notebook: id, page: pages[0])
        store.save(elements, notebook: id, page: pages[0])
        store.save(testInk(), notebook: id, page: pages[1])
        store.setBookmark(true, page: pages[1], in: id)
        store.setPinned(true, notebook: id)
        store.setLastPage(pages[2], in: id)
        store.trashPages([pages[3]], in: id)
        let other = store.create(title: "סטטיסטיקה א")
        let original = try #require(store.notebook(id))

        clock += 3600
        let copyID = try #require(store.duplicateNotebook(id))
        #expect(store.lastError == nil)
        #expect(store.notebooks.map(\.id) == [id, copyID, other.id]) // right after its original
        #expect(store.notebook(id) == original) // which is as it was
        let copy = try #require(store.notebook(copyID))
        #expect(copy.title == "מבוא לכלכלה (עותק)")
        #expect(copy.created == clock && copy.modified == clock)
        #expect(!copy.isPinned && !copy.isSample && copy.deletedAt == nil && copy.lastPage == nil)
        // The pages the student sees, in order, each a page of its own; the one in the trash stays behind.
        #expect(copy.pages.count == 3)
        #expect(Set(copy.pages.map(\.id)).isDisjoint(with: pages))
        #expect(copy.pages.map(\.paper) == [.grid, .grid, .grid])
        #expect(copy.pages.map(\.paperColor) == [.cream, .cream, .cream])
        #expect(copy.pages.map(\.size) == original.livePages.map(\.size))
        #expect(copy.pages.map(\.background) == original.livePages.map(\.background))
        #expect(copy.pages.map(\.isBookmarked) == [false, true, false])
        #expect(copy.pages.map { store.drawing(notebook: copyID, page: $0.id).strokes.count } == [1, 1, 0])
        #expect(store.elements(notebook: copyID, page: copy.pages[0].id) == elements)
        #expect(store.elements(notebook: copyID, page: copy.pages[1].id).isEmpty)
        // Its own folder holds everything its pages show.
        #expect(names(copyID, "sources") == ["ab12.pdf"])
        #expect(names(copyID, "media") == [picture])
        #expect(try Data(contentsOf: store.mediaURL(notebook: copyID, file: picture)) == Data(contentsOf: store.mediaURL(notebook: id, file: picture)))
        #expect(names(copyID).count == 3 + 2) // two ink files, one of elements, two folders

        // The two are apart from here on: writing in one, and deleting the other for good.
        store.save(PKDrawing(), notebook: copyID, page: copy.pages[0].id)
        store.save([], notebook: copyID, page: copy.pages[0].id)
        #expect(store.drawing(notebook: id, page: pages[0]).strokes.count == 1)
        #expect(store.elements(notebook: id, page: pages[0]) == elements)
        store.trashNotebook(id)
        store.deleteForever(notebook: id)
        #expect(names(copyID, "sources") == ["ab12.pdf"] && names(copyID, "media") == [picture])
        let reopened = NotebookStore(directory: dir, now: { clock })
        #expect(reopened.lastError == nil)
        #expect(reopened.notebooks.map(\.id) == [copyID, other.id])
        #expect(reopened.drawing(notebook: copyID, page: copy.pages[1].id).strokes.count == 1)
        // The copy's picture was taken off its only page above, so the new start let it go.
        #expect(names(copyID, "sources") == ["ab12.pdf"] && names(copyID, "media").isEmpty)
    }

    @Test func whatCannotBeCopiedWholeIsNotCopied() throws {
        let store = NotebookStore(directory: dir, now: { start })
        let notebook = store.create(title: "מבוא לכלכלה")
        store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id)
        func folders() throws -> [String] { try fm.contentsOfDirectory(atPath: dir.path(percentEncoded: false)).sorted() }
        let before = try folders()

        // Nothing to copy: no such notebook, or one in the trash.
        #expect(store.duplicateNotebook(UUID()) == nil)
        store.trashNotebook(notebook.id)
        #expect(store.duplicateNotebook(notebook.id) == nil)
        store.restoreNotebook(notebook.id)
        #expect(store.lastError == nil)

        // Writing that still waits to be saved is not on disk to be copied: no copy, and the student is told.
        let folder = dir.appending(path: notebook.id.uuidString).path(percentEncoded: false)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder) }
        var more = testInk()
        more.append(testInk(at: CGPoint(x: 100, y: 400)))
        #expect(!store.save(more, notebook: notebook.id, page: notebook.pages[0].id))
        #expect(store.duplicateNotebook(notebook.id) == nil)
        #expect(store.lastError?.hasPrefix("המחברת לא שוכפלה") == true)
        #expect(store.notebooks.count == 1)
        #expect(try folders() == before)

        // Once it is written the copy has it.
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder)
        let copy = try #require(store.duplicateNotebook(notebook.id))
        #expect(store.drawing(notebook: copy, page: try #require(store.notebook(copy)?.pages[0].id)).strokes.count == 2)

        // A file that cannot be read stops the copy, and nothing of it is left behind.
        let ink = PageFiles(folder: dir.appending(path: notebook.id.uuidString), page: notebook.pages[0].id).url(.ink)
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: ink.path(percentEncoded: false))
        defer { try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: ink.path(percentEncoded: false)) }
        let listed = store.notebooks
        let present = try folders()
        #expect(store.duplicateNotebook(notebook.id) == nil)
        #expect(store.notebooks == listed)
        #expect(try folders() == present)
    }

    // MARK: Search

    /// Whether a notebook of this name is among the ones shown for what was typed.
    private func finds(_ title: String, query: String) -> Bool {
        !Library.shown(notebooks([title]), query: query).isEmpty
    }

    @Test func searchFindsATitleByItsLettersAlone() {
        // With and without vowel points.
        #expect(finds("סֵפֶר תַּרְגִּילִים", query: "ספר"))
        #expect(finds("ספר תרגילים", query: "סֵפֶר"))
        #expect(finds("סֵפֶר תַּרְגִּילִים", query: "תרגיל"))
        // Part of a word, and several words in any order: each must be there.
        #expect(finds("מבוא לכלכלה", query: "כלכלה"))
        #expect(finds("מבוא לכלכלה", query: "כלכלה מבוא"))
        #expect(!finds("מבוא לכלכלה", query: "מבוא סטטיסטיקה"))
        #expect(!finds("מבוא לכלכלה", query: "סטט"))
        // Hebrew and English in one title; capitals do not count, nor accents.
        #expect(finds("Python למתחילים", query: "python"))
        #expect(finds("Python למתחילים", query: "PYTH מתחיל"))
        #expect(finds("Résumé drafts", query: "resume"))
        #expect(finds("מבוא ל-Machine Learning", query: "machine learning"))
        #expect(finds("מבוא ל-Machine Learning", query: "ל machine"))
        // Short forms, however their mark was typed; signs between words; digits.
        #expect(finds("חדו״א 2", query: "חדוא"))
        #expect(finds("חדו\"א 2", query: "חדו״א"))
        #expect(finds("חדוא 2", query: "חדו\"א 2"))
        #expect(finds("בית־ספר: שיעור 12", query: "בית ספר 12"))
        #expect(!finds("שיעור 12", query: "13"))
        // Nothing typed, or only spaces and signs, finds everything.
        #expect(finds("מבוא לכלכלה", query: ""))
        #expect(finds("מבוא לכלכלה", query: "  "))
        #expect(finds("", query: " - "))
        #expect(!finds("", query: "א"))
        #expect(Library.folded("  סֵפֶר־תַּרְגִּילִים: Ünï 12!") == "ספר תרגילימ uni 12")
        // A final letter is the letter it is, in the name and in what was typed.
        #expect(finds("מבחנים ישנים", query: "מבחנימ"))
        #expect(finds("לוגיקה: ערך אמת", query: "ערכ"))
        #expect(finds("חוקי נפץ", query: "נפצ"))
        #expect(finds("ארכיון", query: "ארכיונ"))
    }

    @Test func searchFindsANotebookByItsSubjectToo() {
        let statistics = Subject(id: UUID(), name: "סטטיסטיקה ב׳", colour: nil, created: .now)
        let gone = UUID()
        func made(_ title: String, _ subject: UUID?) -> Notebook {
            Notebook(id: UUID(), title: title, created: .now, modified: .now, pages: [], subject: subject)
        }
        let list = [made("הרצאה 4", statistics.id), made("הרצאה 5", nil), made("סטטיסטיקה, סיכום", nil), made("תרגול", gone)]
        func found(_ query: String, on shelf: Library.Shelf = .all) -> Set<String> {
            Set(Library.shown(list, on: shelf, subjects: [statistics], query: query).map(\.title))
        }
        #expect(found("סטטיסטיקה") == ["הרצאה 4", "סטטיסטיקה, סיכום"])
        // A word of the name and a word of the subject.
        #expect(found("הרצאה סטט") == ["הרצאה 4"])
        #expect(found("סטטיסטיקה ב'") == ["הרצאה 4"])
        #expect(found("הרצאה", on: .noSubject) == ["הרצאה 5"])
        // The end of the name and the start of the subject are not one word.
        #expect(found("4סטט").isEmpty)
        // A subject that is no longer in the list has no name to find by.
        #expect(found("תרגול") == ["תרגול"])
    }

    // MARK: Order

    @Test func theLibraryIsOrderedByTheLastChangeOrByName() {
        let list = notebooks(["סטטיסטיקה א", "אלגברה לינארית", "חשבון", "Biology", "algebra", "פרק 10", "פרק 2", "אָלֶף"])
        // Last changed first.
        #expect(Library.shown(list, sort: .recent).map(\.title) == list.reversed().map(\.title))
        #expect(Library.shown(list).map(\.title) == list.reversed().map(\.title)) // the order it starts in

        let byName = Library.shown(list, sort: .name).map(\.title)
        func before(_ a: String, _ b: String) -> Bool { (byName.firstIndex(of: a) ?? .max) < (byName.firstIndex(of: b) ?? .min) }
        // Hebrew by its alphabet, points not counted; English by its own, capitals not counted; a number as a number.
        #expect(before("אלגברה לינארית", "חשבון") && before("חשבון", "סטטיסטיקה א") && before("סטטיסטיקה א", "פרק 2"))
        #expect(before("אלגברה לינארית", "אָלֶף") && before("אָלֶף", "חשבון"))
        #expect(before("algebra", "Biology"))
        #expect(before("פרק 2", "פרק 10"))
        #expect(Set(byName) == Set(list.map(\.title)))
        #expect(Library.nameOrder("אבא", "אמא") == .orderedAscending && Library.nameOrder("אמא", "אבא") == .orderedDescending && Library.nameOrder("אבא", "אבא") == .orderedSame)

        // The order is what the student chose, kept by its name.
        #expect(Library.Sort.allCases.map(\.rawValue) == ["recent", "name", "created"])
        #expect(Library.Sort.allCases.map(\.title) == ["אחרונות", "לפי שם", "לפי יצירה"])
        #expect(Library.Sort(rawValue: "name") == .name)
    }

    @Test func theNotebooksOpenedLastAndThePinnedOnesHaveLinesOfTheirOwn() {
        var list = notebooks(["א", "ב", "ג", "ד"])
        list[1].pinned = true
        list[3].deletedAt = .now
        let ids = list.map(\.id)
        var opened = Library.opening(ids[0], after: [])
        for id in [ids[3], ids[2], ids[0]] { opened = Library.opening(id, after: opened) }
        #expect(opened == [ids[0], ids[2], ids[3]]) // each once
        #expect(Library.opening(UUID(), after: (0..<10).map { _ in UUID() }).count == 10)

        #expect(Library.quickRows(list, opened: opened).map(\.label) == ["אחרונות · 2", "מועדפות · 1"])
        #expect(Library.quickRows([], opened: opened).isEmpty)
        // The first screen: those opened last, and after them those written in last.
        list[1].modified = list[1].modified.addingTimeInterval(9000)
        #expect(Library.latest(list, opened: opened, count: 8).map(\.title) == ["א", "ג", "ב"])
        #expect(Library.latest(list, opened: [], count: 1).map(\.title) == ["ב"])
        #expect(Library.shown(list, on: .opened, sort: .name, opened: opened).map(\.title) == ["א", "ג"])
        #expect(Library.shown(list, on: .pinned).map(\.title) == ["ב"])
        #expect(Library.standing(.opened, notebooks: list, subjects: [], opened: opened) == .opened)
        #expect(Library.standing(.opened, notebooks: list, subjects: []) == .all)
        #expect(Library.landing(on: .pinned) == nil)
        // By when they were made, whatever was changed since.
        var made = notebooks(["ראשונה", "שנייה"])
        (made[0].created, made[1].created) = (Date(timeIntervalSince1970: 1), Date(timeIntervalSince1970: 2))
        made[0].modified = .distantFuture
        #expect(Library.shown(made, sort: .created).map(\.title) == ["שנייה", "ראשונה"])
    }

    @Test func pinnedNotebooksComeFirstInEitherOrder() {
        var list = notebooks(["סטטיסטיקה א", "אלגברה לינארית", "חשבון", "מבוא לכלכלה"])
        list[0].pinned = true // the oldest
        list[2].pinned = true
        #expect(Library.shown(list, sort: .recent).map(\.title) == ["חשבון", "סטטיסטיקה א", "מבוא לכלכלה", "אלגברה לינארית"])
        #expect(Library.shown(list, sort: .name).map(\.title) == ["חשבון", "סטטיסטיקה א", "אלגברה לינארית", "מבוא לכלכלה"])
        // Search narrows the list and keeps the order, pinned first.
        #expect(Library.shown(list, query: "ה", sort: .name).map(\.title) == ["סטטיסטיקה א", "אלגברה לינארית", "מבוא לכלכלה"])
        #expect(Library.shown(list, query: "חשבון מבוא").isEmpty)
        #expect(Library.shown([], query: "א").isEmpty)

        // Two with one name and one time of change keep one order, whichever way they come in.
        var twins = notebooks(["מאקרו", "מאקרו"])
        twins[1].modified = twins[0].modified
        for sort in Library.Sort.allCases {
            #expect(Library.shown(twins, sort: sort).map(\.id) == Library.shown(twins.reversed(), sort: sort).map(\.id))
        }
    }
}
