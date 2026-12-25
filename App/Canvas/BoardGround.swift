import UIKit

/// The ground of a board behind the ink: its dots or lines, and the text, pictures and figures
/// that lie on it.
///
/// A board is too large for one picture, so it is drawn in squares, off the main actor: those on
/// screen and a little around it (`Board.tiles`). A scroll step only moves them. When the zoom
/// passes a step, the squares of the step before stay under the new ones until all of those are there.
final class BoardGround {
    /// A square of the board as it was drawn, with what lay on it.
    private struct Tile {
        let look: Page
        let elements: [PageElement]
        let step: Int
        let frame: CGRect
        let image: CGImage
    }

    /// The view the squares are in, and what they are made of.
    private unowned let host: PageUnderlay
    private let renderer: BackgroundRenderer
    private var page: Page?

    private var tiles: [UUID: Tile] = [:]
    private var layers: [UUID: CALayer] = [:]
    private var tasks: [UUID: Task<Void, Never>] = [:]
    /// Those the last making of failed, for want of memory: not tried again until something changes.
    private var failed: Set<UUID> = []
    /// The squares of now, and whether they were asked for since something changed.
    private var needed: [NotebookLayout.Slot] = []
    private var step = 0
    private var isPlanned = false

    init(host: PageUnderlay, renderer: BackgroundRenderer) {
        (self.host, self.renderer) = (host, renderer)
    }

    /// For the tests.
    var held: Int { tiles.count }

    func show(_ page: Page?) {
        self.page = page
        changed()
        if page == nil { clear() }
    }

    func changed() {
        failed.removeAll()
        isPlanned = false
    }

    /// The system asks for memory: what is on screen is made again, and nothing else is kept.
    func clear() {
        tasks.values.forEach { $0.cancel() }
        layers.values.forEach { $0.removeFromSuperlayer() }
        (tiles, layers, needed, isPlanned) = ([:], [:], [], false)
    }

    /// Whether every square on screen shows what lies on it now.
    var isCurrent: Bool {
        isPlanned && needed.allSatisfy { failed.contains($0.id) || isCurrent($0) }
    }

    private func isCurrent(_ slot: NotebookLayout.Slot) -> Bool {
        guard let tile = tiles[slot.id], let page else { return false }
        return tile.look == page.look && tile.elements == elements(in: slot.frame, of: page)
    }

    /// Puts the squares where the board is now. `visible` is the part of the canvas on screen.
    func place(over visible: CGRect, offset: CGPoint, zoom: CGFloat) {
        guard page != nil, zoom > 0, visible.width > 0, visible.height > 0 else { return }
        let step = Board.step(zoom: zoom), now = Board.tiles(over: visible, step: step)
        if !isPlanned || now.map(\.id) != needed.map(\.id) {
            (self.step, needed, isPlanned) = (step, now, true)
            plan()
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, tile) in tiles {
            let layer = layers[id] ?? newLayer(id, step: tile.step)
            layer.zPosition = tile.step == step ? 0 : -1
            if layer.contents as AnyObject? !== tile.image { layer.contents = tile.image }
            layer.frame = CGRect(x: tile.frame.minX * zoom - offset.x, y: tile.frame.minY * zoom - offset.y,
                                 width: tile.frame.width * zoom, height: tile.frame.height * zoom)
        }
        for (id, layer) in layers where tiles[id] == nil {
            layer.removeFromSuperlayer()
            layers[id] = nil
        }
        CATransaction.commit()
    }

    private func newLayer(_ id: UUID, step: Int) -> CALayer {
        let made = CALayer()
        made.isOpaque = true
        host.layer.addSublayer(made)
        layers[id] = made
        return made
    }

    /// Lets go of the squares that are no longer needed, and has the missing ones made.
    private func plan() {
        let ids = Set(needed.map(\.id)), isWhole = needed.allSatisfy { tiles[$0.id] != nil || failed.contains($0.id) }
        // One of another step stands in where a new one is still to come.
        let around = needed.reduce(CGRect.null) { $0.union($1.frame) }
        tiles = tiles.filter { ids.contains($0.key) || (!isWhole && $0.value.step != step && $0.value.frame.intersects(around)) }
        for (id, task) in tasks where !ids.contains(id) { task.cancel() }
        for slot in needed where tasks[slot.id] == nil && !failed.contains(slot.id) && !isCurrent(slot) { make(slot) }
    }

    private func make(_ slot: NotebookLayout.Slot) {
        guard let page else { return }
        let look = page.look, step = step, drawn = elements(in: slot.frame, of: page), media = host.media
        let side = Int((slot.frame.width * Board.density(step: step, screenScale: max(1, host.traitCollection.displayScale))).rounded(.up))
        let part = slot.frame.offsetBy(dx: -Board.middle.x, dy: -Board.middle.y)
        tasks[slot.id] = Task { [weak self, renderer] in
            let outcome = await renderer.picture(look, source: nil, elements: drawn, media: media, width: side, height: side, part: part)
            guard let self else { return }
            tasks[slot.id] = nil
            if needed.contains(where: { $0.id == slot.id }) {
                switch outcome {
                case .made(let image): tiles[slot.id] = Tile(look: look, elements: drawn, step: step, frame: slot.frame, image: image)
                case .failed: failed.insert(slot.id)
                case .notWanted: break
                }
            }
            isPlanned = false // choose again: the board may have changed meanwhile, or a stand-in can go
            host.groundChanged()
        }
    }

    /// What reaches into a square.
    private func elements(in frame: CGRect, of page: Page) -> [PageElement] {
        let part = frame.offsetBy(dx: -Board.middle.x - PageElement.farthest, dy: -Board.middle.y - PageElement.farthest)
        let reach = CGRect(origin: part.origin, size: CGSize(width: frame.width + 2 * PageElement.farthest, height: frame.height + 2 * PageElement.farthest))
        return host.elements(page.id).filter { ElementGeometry.bounds(of: $0).intersects(reach) }
    }
}
