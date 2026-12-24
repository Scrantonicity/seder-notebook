import Foundation
import Testing
#if canImport(UIKit)
import UIKit
#endif
@testable import SederNotebook

/// A cover is the notebook's first page.
@MainActor
struct CoverTests {
    let dir = tempDirectory()
    var store: NotebookStore { NotebookStore(directory: dir, now: { Date(timeIntervalSince1970: 1_800_000_000) }) }

    @Test func aCoverGoesFirstAndTheNotebookStillOpensOnAPageToWriteOn() throws {
        let store = store
        let made = store.create(title: "סטטיסטיקה", style: PageStyle(paper: .grid))
        let page = try #require(made.livePages.first)
        try store.setCover(.waves, tint: "#2A8C7E", in: made.id)

        let live = try #require(store.notebook(made.id)).livePages
        #expect(live.map(\.id).last == page.id)
        #expect(live.count == 2 && live[0].isCover && live[0].tint == "#2A8C7E")
        #expect(Cover(name: live[0].form) == .waves)
        #expect(store.cover(of: made.id)?.id == live[0].id)
        #expect(store.notebook(made.id)?.lastPage == page.id)
        // The next page has the paper of the notebook, not the cover's.
        #expect(PageStyle(of: live[0]).paper == .grid && PageStyle(of: live[0]).form == nil && PageStyle(of: live[0]).tint == nil)
        // An older build reads the notebook, and shows an empty page of its paper.
        let old = try #require(Build020.read(dir).notebooks.first)
        #expect(old.pages.count == 2 && old.pages[0].paper == .grid)
    }

    @Test func anotherCoverTakesThePlaceOfTheFirstWithWhatIsWrittenOnIt() throws {
        let store = store
        let id = store.create(title: "פיזיקה").id
        try store.setCover(.label, tint: "#2F5D8C", in: id)
        let first = try #require(store.cover(of: id))
        try store.setCover(.sun, tint: "#E07A4F", in: id)
        let second = try #require(store.cover(of: id))
        #expect(second.id == first.id && second.revision > first.revision)
        #expect(store.notebook(id)?.livePages.count == 2)

        // One step gives the first look back.
        let change = try #require(store.lastTrashed)
        store.takeBack(change)
        #expect(Cover(name: store.cover(of: id)?.form) == .label && store.cover(of: id)?.tint == "#2F5D8C")
    }

    @Test func aNewCoverIsTakenBackInOneStepAndAnOldOneGoesToTheTrash() throws {
        let store = store
        let id = store.create(title: "כימיה").id
        try store.setCover(.dots, tint: "#C2463F", in: id)
        let change = try #require(store.lastTrashed)
        store.takeBack(change)
        #expect(store.cover(of: id) == nil && store.notebook(id)?.livePages.count == 1)

        try store.setCover(.dots, tint: "#C2463F", in: id)
        store.setCover(nil, in: id)
        #expect(store.cover(of: id) == nil && store.notebook(id)?.livePages.count == 1)
    }

    #if canImport(UIKit)
    @Test func aPictureFillsTheCover() throws {
        let store = store
        let id = store.create(title: "אמנות").id
        let wide = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 100)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 100))
        }
        store.setCover(.picture(wide), in: id)
        let cover = try #require(store.cover(of: id)), place = try #require(cover.background?.slideRect)
        #expect(Cover(name: cover.form) == .picture)
        #expect(place.insetBy(dx: -1, dy: -1).contains(CGRect(origin: .zero, size: cover.size)))
        #expect(abs(place.midX - cover.size.width / 2) < 1)

        // A design after it leaves no picture behind.
        store.setCover(.design(.plain, tint: "#3A3A3C"), in: id)
        #expect(store.cover(of: id)?.background == nil)
    }
    #endif
}
