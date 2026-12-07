import CoreGraphics
import Foundation

/// Where each live page sits in the one canvas that holds the whole notebook: pages stacked
/// top to bottom with a gap between them, in logical points (768 across, before zoom).
/// ponytail: lookups walk the pages; index by y if a notebook ever holds thousands of pages.
struct NotebookLayout: Equatable {
    /// A page and its place. Equatable only: CGRect is Hashable from iPadOS 18, and a
    /// synthesised hash over it compiles for 17 and fails there.
    struct Slot: Equatable {
        let id: UUID
        let frame: CGRect
    }

    let gap: CGFloat
    /// The live pages, top to bottom.
    let slots: [Slot]

    /// `pages` in notebook order; pages in the trash take no room.
    init(pages: [Page], gap: CGFloat = 24) {
        self.gap = gap
        var y: CGFloat = 0
        var slots: [Slot] = []
        for page in pages where page.deletedAt == nil {
            slots.append(Slot(id: page.id, frame: CGRect(origin: CGPoint(x: 0, y: y), size: page.size)))
            y += page.size.height + gap
        }
        self.slots = slots
    }

    var ids: [UUID] { slots.map(\.id) }

    /// No gap under the last page. A notebook with no live pages has no height.
    var contentSize: CGSize {
        CGSize(width: PageGeometry.size.width, height: slots.last?.frame.maxY ?? 0)
    }

    func frame(of page: UUID) -> CGRect? {
        slots.first { $0.id == page }?.frame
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
