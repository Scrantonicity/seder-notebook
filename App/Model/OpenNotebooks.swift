import CoreGraphics
import Foundation

/// Where the student looks in a notebook: how large, and at which place of which page.
nonisolated struct Sight: Codable, Equatable, Sendable {
    let page: UUID
    /// 1 is the page as wide as the screen.
    let zoom: CGFloat
    /// The place in the page's own space that is in the middle of the screen; of a page that is
    /// seen from side to side, the place at the top of the screen.
    let x, y: CGFloat
}

/// The notebooks that are open in one window: one, or two on the same screen, and the tabs of
/// those that were open before them. A value, so that a window can be put back as it was.
nonisolated struct OpenNotebooks: Codable, Equatable, Sendable {
    /// A place a notebook is shown in. Its id stays with it when the two change places, so the
    /// canvas in it is not made again; another notebook in that place is another side.
    struct Side: Codable, Equatable, Identifiable, Sendable {
        var id = UUID()
        let notebook: UUID
        /// The page the student is on here. Nil until the canvas says, and then the notebook
        /// opens where it was left last.
        var page: UUID?
        /// Where on it the student was looking when they went away. Not there in what was kept
        /// before it was.
        var sight: Sight?
    }

    /// Where the second notebook goes. The first side is the right one, and the upper one.
    enum Edge: CaseIterable, Sendable {
        case right, left, top, bottom
        var isFirst: Bool { self == .right || self == .top }
        var stacked: Bool { self == .top || self == .bottom }
    }

    /// How the sides lie: one at a time, beside each other, or one above the other.
    enum Arrangement: Equatable, Sendable { case one, row, column }

    /// The tabs a window keeps; one more takes the place of the oldest that is not on screen.
    static let mostTabs = 8
    /// No side is shorter than this: a notebook's own bar needs it.
    static let shortest: CGFloat = 320
    /// Where the line between the two stops, as the part of the first.
    static let stops = [1.0 / 3, 0.5, 2.0 / 3]

    private(set) var tabs: [UUID] = []
    private(set) var sides: [Side] = []
    /// The side the student touched last: the keys, and what is opened next, are for it.
    private(set) var active = 0
    private(set) var stacked = false
    private(set) var ratio = 0.5
    /// The page each tab was left on.
    private var left: [UUID: UUID] = [:]
    /// What was open when the window went back to the library.
    private var before: [Side] = []

    /// The side in use.
    var here: Side? { sides.indices.contains(active) ? sides[active] : sides.first }
    /// What is on the screen: while the window goes back to the library, still what was there.
    var shown: [Side] { sides.isEmpty ? before : sides }
    var front: UUID? { (shown.indices.contains(active) ? shown[active] : shown.first)?.id }
    /// The two notebooks are on the screen, whether or not there is room to see both.
    var isSplit: Bool { sides.count == 2 }

    // MARK: Opening and closing

    /// Opens a notebook in the side in use. One that is there already stays as it is.
    mutating func open(_ notebook: UUID, at page: UUID? = nil) {
        guard here?.notebook != notebook || page != nil && page != here?.page else { return }
        let side = Side(notebook: notebook, page: page)
        if sides.isEmpty { (sides, active) = ([side], 0) } else { sides[min(active, sides.count - 1)] = side }
        keepTab(notebook)
    }

    /// Goes to a notebook from its tab or from the list: to the side it is in, or, in the side in
    /// use, to the page it was left on.
    mutating func go(to notebook: UUID) {
        if let side = sides.first(where: { $0.notebook == notebook }), here?.notebook != notebook { return activate(side.id) }
        open(notebook, at: here?.notebook == notebook ? nil : left[notebook])
    }

    /// Opens a notebook at one edge of the screen, with the one in use beside it. Two at most:
    /// of two, the one that was at that edge gives its place.
    mutating func open(_ notebook: UUID, at page: UUID? = nil, on edge: Edge) {
        guard let here else { return open(notebook, at: page) }
        // The same notebook again starts on the page that is on screen.
        let side = Side(notebook: notebook, page: page ?? (here.notebook == notebook ? here.page : left[notebook]))
        let place = edge.isFirst ? 0 : 1
        if isSplit { sides[place] = side } else { sides.insert(side, at: place) }
        (active, stacked) = (place, edge.stacked)
        keepTab(notebook)
    }

    /// What a tap in the list of notebooks does. In the list that asks what to open `beside` the
    /// notebook in use it opens there, also when it is that very notebook; in any other it goes to it.
    mutating func choose(_ notebook: UUID, beside: Bool, in size: CGSize) {
        if beside, !isSplit { open(notebook, on: Self.beside(in: size)) } else { go(to: notebook) }
    }

    /// Closes one of the two; the other has the screen. Its tab stays.
    mutating func close(_ side: UUID) {
        guard isSplit else { return leave() }
        let stays = here
        sides.removeAll { $0.id == side }
        active = sides.firstIndex { $0.id == stays?.id } ?? 0
    }

    /// Closes a tab, and the notebook with it. The tab beside it is opened when nothing else is,
    /// unless the row of tabs is not `rowShown`: then the window goes to the library.
    mutating func closeTab(_ notebook: UUID, rowShown: Bool = true) {
        let place = tabs.firstIndex(of: notebook) ?? 0
        tabs.removeAll { $0 == notebook }
        left[notebook] = nil
        before.removeAll { $0.notebook == notebook }
        guard sides.contains(where: { $0.notebook == notebook }) else { return }
        let stays = here
        sides.removeAll { $0.notebook == notebook }
        active = sides.firstIndex { $0.id == stays?.id } ?? 0
        guard sides.isEmpty else { return }
        // What was open before an earlier visit to the library is not shown on the way there.
        if rowShown, !tabs.isEmpty { go(to: tabs[min(place, tabs.count - 1)]) } else { before = [] }
    }

    /// Back to the library. The tabs stay for the next notebook that is opened.
    mutating func leave() {
        if !sides.isEmpty { before = sides }
        sides = []
    }

    /// What was open before the library, when `notebook` was a part of it; or that notebook alone.
    mutating func back(to notebook: UUID) {
        guard sides.isEmpty, let place = before.firstIndex(where: { $0.notebook == notebook }) else { return open(notebook) }
        (sides, active) = (before, place)
    }

    // MARK: The two sides

    mutating func activate(_ side: UUID) {
        if let place = sides.firstIndex(where: { $0.id == side }) { active = place }
    }

    /// The two change places, and the line between them stays where it is.
    mutating func swap() {
        guard isSplit else { return }
        sides.swapAt(0, 1)
        active = 1 - active
    }

    /// From beside each other to one above the other, and back.
    mutating func turn() { stacked.toggle() }

    mutating func turned(to page: UUID, in side: UUID) {
        guard let place = sides.firstIndex(where: { $0.id == side }), sides[place].page != page else { return }
        sides[place].page = page
        left[sides[place].notebook] = page
    }

    mutating func looked(at sight: Sight?, in side: UUID) {
        guard let place = sides.firstIndex(where: { $0.id == side }), sides[place].sight != sight else { return }
        sides[place].sight = sight
    }

    /// Forgets the notebooks that are no longer there. `rowShown`: the student sees the tabs. Without
    /// them, a notebook they left some time ago does not open by itself in the place of one that went.
    mutating func keep(only live: Set<UUID>, rowShown: Bool = true) {
        for notebook in Set(tabs + (sides + before).map(\.notebook)) where !live.contains(notebook) { closeTab(notebook, rowShown: rowShown) }
        if active >= sides.count { active = 0 }
        if sides.count > 2 { sides = Array(sides.prefix(2)) }
    }

    private mutating func keepTab(_ notebook: UUID) {
        if !tabs.contains(notebook) { tabs.append(notebook) }
        while tabs.count > Self.mostTabs, let oldest = tabs.first(where: { tab in !sides.contains { $0.notebook == tab } }) {
            tabs.removeAll { $0 == oldest }
            left[oldest] = nil
        }
    }

    // MARK: The room they have

    /// Two notebooks have room in a window of `size`: beside each other, or one above the other.
    static func hasRoom(in size: CGSize) -> Bool { max(size.width, size.height) >= 2 * shortest }

    /// Where a second notebook opens when no edge was chosen: at the left in a wide window, below in a tall one.
    static func beside(in size: CGSize) -> Edge { size.width > size.height ? .left : .bottom }

    /// Beside each other or one above the other, as chosen; the other way where only that fits;
    /// and in a window too small for both, the one in use.
    func arrangement(in size: CGSize) -> Arrangement {
        guard shown.count == 2 else { return .one }
        let (row, column) = (size.width >= 2 * Self.shortest, size.height >= 2 * Self.shortest)
        if stacked ? column : !row && column { return .column }
        return row ? .row : .one
    }

    /// Where the line can stop along `length`, so that neither side is too short.
    static func stops(along length: CGFloat) -> [Double] {
        stops.filter { $0 == 0.5 || min($0, 1 - $0) * length >= shortest }
    }

    /// The first side's part of `length`: where the line was left, or the nearest place it can be.
    func share(of length: CGFloat) -> CGFloat {
        CGFloat(Self.nearest(ratio, among: Self.stops(along: length))) * length
    }

    /// The line was let go where the first side takes `share` of `length`: it goes to the nearest stop.
    mutating func settle(at share: CGFloat, of length: CGFloat) {
        guard length > 0 else { return }
        ratio = Self.nearest(Double(share / length), among: Self.stops(along: length))
    }

    /// One stop on, or back, for a line that is moved without a finger.
    mutating func step(_ way: Int, along length: CGFloat) {
        let stops = Self.stops(along: length)
        guard let now = stops.firstIndex(of: Self.nearest(ratio, among: stops)), stops.indices.contains(now + way) else { return }
        ratio = stops[now + way]
    }

    private static func nearest(_ value: Double, among stops: [Double]) -> Double { stops.min { abs($0 - value) < abs($1 - value) } ?? 0.5 }

    /// The edge nearest to `point`, where a notebook that is let go there opens.
    static func edge(at point: CGPoint, in size: CGSize) -> Edge {
        let reach: [(Edge, CGFloat)] = [(.right, (size.width - point.x) / max(size.width, 1)), (.left, point.x / max(size.width, 1)),
                                        (.top, point.y / max(size.height, 1)), (.bottom, (size.height - point.y) / max(size.height, 1))]
        return reach.min { $0.1 < $1.1 }?.0 ?? .left
    }

    // MARK: Kept with the window

    /// As it is kept, and back. What cannot be read opens the library, as a new window does.
    var kept: Data { (try? JSONEncoder().encode(self)) ?? Data() }
    init(kept: Data) { self = (try? JSONDecoder().decode(Self.self, from: kept)) ?? Self() }
    init() {}
}

extension OpenNotebooks {
    /// The key to a second notebook has room at the top of a page area, beside the way back. `box`: the
    /// tools and the keys that add in the box between the corners, when it is there. The key takes
    /// some of the box's room, and never a key that adds, or one of its last three tools.
    @MainActor static func keyFits(in area: CGSize, box: (tools: Int, adding: Int)?) -> Bool {
        let left = beside(theKeyIn: area)
        guard left.width >= ToolBarLayout.narrow else { return false }
        guard let box else { return true }
        return ToolBarLayout(dock: .top, size: left, tools: box.tools, adding: box.adding).adds >= min(box.adding, 3)
    }

    /// What the key leaves of a page area for the box.
    @MainActor static func beside(theKeyIn area: CGSize) -> CGSize { CGSize(width: area.width - ToolBarLayout.height, height: area.height) }
}
