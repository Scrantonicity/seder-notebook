#if canImport(UIKit)
import PencilKit
import SwiftUI

/// The writing window: a strip at the bottom of the screen shows a small part of the page
/// enlarged, a frame on the page shows which part, and what is written large in the strip is
/// small, tidy writing on the page. It moves on along the line by itself, to the left for
/// Hebrew.
///
/// It holds where the window stands (`WritingWindowFrame`) and moves the three together: the
/// strip (`WritingWindowStrip`, which also puts the ink in the page's drawing), the frame on
/// the page (`WritingWindowTarget`) and the page itself, scrolled so that the frame is in view.
///
/// It opens only from the bar's "more", never by a touch on the page: a hand that rests while
/// writing could open it.
@Observable
final class WritingWindow {
    static let heightKey = "window.height"
    static let zoneKey = "window.zone"
    static let zoomKey = "window.zoom"
    /// The least height of the strip, and the most of the screen's height it may take.
    static let shortest: CGFloat = 120
    static let tallestShare: CGFloat = 0.5

    private(set) var isOpen = false
    /// Where the window stands: nil while it is closed.
    private(set) var frame: WritingWindowFrame?
    /// The height of the strip that is written in, without its keys.
    private(set) var height = Size.window

    // Made when the window first opens: most notebooks are opened to be written in on the page.
    @ObservationIgnored private(set) lazy var strip = makeStrip()
    @ObservationIgnored private lazy var target = makeTarget()
    @ObservationIgnored private weak var page: NotebookCanvasView?
    /// Where it stood when it was last closed.
    @ObservationIgnored private var last: WritingWindowFrame?
    /// Where it stood when a hand took hold of it.
    @ObservationIgnored private var held: WritingWindowFrame?

    private func makeStrip() -> WritingWindowStrip {
        let strip = WritingWindowStrip()
        strip.onSize = { [weak self] size in self?.stripSized(size) }
        strip.onZone = { [weak self] in self?.advance() }
        return strip
    }

    private func makeTarget() -> WritingWindowTarget {
        let target = WritingWindowTarget()
        target.owner = self
        return target
    }

    // MARK: Opening and closing

    /// Opens on the page the student is on: where it was, when that is on this page (on a board,
    /// when that is in view), or else at
    /// the start of the first line in view. With a tool in hand that does not write, the last
    /// pen comes to hand.
    func open(on page: NotebookCanvasView) {
        guard !isOpen, !page.systemTools, page.bounds.width > 0, let id = page.currentPage else { return }
        let settings = page.keptSettings
        height = fitted(height: CGFloat(settings.object(forKey: Self.heightKey) as? Double ?? Double(Size.window)), on: page)
        let size = CGSize(width: page.bounds.width, height: height)
        let sheets = page.sheets
        var kept: WritingWindowFrame?
        if var last, last.page == id, !page.layout.isBoard || last.rect.intersects(page.visible), last.follow(sheets) {
            last.fit(strip: size)
            kept = last
        }
        guard let frame = kept ?? WritingWindowFrame(
            sheets: sheets, on: id, visible: page.visible, strip: size,
            zoom: (settings.object(forKey: Self.zoomKey) as? Double).map { CGFloat($0) },
            zone: CGFloat(settings.object(forKey: Self.zoneKey) as? Double ?? Double(WritingWindowFrame.zoneShare))
        ) else { return }
        (self.page, self.frame, isOpen) = (page, frame, true)
        page.takePen()
        page.lend(true)
        target.lie(on: page)
        strip.begin(on: page)
        show()
        reveal()
    }

    /// Closes once the stroke under way, if there is one, is on the page.
    func close() {
        guard isOpen else { return }
        strip.whenClear { [weak self] in self?.shut() }
    }

    private func shut() {
        guard isOpen else { return }
        last = frame
        (frame, held, isOpen) = (nil, nil, false)
        strip.end()
        target.removeFromSuperview()
        target.leave()
        page?.lend(false)
    }

    // MARK: Its keys

    func advance() { move { $0.advance() } }
    func back() { move { $0.back() } }
    func newLine() { move { $0.newLine() } }

    /// To the other direction: for a formula or English, and back to Hebrew. The window stays.
    func turn() {
        move { $0.leftward.toggle() }
    }

    /// Every move goes through here. None is made while the pencil is on the strip: a key
    /// touched then was touched by the hand that writes. Between a stroke's lift and its
    /// landing the move waits for the stroke. A move `inHand` follows the finger as it is; any
    /// other is shown going there, and the page scrolls after it.
    private func move(inHand: Bool = false, _ change: @escaping (inout WritingWindowFrame) -> Void) {
        guard isOpen, !strip.writing else { return }
        strip.whenClear { [weak self] in
            guard let self, let now = frame else { return }
            var next = now
            change(&next)
            guard next != now else { return }
            frame = next
            strip.moved()
            show()
            guard !inHand else { return }
            strip.slide(from: now.origin, to: next.origin)
            reveal()
        }
    }

    // MARK: By hand

    /// A tap on the page: the window goes there.
    func move(to point: CGPoint) {
        move { $0.move(to: point) }
    }

    /// A hand takes hold of the frame, of its corner, or pinches.
    func grab() { held = frame }

    /// The width of the page that the window showed when it was taken hold of.
    var heldWidth: CGFloat? { held?.size.width }

    /// The frame follows the hand; `distance` is in the notebook's space.
    func drag(by distance: CGSize) {
        guard let held else { return }
        move(inHand: true) {
            $0 = held
            $0.move(to: CGPoint(x: held.rect.midX + distance.width, y: held.rect.midY + distance.height))
        }
    }

    /// Shows `factor` times as much of the page as when the hand took hold.
    func resize(by factor: CGFloat) {
        guard let held, factor > 0 else { return }
        move(inHand: true) {
            $0 = held
            $0.resize(zoom: held.zoom / factor)
        }
    }

    func letGo() {
        guard held != nil else { return }
        held = nil
        if let zoom = frame?.zoom { page?.keptSettings.set(Double(zoom), forKey: Self.zoomKey) }
        reveal()
    }

    /// The strip's height, by its grip.
    func setHeight(_ height: CGFloat) {
        guard isOpen, !strip.writing, let page else { return }
        self.height = fitted(height: height, on: page)
        page.keptSettings.set(Double(self.height), forKey: Self.heightKey)
        page.setNeedsLayout()
    }

    /// The zone's part of the strip's width, by its grip.
    func setZone(_ share: CGFloat) {
        move(inHand: true) { $0.zone = share }
        if let zone = frame?.zone { page?.keptSettings.set(Double(zone), forKey: Self.zoneKey) }
    }

    private func fitted(height: CGFloat, on page: NotebookCanvasView) -> CGFloat {
        guard height.isFinite else { return Size.window }
        return max(Self.shortest, min(height, page.bounds.height * Self.tallestShare))
    }

    // MARK: What the page's canvas tells

    /// How much of the canvas' bottom the open window covers.
    func covered(safeBottom: CGFloat) -> CGFloat {
        isOpen ? height + Size.field + safeBottom : 0
    }

    /// The page scrolled or zoomed, or was laid out: the frame stays on its place on the page.
    func follow() {
        guard let frame, let page else { return }
        target.show(frame, zoom: page.paper.zoomScale, offset: page.paper.contentOffset)
    }

    /// The page's drawing changed.
    func inkChanged() {
        if isOpen { strip.inkChanged() }
    }

    /// Pages were added, moved, taken away, or have other paper. When the window's page is gone
    /// it closes, and so it does when another notebook's canvas took this one's place.
    func pagesChanged(on canvas: NotebookCanvasView) {
        guard isOpen else { return }
        guard page === canvas else { return shut() }
        strip.whenClear { [weak self] in
            guard let self, var next = frame else { return }
            guard next.follow(canvas.sheets) else { return shut() }
            strip.showPages()
            frame = next
            show()
        }
    }

    /// Another tool, another choice of the same one, or who may write (a finger or only the
    /// pencil). A tool that does not write closes the window; the eraser works in it.
    func toolChanged() {
        guard isOpen, let page else { return }
        guard !page.systemTools, page.tools?.tool.worksInWindow ?? true else { return close() }
        strip.takeTool()
        page.lend(true) // PencilKit may take the page's own pen up again with a new tool
    }

    private func stripSized(_ size: CGSize) {
        guard var next = frame else { return }
        next.fit(strip: size)
        guard next != frame else { return }
        // Not from inside a layout pass: SwiftUI follows the frame.
        Task { [weak self] in
            guard let self, isOpen else { return }
            frame?.fit(strip: size)
            show()
        }
    }

    private func show() {
        guard let frame else { return }
        strip.show(frame)
        follow()
    }

    private func reveal() {
        guard let frame else { return }
        page?.reveal(frame.rect)
    }
}

extension ToolKind {
    /// The pens and the eraser. The lasso takes hold of what is on the page, so the window
    /// makes way for it.
    var worksInWindow: Bool { inkType != nil || self == .eraser }
}
#endif
