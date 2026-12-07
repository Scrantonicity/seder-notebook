import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// Where pages sit in the one canvas, and which of them the student is on.
@MainActor
struct LayoutTests {
    private func page(height: CGFloat) -> Page {
        Page(id: UUID(), size: CGSize(width: 768, height: height), paper: .lined, paperColor: .white)
    }

    @Test func layoutStacksPagesWithGaps() throws {
        let pages = [page(height: 1086), page(height: 432), page(height: 432)]
        let layout = NotebookLayout(pages: pages)

        #expect(pages.map { layout.frame(of: $0.id)?.minY } == [0, 1110, 1566])
        #expect(layout.frame(of: pages[1].id) == CGRect(x: 0, y: 1110, width: 768, height: 432))
        #expect(layout.contentSize == CGSize(width: 768, height: 1998))
        #expect(layout.frame(of: UUID()) == nil)

        #expect(layout.page(at: 0) == pages[0].id)
        #expect(layout.page(at: 1085) == pages[0].id)
        #expect(layout.page(at: 1098) == nil) // in the gap
        #expect(layout.page(at: 1110) == pages[1].id)
        #expect(layout.page(at: 1997) == pages[2].id)
        #expect(layout.page(at: 1998) == nil)
        #expect(layout.page(at: -1) == nil)
    }

    @Test func aPageInTheTrashTakesNoRoom() throws {
        var pages = [page(height: 1086), page(height: 432), page(height: 432)]
        pages[1].deletedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let layout = NotebookLayout(pages: pages)

        #expect(layout.ids == [pages[0].id, pages[2].id])
        #expect(layout.frame(of: pages[1].id) == nil)
        #expect(layout.frame(of: pages[2].id)?.minY == 1110)
        #expect(layout.contentSize.height == 1542)
    }

    @Test func currentPageIsTheOneHoldingTheViewportCentre() throws {
        let pages = [page(height: 1086), page(height: 432), page(height: 432)]
        let layout = NotebookLayout(pages: pages)
        func current(top: CGFloat, height: CGFloat = 500) -> UUID? {
            layout.currentPage(visible: CGRect(x: 0, y: top, width: 768, height: height))
        }

        #expect(current(top: 100) == pages[0].id)  // centre 350
        #expect(current(top: 835) == pages[0].id)  // centre 1085, the last point of page 1
        #expect(current(top: 900) == pages[1].id)  // centre 1150
        #expect(current(top: 1400) == pages[2].id) // centre 1650
        // The centre is in a gap: the nearer page.
        #expect(current(top: 840) == pages[0].id)  // centre 1090: 4 from page 1, 20 from page 2
        #expect(current(top: 855) == pages[1].id)  // centre 1105

        // At either end of the notebook the student is on the first or the last page, even when
        // the pages are short and the centre of a tall screen lands on a neighbour.
        #expect(current(top: 0, height: 2400) == pages[0].id)
        #expect(current(top: -40) == pages[0].id) // the bounce above the first page
        #expect(current(top: 998, height: 1000) == pages[2].id) // centre 1498 is on page 2; the end is in view
    }

    /// Opening a notebook scrolls to the page the student left. If that scroll put another page
    /// under the centre, the notebook would open one page further every time.
    @Test func scrollingToAPageMakesItTheCurrentPage() throws {
        let pages = [page(height: 1086), page(height: 432), page(height: 432), page(height: 1086), page(height: 432)]
        let layout = NotebookLayout(pages: pages)

        for (viewport, zoom) in [(CGSize(width: 1180, height: 750), 1180.0 / 768), // landscape, fit width
                                 (CGSize(width: 820, height: 1110), 820.0 / 768),  // portrait: a slide is shorter than the screen
                                 (CGSize(width: 820, height: 1110), 4.0)] {        // zoomed in
            for page in pages {
                let y = try #require(layout.scrollY(for: page.id, zoom: zoom, viewportHeight: viewport.height))
                #expect(y >= 0)
                #expect(y <= max(0, layout.contentSize.height * zoom - viewport.height))
                let visible = CGRect(x: 0, y: y / zoom, width: viewport.width / zoom, height: viewport.height / zoom)
                #expect(layout.currentPage(visible: visible) == page.id)
            }
        }

        // A page taller than the screen shows its top edge, with half the gap above it.
        #expect(layout.scrollY(for: pages[3].id, zoom: 2, viewportHeight: 750) == 4020) // (2022 - 12) * 2
        #expect(layout.scrollY(for: pages[0].id, zoom: 2, viewportHeight: 750) == 0)
        #expect(layout.scrollY(for: UUID(), zoom: 2, viewportHeight: 750) == nil)
    }

    /// Every page of a notebook can be in the trash.
    @Test func aNotebookWithNoLivePagesHasAnEmptyLayout() throws {
        var trashed = page(height: 1086)
        trashed.deletedAt = Date(timeIntervalSince1970: 1_800_000_000)

        for layout in [NotebookLayout(pages: []), NotebookLayout(pages: [trashed])] {
            #expect(layout.ids.isEmpty)
            #expect(layout.contentSize == CGSize(width: 768, height: 0))
            #expect(layout.page(at: 10) == nil)
            #expect(layout.nearestPage(to: 10) == nil)
            #expect(layout.currentPage(visible: CGRect(x: 0, y: 0, width: 768, height: 500)) == nil)
            #expect(layout.scrollY(for: trashed.id, zoom: 1, viewportHeight: 500) == nil)
            #expect(layout.clampedY(300, zoom: 1, viewportHeight: 500) == 0)
        }
    }
}
