import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// The notebooks open in a window: tabs, two sides, and the line between them.
struct OpenNotebooksTests {
    private let a = UUID()
    private let b = UUID()
    private let c = UUID()

    private func two() -> OpenNotebooks {
        var open = OpenNotebooks()
        open.open(a)
        open.open(b, on: .left)
        return open
    }

    @Test func oneIsOpenedInThePlaceOfAnotherAndBothKeepATab() {
        var open = OpenNotebooks()
        open.open(a)
        let first = open.here?.id
        open.open(a) // a second tap on the same card
        #expect(open.here?.id == first)
        open.open(b)
        #expect(open.sides.map(\.notebook) == [b] && open.tabs == [a, b])
        open.leave()
        #expect(open.here == nil && open.tabs == [a, b])
    }

    @Test func aTabOpensOnThePageItWasLeftOn() throws {
        var open = OpenNotebooks()
        let page = UUID()
        open.open(a)
        open.turned(to: page, in: try #require(open.here).id)
        open.go(to: b)
        #expect(open.here?.page == nil)
        open.go(to: a)
        #expect(open.here?.page == page)
        // From the library a notebook opens where it was left last, in any window.
        open.leave()
        open.open(a)
        #expect(open.here?.page == nil)
    }

    @Test func aSecondNotebookOpensAtTheEdgeThatWasChosen() {
        var open = two()
        #expect(open.sides.map(\.notebook) == [a, b] && open.active == 1 && !open.stacked)
        // Two at most: the one at that edge gives its place, and the other is not touched.
        let stays = open.sides[1].id
        open.open(c, on: .right)
        #expect(open.sides.map(\.notebook) == [c, b] && open.sides[1].id == stays && open.active == 0)
        open.open(a, on: .bottom)
        #expect(open.sides.map(\.notebook) == [c, a] && open.stacked && open.tabs == [a, b, c])
    }

    @Test func theSameNotebookOpensBesideItselfOnThePageOnScreen() throws {
        var open = OpenNotebooks()
        let page = UUID()
        open.open(a)
        open.turned(to: page, in: try #require(open.here).id)
        open.open(a, on: .left)
        #expect(open.sides.map(\.notebook) == [a, a] && open.sides.map(\.page) == [page, page] && open.tabs == [a])
        #expect(open.sides[0].id != open.sides[1].id)
        open.closeTab(a)
        #expect(open.sides.isEmpty && open.tabs.isEmpty)
    }

    @Test func theTwoChangePlacesAndEachKeepsItsCanvas() {
        var open = two()
        let ids = open.sides.map(\.id)
        open.swap()
        #expect(open.sides.map(\.id) == ids.reversed() && open.here?.notebook == b)
        open.close(ids[1])
        #expect(open.sides.map(\.id) == [ids[0]] && open.here?.notebook == a && open.tabs == [a, b])
    }

    @Test func aNotebookThatIsOnTheOtherSideIsGoneToAndNotOpenedAgain() {
        var open = two()
        open.go(to: a)
        #expect(open.active == 0 && open.sides.map(\.notebook) == [a, b])
    }

    @Test func aClosedTabLeavesTheOneBesideIt() {
        var open = OpenNotebooks()
        for one in [a, b, c] { open.open(one) }
        open.closeTab(c)
        #expect(open.here?.notebook == b && open.tabs == [a, b])
        open.keep(only: [a])
        #expect(open.here?.notebook == a && open.tabs == [a])
        open.keep(only: [])
        #expect(open == { var none = OpenNotebooks(); none.leave(); return none }())
    }

    @Test func aNotebookThatIsDeletedFromTheLibraryIsForgotten() {
        var open = two()
        open.leave()
        open.keep(only: [b])
        #expect(open.tabs == [b] && open.sides.isEmpty, "nothing opens by itself")
        open.back(to: b)
        #expect(open.sides.map(\.notebook) == [b])
    }

    @Test func manyTabsLoseTheOldestAndNeverOneOnScreen() {
        var open = two()
        for _ in 0..<12 { open.go(to: UUID()) }
        #expect(open.tabs.count == OpenNotebooks.mostTabs && open.tabs.first == a)
        #expect(Set(open.sides.map(\.notebook)).isSubset(of: open.tabs))
    }

    @Test func filesThatArriveGiveBothBack() {
        var open = two()
        let sides = open.sides
        open.leave()
        open.back(to: b)
        #expect(open.sides == sides && open.here?.notebook == b)
    }

    @Test func aWindowTooNarrowForTheChoiceHasItTheOtherWayOrOneAtATime() {
        var open = two()
        #expect(open.arrangement(in: CGSize(width: 1180, height: 800)) == .row)
        #expect(open.arrangement(in: CGSize(width: 590, height: 800)) == .column)
        #expect(open.arrangement(in: CGSize(width: 590, height: 500)) == .one)
        open.turn()
        #expect(open.arrangement(in: CGSize(width: 820, height: 1160)) == .column)
        #expect(open.arrangement(in: CGSize(width: 1180, height: 500)) == .row)
        open.close(open.sides[0].id)
        #expect(open.arrangement(in: CGSize(width: 1180, height: 800)) == .one)
    }

    @Test func theLineStopsAtItsPlacesOnly() {
        var open = two()
        #expect(open.share(of: 1200) == 600)
        open.settle(at: 420, of: 1200)
        #expect(open.share(of: 1200) == 400)
        // Too narrow for a third: the middle, and a third again once there is room.
        #expect(open.share(of: 820) == 410)
        open.step(1, along: 1200)
        #expect(open.share(of: 1200) == 600)
        open.step(1, along: 1200)
        open.step(1, along: 1200)
        #expect(open.share(of: 1200) == 800)
    }

    @Test func aNotebookLetGoOnThePageOpensAtTheNearestEdge() {
        let size = CGSize(width: 1000, height: 800)
        #expect(OpenNotebooks.edge(at: CGPoint(x: 950, y: 400), in: size) == .right)
        #expect(OpenNotebooks.edge(at: CGPoint(x: 100, y: 400), in: size) == .left)
        #expect(OpenNotebooks.edge(at: CGPoint(x: 500, y: 30), in: size) == .top)
        #expect(OpenNotebooks.edge(at: CGPoint(x: 500, y: 780), in: size) == .bottom)
    }

    /// The pages do not vanish while the window goes back to the library.
    @Test func whatIsLeftIsStillShownOnItsWayOut() {
        var open = two()
        let (shown, front) = (open.shown, open.front)
        open.leave()
        #expect(open.sides.isEmpty && open.here == nil)
        #expect(open.shown == shown && open.front == front)
        #expect(open.arrangement(in: CGSize(width: 1180, height: 800)) == .row)
    }

    @Test func aWindowIsPutBackAsItWas() throws {
        var open = two()
        open.looked(at: Sight(page: UUID(), zoom: 2.75, x: 300.5, y: 410), in: try #require(open.here).id)
        #expect(open.here?.sight != nil && OpenNotebooks(kept: open.kept) == open)
        // Opened from the library it is a page as wide as the screen again.
        open.leave()
        open.open(b)
        #expect(open.here?.notebook == b && open.here?.sight == nil)
        #expect(OpenNotebooks(kept: Data("{".utf8)) == OpenNotebooks())
    }

    /// As the builds before the place on the page was kept wrote it.
    @Test func aWindowKeptByAnOlderBuildIsPutBack() throws {
        let kept = """
        {"tabs":["6E4C1D5A-0C55-4E0B-9C0E-0C4E1B2A7D11"],"active":0,"stacked":false,"ratio":0.5,"left":[],"before":[],
         "sides":[{"id":"0B0C2D2E-58A4-4F7E-8F3B-5D1B0C9A6E22","notebook":"6E4C1D5A-0C55-4E0B-9C0E-0C4E1B2A7D11",
                   "page":"A1B2C3D4-58A4-4F7E-8F3B-5D1B0C9A6E33"}]}
        """
        let side = try #require(OpenNotebooks(kept: Data(kept.utf8)).here)
        #expect(side.page?.uuidString == "A1B2C3D4-58A4-4F7E-8F3B-5D1B0C9A6E33" && side.sight == nil)
    }

    // MARK: The list that asks for a second notebook

    @Test(arguments: [(CGSize(width: 1180, height: 820), false), (CGSize(width: 820, height: 1180), true)])
    func aTapInTheListThatAsksOpensBesideTheOneInUse(size: CGSize, stacked: Bool) {
        var open = OpenNotebooks()
        open.open(a)
        let stays = open.here?.id
        open.choose(b, beside: true, in: size)
        // The one in use stays where it is, at the right or above; the chosen one is in hand.
        #expect(open.sides.map(\.notebook) == [a, b] && open.sides[0].id == stays && open.here?.notebook == b)
        #expect(open.stacked == stacked && open.arrangement(in: size) == (stacked ? .column : .row))
    }

    @Test func theNotebookInUseCanBeChosenToo() throws {
        var open = OpenNotebooks()
        let page = UUID()
        open.open(a)
        open.turned(to: page, in: try #require(open.here).id)
        open.choose(a, beside: true, in: CGSize(width: 1180, height: 820))
        #expect(open.sides.map(\.notebook) == [a, a] && open.sides.map(\.page) == [page, page] && open.tabs == [a])
    }

    @Test func aTapInTheListThatDoesNotAskGoesToTheNotebook() {
        let size = CGSize(width: 1180, height: 820)
        var one = OpenNotebooks()
        one.open(a)
        one.choose(b, beside: false, in: size)
        #expect(one.sides.map(\.notebook) == [b] && one.tabs == [a, b])
        // With two open already there is no third: it takes the place of the one in use.
        for asks in [true, false] {
            var open = two()
            open.choose(c, beside: asks, in: size)
            #expect(open.sides.map(\.notebook) == [a, c])
            open.choose(a, beside: asks, in: size)
            #expect(open.sides.map(\.notebook) == [a, c] && open.here?.notebook == a)
        }
    }

    @Test func theOfferIsThereWhereTwoHaveRoom() {
        for (width, height) in [(1180.0, 820.0), (820, 1180), (590, 820), (400, 820), (640, 500)] {
            #expect(OpenNotebooks.hasRoom(in: CGSize(width: width, height: height)))
        }
        #expect(!OpenNotebooks.hasRoom(in: CGSize(width: 400, height: 639)) && !OpenNotebooks.hasRoom(in: .zero))
        // Where it is offered, both are then seen.
        for width in stride(from: 320.0, through: 1400, by: 20) {
            for height in stride(from: 320.0, through: 1400, by: 20) {
                let size = CGSize(width: width, height: height)
                guard OpenNotebooks.hasRoom(in: size) else { continue }
                var open = OpenNotebooks()
                open.open(a)
                open.choose(b, beside: true, in: size)
                #expect(open.arrangement(in: size) != .one, "\(size)")
            }
        }
    }

    /// At every width, with every number of tools: the way back, the key, the box and the capsule lie
    /// in a row with room between them.
    @MainActor @Test func theKeyAndTheBoxNeverMeet() {
        for width in stride(from: 320.0, through: 1400, by: 1) {
            let area = CGSize(width: width, height: 820)
            for tools in 1...12 {
                for adding in 2...4 where OpenNotebooks.keyFits(in: area, box: (tools, adding)) {
                    let box = ToolBarLayout(dock: .top, size: OpenNotebooks.beside(theKeyIn: area), tools: tools, adding: adding)
                    let row = 2 * ToolBarLayout.height + box.length + ToolBarLayout.capsule(4) + 4 * ToolBarLayout.edge
                    #expect(row <= width, "\(width) \(tools) \(adding)")
                    #expect(box.adds >= min(adding, 3) && box.tools >= min(tools, 3))
                }
            }
        }
    }

    @MainActor @Test func theKeyIsThereWhereverItHasRoom() {
        func key(_ width: CGFloat, box: Bool) -> Bool { OpenNotebooks.keyFits(in: CGSize(width: width, height: 820), box: box ? (6, 3) : nil) }
        #expect(key(1180, box: true) && key(820, box: true) && !key(590, box: true)) // in the menu there
        #expect(key(590, box: false) && !key(400, box: false))
    }

    // MARK: A notebook that went to the trash

    @Test func theOtherHalfHasTheScreen() {
        for gone in [a, b] {
            for active in [a, b] {
                var open = two()
                open.go(to: active)
                let stays = open.sides.first { $0.notebook != gone }
                open.keep(only: Set([a, b, c]).subtracting([gone]))
                #expect(open.sides == [stays].compactMap { $0 } && open.here == stays && !open.tabs.contains(gone))
            }
        }
    }

    @Test func inBothHalvesItLeavesTheLibrary() {
        var open = OpenNotebooks()
        open.open(a)
        open.open(a, on: .left)
        open.keep(only: [b])
        #expect(open.shown.isEmpty && open.tabs.isEmpty)
        open.back(to: b)
        #expect(open.sides.map(\.notebook) == [b])
    }

    @Test func aloneItGivesTheScreenToTheTabBesideIt() {
        var open = OpenNotebooks()
        for notebook in [a, b, c] { open.go(to: notebook) }
        open.go(to: b)
        open.keep(only: [a, c])
        #expect(open.here?.notebook == c && open.tabs == [a, c])
    }

    /// The tabs are kept while their row is hidden, and the student does not know of them.
    @Test func aloneWithNoRowOfTabsItLeavesTheLibrary() {
        var open = OpenNotebooks()
        open.open(a)
        open.leave()
        for notebook in [b, c] { open.go(to: notebook) }
        open.keep(only: [a, b], rowShown: false)
        // Nor are the pages of `a`, which was open before the library, seen on the way there.
        #expect(open.sides.isEmpty && open.shown.isEmpty && open.tabs == [a, b])
        // One that goes while another is on the screen changes nothing there.
        open.go(to: a)
        open.keep(only: [a], rowShown: false)
        #expect(open.here?.notebook == a && open.tabs == [a])
    }

    @Test func withNoRowOfTabsTheOtherHalfStillHasTheScreen() {
        var open = two()
        let stays = open.sides[0]
        open.keep(only: [a], rowShown: false)
        #expect(open.sides == [stays] && open.here == stays)
    }
}
