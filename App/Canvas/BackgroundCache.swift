import CoreGraphics
import Foundation

/// The rules of the pictures kept behind the ink: a page's paper and slide, drawn once and
/// then only moved while the student scrolls. A picture is made for a zoom step, so that it
/// is sharp anywhere in that step; which pages have one, and how much they may take together,
/// is decided here. The pictures themselves are `PageUnderlay`'s.
nonisolated enum BackgroundCache {
    /// The zoom steps: 1 is the page filling the width, 8 the closest the canvas goes.
    static let buckets = [1, 2, 4, 8]
    /// The most one picture may take, in bytes. A page that would need more is drawn as it is.
    static let largest = 72 << 20
    /// The most all the pictures of the open notebook may take together.
    static let budget = 200 << 20
    /// How many pages before and after those on screen are made ready.
    static let reach = 2

    /// The step whose pictures are sharp at `zoom`, where `fit` is the zoom at which a page
    /// fills the width: the first step that is not below it.
    static func bucket(zoom: CGFloat, fit: CGFloat) -> Int {
        guard fit > 0 else { return 1 }
        return buckets.first { CGFloat($0) >= zoom / fit - 0.01 } ?? 8
    }

    /// The pixels of a page's picture at a step, on a screen of `screenScale` pixels to the point.
    static func pixels(_ page: CGSize, fit: CGFloat, bucket: Int, screenScale: CGFloat) -> (width: Int, height: Int) {
        let density = fit * CGFloat(bucket) * screenScale
        // A whole number that arithmetic left a hair above itself is not rounded up.
        return (Int((page.width * density - 0.001).rounded(.up)), Int((page.height * density - 0.001).rounded(.up)))
    }

    static func bytes(width: Int, height: Int) -> Int { width * height * 4 }

    /// The pages to keep a picture of, the most wanted first: those on screen, then their
    /// neighbours within `reach`, the next page before the one behind. `pages` is the notebook
    /// in order, each with what its picture takes. A picture over `largest` is not made, and
    /// together they stay within `budget`.
    static func wanted(_ pages: [(id: UUID, bytes: Int)], visible: Set<UUID>, reach: Int = reach,
                       largest: Int = largest, budget: Int = budget) -> [UUID] {
        var order = pages.indices.filter { visible.contains(pages[$0].id) }
        guard let first = order.first, let last = order.last else { return [] }
        for step in stride(from: 1, through: reach, by: 1) { order += [last + step, first - step] }
        var left = budget
        var wanted: [UUID] = []
        for index in order where pages.indices.contains(index) && pages[index].bytes <= min(largest, left) {
            left -= pages[index].bytes
            wanted.append(pages[index].id)
        }
        return wanted
    }

    /// Whether a picture is kept. At the step of now (`current`): while its page is wanted.
    /// From another step: only to stand in on screen until the page's own is `ready`.
    static func keeps(page: UUID, bucket: Int, current: Int, wanted: [UUID], visible: Set<UUID>, ready: Set<UUID>) -> Bool {
        guard wanted.contains(page) else { return false }
        return bucket == current || (visible.contains(page) && !ready.contains(page))
    }
}
