import CoreGraphics
import Foundation
import PencilKit

/// The canvas holds the whole notebook as one drawing; on disk every page keeps its own.
/// A stroke belongs to the page under the centre of its bounds (in a gap, the nearest page),
/// and is stored in that page's own space, so it follows its page when pages move.
nonisolated enum StrokeSplitter {
    /// The pages' drawings as one, each moved to its page's place in `layout`.
    /// Drawings of pages that are not in the layout are left out.
    static func merge(_ drawings: [UUID: PKDrawing], layout: NotebookLayout) -> PKDrawing {
        PKDrawing(strokes: layout.slots.flatMap { slot in
            moved(drawings[slot.id]?.strokes ?? [], by: slot.origin)
        })
    }

    /// The canvas' drawing per page. Every page of the layout has a key, with an empty drawing
    /// when it holds no ink. Every stroke lands on exactly one page.
    static func split(_ drawing: PKDrawing, layout: NotebookLayout) -> [UUID: PKDrawing] {
        InkLedger(layout: layout).split(drawing)
    }

    fileprivate static func moved(_ strokes: [PKStroke], by offset: CGPoint) -> [PKStroke] {
        strokes.map { stroke in
            var stroke = stroke
            stroke.transform = stroke.transform.concatenating(CGAffineTransform(translationX: offset.x, y: offset.y))
            return stroke
        }
    }
}

/// What the canvas remembers between saves: the page each stroke is on, and what every page
/// held when it was last read from the store or given to it. From that a save finds the pages
/// that changed without writing, or even serialising, the rest. "On disk" below is the store's
/// side: the page's file, or ink the store holds until it can write it, in the order it was given.
///
/// Strokes are compared by a fingerprint of what PencilKit shows of them, not by the bytes of
/// `dataRepresentation()`: those carry an id of the drawing itself, so two drawings with the
/// same strokes never give the same bytes, and serialising every page costs about 13 ms per
/// 1000 strokes (measured, 8.12.2026).
/// ponytail: every stroke is fingerprinted on every save, about 2 ms per 1000 strokes, so in a
/// long notebook (`isLong`) that is done away from the main thread. Everything is compared, also
/// there: whatever changed a stroke, on whatever page, is found without anyone telling of it.
nonisolated struct InkLedger {
    /// One page to write.
    struct Change {
        let page: UUID
        /// The page's ink, in the page's own space.
        let drawing: PKDrawing
        fileprivate let prints: [Int]
    }

    /// What a comparison found: the writes, in order, and the page each stroke is on now.
    struct Found {
        let changes: [Change]
        fileprivate let home: [Int: UUID]
    }

    /// More strokes than are compared between two frames.
    static let many = 1000

    private(set) var layout: NotebookLayout
    /// Fingerprint → page. A stroke nothing has touched stays on its page.
    private var home: [Int: UUID] = [:]
    /// Per page, its strokes' fingerprints in order, as they are on disk.
    private var saved: [UUID: [Int]] = [:]
    /// Per page, the ink that is on disk, stroke for stroke with `saved`. Kept so that a write
    /// can go on holding a stroke that left the page (it shares its points with the canvas).
    private var onDisk: [UUID: PKDrawing] = [:]
    /// False when what is on disk is not known: then every page that holds ink counts as changed.
    private var known = false

    /// A ledger that remembers nothing: strokes go to the page under their centre.
    init(layout: NotebookLayout) {
        self.layout = layout
    }

    /// The ledger of a notebook that was just put on the canvas. `drawings` are the pages as
    /// read from disk, and `canvas` is what the canvas holds after it was given their merge:
    /// the same strokes in the same order, so each is matched to its page by its position.
    init(_ drawings: [UUID: PKDrawing], layout: NotebookLayout, canvas: PKDrawing) {
        self.layout = layout
        let strokes = canvas.strokes
        var home: [Int: UUID] = [:]
        var saved: [UUID: [Int]] = [:]
        var next = 0
        for slot in layout.slots {
            let end = next + (drawings[slot.id]?.strokes.count ?? 0)
            guard end <= strokes.count else { return } // not the merge: nothing is known
            let prints = strokes[next..<end].map(Self.fingerprint)
            for print in prints { home[print] = slot.id }
            saved[slot.id] = prints
            next = end
        }
        guard next == strokes.count else { return }
        self.home = home
        self.saved = saved
        onDisk = drawings
        known = true
    }

    /// The writes that bring the disk up to date, in order. Only pages whose ink is not what
    /// is on disk are written. A stroke that moved to another page must be on disk there before
    /// it leaves the file of its old page, so that a write that fails midway leaves it twice and
    /// never nowhere. So the writes come in two rounds: first every page that gained strokes,
    /// then every page that only lost some. A page that both gained and lost while another page
    /// gained too (a drag across three pages, two pages that trade strokes) is written twice:
    /// in the first round still holding what left it, in the second without. Call `didSave`
    /// for each change the store took, in this order.
    mutating func changed(in drawing: PKDrawing) -> [Change] {
        let found = find(in: drawing)
        take(found)
        return found.changes
    }

    /// True when the pen would wait for `changed` on the main thread.
    var isLong: Bool { home.count > Self.many }

    /// What `changed` says, found away from the main thread. The ledger remembers nothing of it
    /// before `take`, so one that is dropped on the way has changed nothing.
    @concurrent func found(in drawing: PKDrawing) async -> Found { find(in: drawing) }

    /// Goes on from what this ledger `found`. Only while no page was saved or joined since.
    mutating func take(_ found: Found) { home = found.home }

    private func find(in drawing: PKDrawing) -> Found {
        let sorted = sort(drawing)
        let pages = sorted.pages.filter { $0.value.prints != (saved[$0.key] ?? []) }
            .sorted { growth($0.key, $0.value.prints) > growth($1.key, $1.value.prints) }
        let gainers = pages.filter { !Set($0.value.prints).isSubset(of: saved[$0.key] ?? []) }.map(\.key)
        var first: [Change] = [], second: [Change] = []
        for (page, now) in pages {
            let whole = Change(page: page, drawing: pageDrawing(now.strokes, of: page), prints: now.prints)
            guard gainers.contains(page) else {
                second.append(whole)
                continue
            }
            // What the page's file holds that the page no longer does.
            let current = Set(now.prints)
            let left = zip(onDisk[page]?.strokes ?? [], saved[page] ?? []).filter { !current.contains($0.1) }
            if left.isEmpty || gainers == [page] {
                first.append(whole) // nothing left it, or nothing can have gone to another page
            } else {
                var holding = whole.drawing
                holding.append(PKDrawing(strokes: left.map(\.0)))
                first.append(Change(page: page, drawing: holding, prints: now.prints + left.map(\.1)))
                second.append(whole)
            }
        }
        return Found(changes: first + second, home: sorted.home)
    }

    mutating func didSave(_ change: Change) {
        saved[change.page] = change.prints
        onDisk[change.page] = change.drawing
    }

    // MARK: The same notebook in two places

    /// A page's ink with what was written on it while `there` did not open. What is in both is there once.
    static func both(_ there: PKDrawing, _ new: PKDrawing) -> PKDrawing {
        let known = Set(there.strokes.map(fingerprint))
        return PKDrawing(strokes: there.strokes + new.strokes.filter { !known.contains(fingerprint($0)) })
    }

    /// The canvas' drawing with a page's ink from another canvas taken in.
    struct Joined {
        let drawing: PKDrawing
        fileprivate let page: UUID
        fileprivate let theirs: PKDrawing
        /// Per stroke of `theirs`, its fingerprint, and where in `drawing` it is; nil when it was
        /// erased here and that is not written yet.
        fileprivate let prints: [Int]
        fileprivate let places: [Int?]
    }

    /// Another canvas gave the store `theirs`, the ink of `page` in the page's own space. What it
    /// added comes in, what it erased or changed goes, and what was drawn or erased here since the
    /// last save stays so. A stroke changed in both places is there twice: never lost.
    /// Nil when this canvas does not hold the page. Call `took` once the canvas has the drawing.
    func join(_ theirs: PKDrawing, on page: UUID, into drawing: PKDrawing) -> Joined? {
        guard let origin = layout.origin(of: page) else { return nil }
        let new = StrokeSplitter.moved(theirs.strokes, by: origin), prints = new.map(Self.fingerprint)
        let sorted = sort(drawing), mine = sorted.pages[page] ?? ([], [])
        let base = Set(saved[page] ?? []), here = Set(mine.prints), there = Set(prints)
        var block: [PKStroke] = [], places: [Int?] = []
        for (stroke, print) in zip(new, prints) {
            let erased = base.contains(print) && !here.contains(print)
            places.append(erased ? nil : block.count)
            if !erased { block.append(stroke) }
        }
        for (stroke, print) in zip(mine.strokes, mine.prints) where !base.contains(print) && !there.contains(print) { block.append(stroke) }
        // The page's strokes go where its first one was; those of the other pages keep their order.
        var strokes: [PKStroke] = [], at: Int?
        for stroke in drawing.strokes {
            guard sorted.home[Self.fingerprint(stroke)] == page else {
                strokes.append(stroke)
                continue
            }
            if at == nil {
                at = strokes.count
                strokes += block
            }
        }
        let start = at ?? strokes.count
        if at == nil { strokes += block }
        return Joined(drawing: PKDrawing(strokes: strokes), page: page, theirs: theirs, prints: prints, places: places.map { $0.map { $0 + start } })
    }

    /// The canvas was given `joined`, and holds `canvas` now: the other's ink is what is on disk.
    mutating func took(_ joined: Joined, canvas: PKDrawing) {
        home = sort(canvas).home
        let strokes = canvas.strokes
        let prints = zip(joined.prints, joined.places).map { print, place in place.flatMap { strokes.indices.contains($0) ? Self.fingerprint(strokes[$0]) : nil } ?? print }
        for print in prints { home[print] = joined.page }
        saved[joined.page] = prints
        onDisk[joined.page] = joined.theirs
    }

    /// What to write for `change` while ink another canvas gave the store for its page (`theirs`)
    /// is not on this canvas yet: both. Ask before `didSave`.
    func whole(_ change: Change, with theirs: PKDrawing) -> PKDrawing {
        let origin = layout.origin(of: change.page) ?? .zero
        let prints = StrokeSplitter.moved(theirs.strokes, by: origin).map(Self.fingerprint)
        let base = Set(saved[change.page] ?? []), here = Set(change.prints), there = Set(prints)
        return PKDrawing(strokes: zip(theirs.strokes, prints).filter { !base.contains($0.1) || here.contains($0.1) }.map(\.0)
            + zip(change.drawing.strokes, change.prints).filter { !base.contains($0.1) && !there.contains($0.1) }.map(\.0))
    }

    /// The canvas' drawing per page, each in its page's own space. Every page has a key.
    func split(_ drawing: PKDrawing) -> [UUID: PKDrawing] {
        Dictionary(uniqueKeysWithValues: sort(drawing).pages.map { ($0.key, pageDrawing($0.value.strokes, of: $0.key)) })
    }

    /// True when the drawing on the canvas is right for `layout` as it stands: every page that
    /// holds ink is still there, in the same place (pages were added at the end, say).
    /// Ask only when nothing is unsaved.
    func fits(_ layout: NotebookLayout) -> Bool {
        known && saved.allSatisfy { page, prints in
            prints.isEmpty || layout.frame(of: page) == self.layout.frame(of: page)
        }
    }

    /// Takes the new layout without touching the ink. Only when `fits(layout)`, and when the
    /// pages it adds hold no ink.
    mutating func move(to layout: NotebookLayout) {
        self.layout = layout
        saved = Dictionary(uniqueKeysWithValues: layout.ids.map { ($0, saved[$0] ?? []) })
    }

    private func growth(_ page: UUID, _ prints: [Int]) -> Int {
        prints.count - (saved[page]?.count ?? 0)
    }

    private func pageDrawing(_ strokes: [PKStroke], of page: UUID) -> PKDrawing {
        let origin = layout.origin(of: page) ?? .zero
        return PKDrawing(strokes: StrokeSplitter.moved(strokes, by: CGPoint(x: -origin.x, y: -origin.y)))
    }

    /// Every stroke with its page: the page it was on if nothing touched it since, else the
    /// page under its centre. Asking a stroke for its bounds is the costly part (11 µs,
    /// measured), so it is asked only of strokes that are new or changed.
    private func sort(_ drawing: PKDrawing) -> (pages: [UUID: (prints: [Int], strokes: [PKStroke])], home: [Int: UUID]) {
        var pages: [UUID: (prints: [Int], strokes: [PKStroke])] = [:]
        for slot in layout.slots { pages[slot.id] = ([], []) }
        var seen: [Int: UUID] = [:]
        for stroke in drawing.strokes {
            let print = Self.fingerprint(stroke)
            guard let page = home[print] ?? layout.nearestPage(to: stroke.renderBounds.midY) else { continue } // no pages
            seen[print] = page
            pages[page, default: ([], [])].prints.append(print)
            pages[page, default: ([], [])].strokes.append(stroke)
        }
        return (pages, seen)
    }

    /// Everything PencilKit tells about a stroke, hashed: its ink, its place, when and how it
    /// was drawn, what the eraser left of it. A stroke the student moved, recoloured, made wider or
    /// partly erased gets a new fingerprint. The path itself is taken by its length, its two ends and
    /// three points between them: a stroke that was steadied keeps all but the last three.
    private static func fingerprint(_ stroke: PKStroke) -> Int {
        var hasher = Hasher()
        hasher.combine(stroke.randomSeed)
        hasher.combine(stroke.ink.inkType)
        hasher.combine(stroke.ink.color)
        let transform = stroke.transform
        hasher.combine(transform.a)
        hasher.combine(transform.b)
        hasher.combine(transform.c)
        hasher.combine(transform.d)
        hasher.combine(transform.tx)
        hasher.combine(transform.ty)
        let path = stroke.path
        hasher.combine(path.creationDate)
        hasher.combine(path.count)
        let (first, last) = (path.first?.location, path.last?.location)
        hasher.combine(first?.x)
        hasher.combine(first?.y)
        hasher.combine(last?.x)
        hasher.combine(last?.y)
        for quarter in 1...3 where !path.isEmpty {
            let point = path[path.count * quarter / 4]
            hasher.combine(point.location.x)
            hasher.combine(point.location.y)
            hasher.combine(point.size.width) // a line made wider stays where it was
            hasher.combine(point.size.height)
        }
        for range in stroke.maskedPathRanges {
            hasher.combine(range.lowerBound)
            hasher.combine(range.upperBound)
        }
        if let mask = stroke.mask?.bounds {
            hasher.combine(mask.minX)
            hasher.combine(mask.minY)
            hasher.combine(mask.width)
            hasher.combine(mask.height)
        }
        return hasher.finalize()
    }
}
