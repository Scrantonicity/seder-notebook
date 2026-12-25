import CoreGraphics
import Foundation
import PencilKit

/// Where each live page sits in the one canvas that holds the whole notebook: pages stacked
/// top to bottom with a gap between them, in logical points (768 across, before zoom).
/// ponytail: lookups walk the pages; index by y if a notebook ever holds thousands of pages.
nonisolated struct NotebookLayout: Equatable {
    /// A page and its place. Equatable only: CGRect is Hashable from iPadOS 18, and a
    /// synthesised hash over it compiles for 17 and fails there.
    struct Slot: Equatable {
        let id: UUID
        let frame: CGRect
        /// Where the page's own space begins: its top left corner, and on a board the middle.
        let origin: CGPoint

        init(id: UUID, frame: CGRect, origin: CGPoint? = nil) {
            (self.id, self.frame, self.origin) = (id, frame, origin ?? frame.origin)
        }
    }

    let gap: CGFloat
    /// The live pages, top to bottom.
    let slots: [Slot]

    /// `pages` in notebook order; pages in the trash take no room.
    init(pages: [Page], gap: CGFloat = 24) {
        self.gap = gap
        let live = pages.filter { $0.deletedAt == nil }
        if live.count == 1, live[0].isBoard {
            slots = [Slot(id: live[0].id, frame: CGRect(x: 0, y: 0, width: Board.side, height: Board.side), origin: Board.middle)]
            return
        }
        var y: CGFloat = 0
        var slots: [Slot] = []
        for page in live {
            slots.append(Slot(id: page.id, frame: CGRect(origin: CGPoint(x: 0, y: y), size: page.size)))
            y += page.size.height + gap
        }
        self.slots = slots
    }

    var ids: [UUID] { slots.map(\.id) }

    /// The one page has no edge.
    var isBoard: Bool { slots.count == 1 && slots[0].frame.width == Board.side }

    /// No gap under the last page. A notebook with no live pages has no height.
    var contentSize: CGSize {
        CGSize(width: isBoard ? Board.side : PageGeometry.size.width, height: slots.last?.frame.maxY ?? 0)
    }

    func frame(of page: UUID) -> CGRect? {
        slots.first { $0.id == page }?.frame
    }

    /// Where the page's own space begins on the canvas.
    func origin(of page: UUID) -> CGPoint? {
        slots.first { $0.id == page }?.origin
    }

    /// The page at height `y`; nil in a gap and outside the notebook.
    func page(at y: CGFloat) -> UUID? {
        slots.first { $0.frame.minY <= y && y < $0.frame.maxY }?.id
    }

    /// The page at `y`, or the one closest to it: what a stroke drawn in a gap belongs to.
    /// Nil only when there are no pages.
    func nearestPage(to y: CGFloat) -> UUID? {
        guard y.isFinite else { return slots.first?.id }
        return slots.min { distance(from: y, to: $0.frame) < distance(from: y, to: $1.frame) }?.id
    }

    /// The page a stroke lies on.
    func page(of stroke: PKStroke) -> UUID? { nearestPage(to: stroke.renderBounds.midY) }

    /// The page the student is on: the one holding the centre of `visible` (the part of the
    /// notebook on screen, in logical points), else the nearest. With the top of the notebook
    /// in view it is the first page and with the end in view the last, so short pages on a
    /// tall screen still count from 1 to N.
    func currentPage(visible: CGRect) -> UUID? {
        if visible.minY <= 0.5 { return slots.first?.id }
        if visible.maxY >= contentSize.height - 0.5 { return slots.last?.id }
        return nearestPage(to: visible.midY)
    }

    /// The vertical scroll offset that brings `page` on screen and makes it the current page:
    /// its top edge with half a gap above it, or the whole page centred when it is shorter
    /// than the screen. `zoom` is the canvas' zoom scale, `viewportHeight` its height on screen.
    func scrollY(for page: UUID, zoom: CGFloat, viewportHeight: CGFloat) -> CGFloat? {
        guard let frame = frame(of: page), zoom > 0 else { return nil }
        let visibleHeight = viewportHeight / zoom
        let top = frame.height + gap <= visibleHeight ? frame.midY - visibleHeight / 2 : frame.minY - gap / 2
        return clampedY(top, zoom: zoom, viewportHeight: viewportHeight)
    }

    /// The scroll offset that puts `top` (logical points) at the top of the screen, kept
    /// between the start and the end of the notebook.
    func clampedY(_ top: CGFloat, zoom: CGFloat, viewportHeight: CGFloat) -> CGFloat {
        guard zoom > 0 else { return 0 }
        let last = max(0, contentSize.height - viewportHeight / zoom)
        return min(max(0, top), last) * zoom
    }

    private func distance(from y: CGFloat, to frame: CGRect) -> CGFloat {
        max(frame.minY - y, y - frame.maxY, 0)
    }
}
