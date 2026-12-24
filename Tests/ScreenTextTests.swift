import Foundation
import Testing
@testable import SederNotebook

/// The words and small decisions of the library, the trash, the page strip and the page manager.
@MainActor
struct ScreenTextTests {
    /// One o'clock in the afternoon, on the iPad's own clock.
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 13))!
    static let hour: TimeInterval = 3600
    static let day: TimeInterval = 24 * 3600

    private func ago(_ seconds: TimeInterval) -> Date { now.addingTimeInterval(-seconds) }

    @Test func anAgeIsSaidTheWayPeopleSayIt() {
        let expected: [(TimeInterval, String)] = [
            (0, "עכשיו"), (59, "עכשיו"), (60, "לפני דקה"), (2 * 60, "לפני שתי דקות"), (45 * 60, "לפני 45 דקות"),
            (Self.hour, "לפני שעה"), (2 * Self.hour, "לפני שעתיים"), (5 * Self.hour, "לפני 5 שעות"),
            (23 * Self.hour, "לפני 23 שעות"), // one o'clock at night is still "hours ago" at one in the afternoon
            (Self.day, "אתמול"), (36 * Self.hour, "אתמול"), // yesterday at one at night
            (2 * Self.day, "לפני יומיים"), (3 * Self.day, "לפני 3 ימים"), (6 * Self.day, "לפני 6 ימים"),
            (7 * Self.day, "לפני שבוע"), (13 * Self.day, "לפני שבוע"), (14 * Self.day, "לפני שבועיים"),
            (21 * Self.day, "לפני 3 שבועות"), (30 * Self.day, "לפני חודש"), (61 * Self.day, "לפני חודשיים"),
            (200 * Self.day, "לפני 6 חודשים"), (365 * Self.day, "לפני שנה"), (800 * Self.day, "לפני שנתיים"),
        ]
        for (seconds, words) in expected {
            #expect(Words.age(of: ago(seconds), now: now) == words, "\(seconds) seconds")
        }
        // A clock that was set back does not give an age in the future.
        #expect(Words.age(of: now.addingTimeInterval(500), now: now) == "עכשיו")
    }

    @Test func aNotebookCardSaysItsAgeAndItsPages() throws {
        var clock = ago(Self.hour)
        let store = NotebookStore(directory: tempDirectory(), now: { clock })
        let id = store.create(title: "סטטיסטיקה א · הרצאה 3").id
        #expect(Words.card(try #require(store.notebook(id)), now: now) == "לפני שעה · עמוד אחד")
        for _ in 1...3 { store.addPage(to: id) }
        #expect(Words.card(try #require(store.notebook(id)), now: now) == "לפני שעה · 4 עמודים")

        // A page in the trash is not counted, and the notebook counts as changed when it went there.
        clock = ago(Self.day)
        store.trashPages([try #require(store.notebook(id)).pages[0].id], in: id)
        #expect(Words.card(try #require(store.notebook(id)), now: now) == "אתמול · 3 עמודים")
        #expect(Words.pages(0) == "אין עמודים")
    }

    @Test func titlesCountWhatIsChosen() {
        #expect(Words.chosenPages(0) == "ניהול דפים")
        #expect(Words.chosenPages(1) == "עמוד אחד נבחר")
        #expect(Words.chosenPages(2) == "2 עמודים נבחרו")
        #expect(Words.chosenNotebooks(0) == "בחירת מחברות")
        #expect(Words.chosenNotebooks(1) == "מחברת אחת נבחרה")
        #expect(Words.chosenNotebooks(3) == "3 מחברות נבחרו")
        #expect(Words.paper(for: [3]) == "נייר לעמוד 3")
        #expect(Words.paper(for: [5, 6]) == "נייר ל־2 עמודים")
    }

    @Test func theTrashCountsDownFromThirtyDays() {
        #expect(Words.daysLeft(deletedAt: ago(60), now: now) == "נשארו 30 יום")
        #expect(Words.daysLeft(deletedAt: ago(Self.day + 60), now: now) == "נשארו 29 יום")
        #expect(Words.daysLeft(deletedAt: ago(4 * Self.day + 60), now: now) == "נשארו 26 יום")
        #expect(Words.daysLeft(deletedAt: ago(29 * Self.day + 60), now: now) == "נשאר יום אחד")
        #expect(Words.daysLeft(deletedAt: ago(31 * Self.day), now: now) == "נשאר יום אחד") // purge runs at launch
        #expect(Words.deleted(ago(8 * 60), now: now) == "היום ב־12:52")
        #expect(Words.deleted(ago(Self.day), now: now) == "אתמול")
        #expect(Words.deleted(ago(15 * Self.hour), now: now) == "לפני 15 שעות") // last night
    }

    @Test func theTrashListsNotebooksAndPagesDeletedTogether() throws {
        var clock = ago(10 * Self.day)
        let store = NotebookStore(directory: tempDirectory(), now: { clock })
        func notebook(_ title: String, pages: Int) -> (UUID, [UUID]) {
            let notebook = store.create(title: title)
            return (notebook.id, [notebook.pages[0].id] + (1..<pages).compactMap { _ in store.addPage(to: notebook.id) })
        }
        let (economics, slides) = notebook("מבוא לכלכלה הרצאה 4", pages: 9)
        let (statistics, lectures) = notebook("סטטיסטיקה א · הרצאה 3", pages: 5)
        let (draft, _) = notebook("שיטות מחקר · טיוטה", pages: 2)
        #expect(store.trashItems.isEmpty)

        clock = ago(4 * Self.day)
        store.trashPages([slides[6], slides[7]], in: economics)
        clock = ago(Self.day)
        store.trashNotebook(draft)
        clock = ago(8 * 60)
        store.trashPages([lectures[4]], in: statistics)
        // An earlier page of the same notebook, deleted at another time, is a row of its own.
        clock = ago(60)
        store.trashPages([lectures[1]], in: statistics)

        let items = store.trashItems
        #expect(items.map(\.title) == [
            "עמוד 2 מתוך סטטיסטיקה א · הרצאה 3",
            // Counted as if it alone came back: four pages are before it once page 2 is in the trash too.
            "עמוד 4 מתוך סטטיסטיקה א · הרצאה 3",
            "שיטות מחקר · טיוטה",
            "עמודים 7 ו־8 מתוך מבוא לכלכלה הרצאה 4",
        ])
        #expect(items.map { $0.details(now: now) } == [
            "נמחק היום ב־12:59 · נשארו 30 יום",
            "נמחק היום ב־12:52 · נשארו 30 יום",
            "מחברת, 2 עמודים · נמחקה אתמול · נשארו 29 יום",
            "נמחקו לפני 4 ימים · נשארו 26 יום",
        ])
        #expect(items[3].cover?.id == slides[6])
        #expect(items[2].cover?.id == store.notebook(draft)?.pages[0].id)
        #expect(Set(items.map(\.id)).count == 4)

        // "שחזור" on a row brings back all of it, each page in its place.
        store.restore(items[3])
        #expect(store.notebook(economics)?.livePages.map(\.id) == slides)
        store.restore(items[2])
        #expect(store.liveNotebooks.map(\.id).contains(draft))
        #expect(store.trashItems.map(\.id) == [lectures[1], lectures[4]])

        // Deleting a row for good removes exactly its pages.
        store.deleteForever(items[0])
        #expect(store.notebook(statistics)?.pages.map(\.id) == [lectures[0], lectures[2], lectures[3], lectures[4]])
        #expect(store.trashItems.map(\.title) == ["עמוד 4 מתוך סטטיסטיקה א · הרצאה 3"])

        // Three pages or more are counted, not listed.
        clock = ago(30)
        store.trashPages(Array(slides[0...2]), in: economics)
        #expect(store.trashItems.first?.title == "3 עמודים מתוך מבוא לכלכלה הרצאה 4")
        #expect(store.lastError == nil)
    }

    @Test func theWayBackIsOfferedUntilTheStudentMovesOn() {
        let (one, two, three, four) = (UUID(), UUID(), UUID(), UUID())
        var jump = JumpBack()
        jump.pageChanged(to: two) // plain scrolling offers nothing
        #expect(jump.origin == nil)

        // From page 3 to page 1: the canvas scrolls past page 2 on its way.
        jump.jump(from: three, to: one)
        #expect(jump.origin == three)
        jump.pageChanged(to: two)
        #expect(jump.origin == three)
        jump.pageChanged(to: one)
        #expect(jump.origin == three)
        // A look at another page from there still leads back to page 3.
        jump.jump(from: one, to: four)
        jump.pageChanged(to: two)
        jump.pageChanged(to: four)
        #expect(jump.origin == three)
        // Scrolling on by hand: the student is somewhere new, the offer goes.
        jump.pageChanged(to: three)
        #expect(jump == JumpBack())

        // Jumping back to where one came from is going back.
        jump.jump(from: three, to: one)
        jump.pageChanged(to: one)
        jump.jump(from: one, to: three)
        #expect(jump.origin == nil)

        // A tap on the page one is already on is no jump, before or after another.
        jump.jump(from: two, to: two)
        #expect(jump.origin == nil)
        jump.jump(from: three, to: one)
        jump.pageChanged(to: one)
        jump.jump(from: one, to: one)
        #expect(jump.origin == three)
        jump.pageChanged(to: two)
        #expect(jump.origin == nil)
        jump.jump(from: nil, to: one) // a notebook with no page on screen yet
        #expect(jump.origin == nil)
    }

    @Test func thePageKeepsAtLeast85PercentBesideTheStrip() {
        #expect(PageLayout.stripWidth(in: 1180) == 168)
        #expect(PageLayout.stripWidth(in: 820) == 123)
        for total in stride(from: CGFloat(320), through: 1400, by: 7) {
            #expect(total - PageLayout.stripWidth(in: total) >= total * 0.85, "\(total)")
        }
    }

    @Test func theDeskShowsAtBothSidesOfThePageAndThePageGrowsWithTheScreen() {
        // The widths the screens were drawn at: on its side, upright, beside another app, beside the strip.
        #expect(PageLayout.margin(in: 1180) == 88)
        #expect(PageLayout.margin(in: 820) == 32)
        #expect(PageLayout.margin(in: 590) == 20)
        #expect(PageLayout.margin(in: 1012) == 56)
        #expect(PageLayout.margin(in: 0) == 0)
        var page: CGFloat = 0
        for width in stride(from: CGFloat(200), through: 1500, by: 9) {
            let margin = PageLayout.margin(in: width)
            #expect(margin > 0 && width - 2 * margin >= width * 0.8, "\(width)")
            #expect(margin.truncatingRemainder(dividingBy: 4) == 0, "\(width)")
            #expect(width - 2 * margin > page, "\(width)") // a wider screen never shows a smaller page
            page = width - 2 * margin
        }
    }

    @Test func theLibrarysCardsFillTheRowInEveryWindow() {
        // Beside the side bar: an iPad upright and on its side. Without it: a narrow window.
        #expect(LibraryGrid(width: 490).columns == 3)
        #expect(LibraryGrid(width: 836).columns == 4)
        #expect(LibraryGrid(width: 542).columns == 3)
        #expect(LibraryGrid(width: 100).columns == 1)
        for width in stride(from: CGFloat(170), through: 1400, by: 13) {
            let grid = LibraryGrid(width: width)
            #expect(abs(CGFloat(grid.columns) * grid.card + CGFloat(grid.columns - 1) * LibraryGrid.gap - width) < 0.01, "\(width)")
            #expect(grid.card >= LibraryGrid.least, "\(width)")
        }
    }

    @Test func aNotebooksDayIsSaidShortly() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Jerusalem"))
        func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9, _ minute: Int = 5) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
        }
        let now = try at(2026, 12, 24, 18)
        #expect(try Words.day(of: at(2026, 12, 24), now: now, calendar: calendar) == "היום, 9:05")
        #expect(try Words.day(of: at(2026, 12, 23, 23, 50), now: now, calendar: calendar) == "אתמול")
        #expect(try Words.day(of: at(2026, 12, 22), now: now, calendar: calendar) == "22 בדצמבר")
        #expect(try Words.day(of: at(2025, 5, 3), now: now, calendar: calendar) == "3 במאי 2025")
    }

    @Test func aDragTakesTheChosenPagesToThePlaceOfThePageItIsDroppedOn() throws {
        let order = (0..<6).map { _ in UUID() }
        // A page that is not chosen moves alone; a chosen one takes the others chosen with it.
        #expect(PageLayout.moving(order[0], chosen: [order[2], order[3]]) == [order[0]])
        #expect(PageLayout.moving(order[2], chosen: [order[2], order[3]]) == [order[2], order[3]])

        // Forward: the page lands after the one it is dropped on. Back: before it.
        let forward = try #require(PageLayout.drop([order[1]], on: order[4], in: order))
        #expect(forward == (5, true))
        let back = try #require(PageLayout.drop([order[4], order[5]], on: order[1], in: order))
        #expect(back == (1, false))
        #expect(PageLayout.drop([order[1], order[2]], on: order[2], in: order) == nil)
        #expect(PageLayout.drop([UUID()], on: order[2], in: order) == nil)

        // The index is the one the store takes: pages 5 and 6 dropped on page 2 stand right before it.
        let store = NotebookStore(directory: tempDirectory())
        let notebook = store.create(title: "מבוא לכלכלה")
        let ids = [notebook.pages[0].id] + (1..<6).compactMap { _ in store.addPage(to: notebook.id) }
        let drop = try #require(PageLayout.drop([ids[4], ids[5]], on: ids[1], in: ids))
        store.movePages([ids[4], ids[5]], in: notebook.id, toLiveIndex: drop.index)
        #expect(store.notebook(notebook.id)?.livePages.map(\.id) == [ids[0], ids[4], ids[5], ids[1], ids[2], ids[3]])
        let onward = try #require(PageLayout.drop([ids[0]], on: ids[1], in: [ids[0], ids[4], ids[5], ids[1], ids[2], ids[3]]))
        store.movePages([ids[0]], in: notebook.id, toLiveIndex: onward.index)
        #expect(store.notebook(notebook.id)?.livePages.map(\.id) == [ids[4], ids[5], ids[1], ids[0], ids[2], ids[3]])

        // Undoing a move: each page back to the place it had, one after the other, also
        // around a page that went to the trash meanwhile.
        store.trashPages([ids[2]], in: notebook.id)
        let before = [ids[0], ids[1], ids[3], ids[4], ids[5]]
        for (index, id) in before.enumerated() { store.movePages([id], in: notebook.id, toLiveIndex: index) }
        #expect(store.notebook(notebook.id)?.livePages.map(\.id) == before)
    }

    // MARK: A notebook's top bar

    @Test func theBarKeepsWhatFitsAndPutsTheRestBehindMore() {
        // Sideways, upright, and the wide part of a split screen: every key stands in the bar.
        for width: CGFloat in [1366, 1180, 820, 700] {
            #expect(PageBar(width: width) == PageBar(keys: [.pages, .addPage, .paper, .share], more: [], title: true), "\(width)")
        }
        // Half the screen: paper and sharing move behind the key for more.
        for width: CGFloat in [699, 590, 480] {
            #expect(PageBar(width: width) == PageBar(keys: [.pages, .addPage], more: [.paper, .share], title: true), "\(width)")
        }
        // A sliver of the screen: the way home, the key for more and the save state.
        for width: CGFloat in [479, 375, 320] {
            #expect(PageBar(width: width) == PageBar(keys: [], more: [.pages, .addPage, .paper, .share], title: false), "\(width)")
        }
        // At no width is a key lost, and none shows twice.
        for width in stride(from: CGFloat(300), through: 1400, by: 20) {
            let bar = PageBar(width: width)
            #expect(bar.keys + bar.more == PageBar.Key.allCases, "\(width)")
        }
    }

    @Test func thePageCountSaysWhereTheStudentIs() {
        #expect(Words.pageCount(3, of: 8) == "עמוד 3 מתוך 8")
        #expect(Words.pageCount(1, of: 1) == "עמוד 1 מתוך 1")
        #expect(Words.pageCount(1, of: 0) == "אין דפים")
    }

    @Test func theZoomIsSaidAsAShareOfThePageFillingTheWidth() {
        #expect(Words.zoom(1.5365, fit: 1.5365) == "100%")
        #expect(Words.zoom(1.25 * 1.0677, fit: 1.0677) == "125%")
        #expect(Words.zoom(8 * 1.0677, fit: 1.0677) == "800%")
        #expect(Words.zoom(1.004, fit: 1) == "100%")
        // Before the canvas has a size there is nothing to say.
        #expect(Words.zoom(1, fit: 0) == "")
    }
}
