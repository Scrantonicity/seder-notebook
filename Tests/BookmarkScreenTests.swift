import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// Bookmarks on the page screens: what the strip lists with only marked pages asked for, and
/// what is offered for a page that is marked and for one that is not.
@MainActor
struct BookmarkScreenTests {
    private func page(_ bookmarked: Bool? = nil, trashed: Bool = false) -> Page {
        Page(id: UUID(), paper: .lined, paperColor: .white, deletedAt: trashed ? Date(timeIntervalSince1970: 1_796_000_000) : nil,
             bookmarked: bookmarked)
    }

    @Test func theStripKeepsEachPagesOwnNumberWhenOnlyMarkedPagesAreShown() {
        let pages = [page(), page(true), page(false), page(true), page()]
        #expect(PageLayout.strip(pages, onlyBookmarks: false).map(\.number) == [1, 2, 3, 4, 5])
        #expect(PageLayout.strip(pages, onlyBookmarks: false).map(\.page) == pages)
        // Only the marked ones, each still numbered by its place in the notebook.
        let marked = PageLayout.strip(pages, onlyBookmarks: true)
        #expect(marked.map(\.number) == [2, 4])
        #expect(marked.map(\.page.id) == [pages[1].id, pages[3].id])
        #expect(marked.map(\.id) == marked.map(\.page.id))
        // No page is marked: nothing to show, and a line says so.
        #expect(PageLayout.strip([page(), page(false)], onlyBookmarks: true).isEmpty)
        #expect(Words.noBookmarks == "אין דפים עם סימנייה")
        // The same pages the notebook gives.
        let notebook = Notebook(id: UUID(), title: "סטטיסטיקה א", created: .now, modified: .now, pages: pages + [page(true, trashed: true)])
        #expect(PageLayout.strip(notebook.livePages, onlyBookmarks: true).map(\.page) == notebook.stripPages(onlyBookmarks: true))
    }

    @Test func aPageIsOfferedABookmarkOrToHaveItsBookmarkRemoved() {
        #expect(Words.bookmark(on: false) == Words.Key(title: "סימנייה", icon: "bookmark"))
        #expect(Words.bookmark(on: true) == Words.Key(title: "הסרת הסימנייה", icon: "bookmark.slash"))
        typealias Action = PageLayout.StripAction
        #expect(PageLayout.stripMenu(for: page()) == [.bookmark, .blankAfter, .duplicate, .copy, .cut, .clear, .trash])
        #expect(PageLayout.stripMenu(for: page(false)) == [.bookmark, .blankAfter, .duplicate, .copy, .cut, .clear, .trash])
        #expect(PageLayout.stripMenu(for: page(true)) == [.unbookmark, .blankAfter, .duplicate, .copy, .cut, .clear, .trash])
        // A page of a slide can be turned, and copied pages can be put after any page.
        var slide = page()
        slide.background = PageBackground(source: "ab12.pdf", pageIndex: 0, slideRect: CGRect(x: 0, y: 0, width: 768, height: 432))
        #expect(PageLayout.stripMenu(for: slide, pasting: true) == [.bookmark, .blankAfter, .duplicate, .copy, .cut, .paste, .turn, .clear, .trash])
        #expect([Action.bookmark, .unbookmark].map(\.key) == [Words.bookmark(on: false), Words.bookmark(on: true)])
        #expect([Action.blankAfter, .duplicate, .trash].map(\.key.title) == ["דף ריק אחרי", "שכפול", "העברה לסל"])
    }

    /// A bookmark is the student's mark, not a change to the page: the store keeps it without
    /// a new revision, so the page's small picture stays good and the ribbon is drawn over it.
    @Test func markingAPageDoesNotChangeWhatThePageShows() throws {
        let store = NotebookStore(directory: tempDirectory())
        let notebook = store.create(title: "סטטיסטיקה א")
        let page = try #require(notebook.pages.first)
        store.setBookmark(true, page: page.id, in: notebook.id)
        let marked = try #require(store.notebook(notebook.id)?.pages.first)
        #expect(marked.isBookmarked && marked.revision == page.revision)
        #expect(PageLayout.strip(try #require(store.notebook(notebook.id)).livePages, onlyBookmarks: true).map(\.number) == [1])
    }
}
