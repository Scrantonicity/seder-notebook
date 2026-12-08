import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// The pictures of page backgrounds kept behind the ink: at which zoom step one is made, for
/// which pages, and which are let go so that memory stays bounded.
@MainActor
struct BackgroundCacheTests {
    private static let megabyte = 1 << 20
    private let ids = (0..<10).map { _ in UUID() }

    /// Ten pages of `megabytes` each.
    private func pages(_ megabytes: Int) -> [(id: UUID, bytes: Int)] {
        ids.map { ($0, megabytes * Self.megabyte) }
    }

    @Test func aPictureIsMadeForTheZoomStepThatKeepsItSharp() {
        let fit: CGFloat = 1.5365 // a page filling a screen 1180 points wide
        let expected: [(CGFloat, Int)] = [
            (1, 1), (1.005, 1), (1.02, 2), (1.5, 2), (2, 2), (2.02, 4), (3.9, 4), (4, 4), (4.5, 8), (8, 8),
            (6.5, 8), // where the canvas stops on a wide screen
        ]
        for (times, bucket) in expected {
            #expect(BackgroundCache.bucket(zoom: fit * times, fit: fit) == bucket, "\(times)")
        }
        // A bounce below the page filling the width, and a canvas that has no size yet.
        #expect(BackgroundCache.bucket(zoom: fit * 0.9, fit: fit) == 1)
        #expect(BackgroundCache.bucket(zoom: 1, fit: 0) == 1)
        #expect(BackgroundCache.bucket(zoom: fit * 12, fit: fit) == 8)
    }

    @Test func aPictureHasTheScreensPixelsAtItsZoomStep() {
        // An A4 page on a screen 1180 points wide and two pixels to the point.
        let fit = 1180.0 / 768
        let one = BackgroundCache.pixels(CGSize(width: 768, height: 1086), fit: fit, bucket: 1, screenScale: 2)
        #expect(one.width == 2360)
        #expect(one.height == 3338)
        let two = BackgroundCache.pixels(CGSize(width: 768, height: 1086), fit: fit, bucket: 2, screenScale: 2)
        #expect(two.width == 4720)
        // A slide's page is low, and so is its picture.
        #expect(BackgroundCache.pixels(CGSize(width: 768, height: 432), fit: fit, bucket: 1, screenScale: 2).height == 1328)
        #expect(BackgroundCache.bytes(width: 2360, height: 3338) == 2360 * 3338 * 4)
    }

    @Test func thePagesOnScreenComeFirstThenTheirNeighboursAhead() {
        // Pages 4 and 5 are on screen: they are made first, then two pages each way, the next one first.
        let wanted = BackgroundCache.wanted(pages(10), visible: [ids[3], ids[4]], reach: 2)
        #expect(wanted == [ids[3], ids[4], ids[5], ids[2], ids[6], ids[1]])
        // At the start of the notebook there is nothing before the first page.
        #expect(BackgroundCache.wanted(pages(10), visible: [ids[0]], reach: 2) == [ids[0], ids[1], ids[2]])
        #expect(BackgroundCache.wanted(pages(10), visible: [ids[9]], reach: 1) == [ids[9], ids[8]])
        // With memory short only what is on screen is kept.
        #expect(BackgroundCache.wanted(pages(10), visible: [ids[3], ids[4]], reach: 0) == [ids[3], ids[4]])
        // Nothing on screen, nothing to keep.
        #expect(BackgroundCache.wanted(pages(10), visible: [], reach: 2).isEmpty)
    }

    @Test func thePicturesTogetherNeverPassTheBudget() {
        // 60 MB a page and room for 200: three pictures, those on screen before a neighbour.
        let wanted = BackgroundCache.wanted(pages(60), visible: [ids[3], ids[4]], reach: 2)
        #expect(wanted == [ids[3], ids[4], ids[5]])
        for megabytes in [1, 7, 31, 50, 72] {
            let kept = BackgroundCache.wanted(pages(megabytes), visible: [ids[4], ids[5], ids[6]], reach: 2)
            #expect(kept.count * megabytes * Self.megabyte <= BackgroundCache.budget, "\(megabytes)")
            #expect(kept.first == ids[4])
        }
    }

    @Test func aPageTooLargeForOnePictureIsLeftToBeDrawnAsItIs() {
        // Zoomed far in, a whole page is more pixels than one picture may hold.
        #expect(BackgroundCache.wanted(pages(73), visible: [ids[3]], reach: 2).isEmpty)
        // A low page beside it still gets its picture.
        var mixed = pages(73)
        mixed[4].bytes = 20 * Self.megabyte
        #expect(BackgroundCache.wanted(mixed, visible: [ids[3], ids[4]], reach: 1) == [ids[4]])
    }

    @Test func aPictureIsLetGoWhenItsPageIsFarOrItsZoomStepIsPast() {
        let wanted = [ids[3], ids[4], ids[5]]
        func keeps(_ page: Int, bucket: Int, ready: Set<UUID> = []) -> Bool {
            BackgroundCache.keeps(page: ids[page], bucket: bucket, current: 2, wanted: wanted, visible: [ids[3], ids[4]], ready: ready)
        }
        // At the zoom step of now: kept for the pages wanted, let go for one that is far.
        #expect(keeps(3, bucket: 2))
        #expect(keeps(5, bucket: 2))
        #expect(!keeps(8, bucket: 2))
        // From another zoom step: shown on screen until the sharp one is made, and no longer.
        #expect(keeps(3, bucket: 1))
        #expect(!keeps(3, bucket: 1, ready: [ids[3]]))
        // Off screen nobody sees it.
        #expect(!keeps(5, bucket: 1))
        #expect(!keeps(8, bucket: 1))
    }
}
