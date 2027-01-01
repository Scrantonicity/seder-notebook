import Foundation
import Testing
@testable import SederNotebook
#if canImport(UIKit)
import PencilKit
import UIKit
#endif

@MainActor
struct DiaryTests {
    let dir = tempDirectory()
    var store: NotebookStore { NotebookStore(directory: dir) }
    private let year = Diary(year: 2027)

    // MARK: The days

    /// Dates of 2027 and 2028 from the printed calendars, not from the code. Among them are days
    /// that move: a fast that would fall on a Saturday, and a memorial day beside one.
    @Test(arguments: [
        (2027, 1, 23, "ט״ו בשבט"), (2027, 3, 22, "תענית אסתר"), (2027, 3, 23, "פורים"), (2027, 4, 22, "פסח"), (2027, 5, 4, "יום הזיכרון לשואה ולגבורה"),
        (2027, 5, 11, "יום הזיכרון"), (2027, 5, 12, "יום העצמאות"), (2027, 5, 25, "ל״ג בעומר"), (2027, 6, 11, "שבועות"), (2027, 8, 12, "תשעה באב"),
        (2027, 10, 2, "ראש השנה"), (2027, 10, 4, "צום גדליה"), (2027, 10, 11, "יום כיפור"), (2027, 10, 16, "סוכות"), (2027, 10, 23, "שמחת תורה"),
        (2027, 12, 25, "חנוכה"), (2028, 1, 1, "חנוכה"), (2028, 3, 9, "תענית אסתר"), (2028, 4, 24, "יום הזיכרון לשואה ולגבורה"), (2028, 5, 2, "יום העצמאות"),
    ])
    func aHolidayIsOnItsDay(year: Int, month: Int, day: Int, title: String) {
        #expect(Day(year, month, day).occasion?.title == title)
    }

    @Test func aDayKnowsItsNameItsWeekdayAndItsHebrewDate() {
        let day = Day(2027, 3, 14)
        #expect(day.weekday == 0 && day.name == "2027-03-14" && Day(name: "2027-03-14") == day)
        #expect(Day(name: "2027-02-30") == nil && Day(name: "אתמול") == nil)
        #expect(Day(2027, 10, 2).hebrewTitle == "א׳ בתשרי תשפ״ח")
        #expect((Day(2027, 1, 1).number..<Day(2028, 1, 1).number).filter { Day(number: $0).occasion?.title == "חנוכה" }.count == 7) // the eighth is in 2028
        #expect(Day(2027, 1, 5).occasion == nil)
    }

    // MARK: The pages

    @Test func aYearHasItsMonthsWeeksAndDays() {
        let kinds = Dictionary(grouping: year.pages, by: \.kind).mapValues(\.count)
        #expect(kinds == [.year: 1, .month: 12, .week: 53, .day: 365])
        #expect(Set(year.pages.map(\.form)).count == year.pages.count)
        #expect(year.pages.allSatisfy { DiaryPage(form: $0.form) == $0 })
        #expect(DiaryPage(form: "diary.day.2027-13-01.2027-01-01.sunday") == nil && DiaryPage(form: "habits") == nil)

        let studies = Diary.studies(from: 2026)
        #expect(studies.title == "2026-27" && studies.start == Day(2026, 10, 1) && studies.end == Day(2027, 10, 1))
        #expect(Diary.offered(on: Day(2026, 12, 24)).map(\.title) == ["2026", "2027", "2026-27"])
    }

    @Test func aWeekBeginsOnTheDayThatWasChosen() {
        #expect(year.week(of: Day(2027, 3, 17)) == Day(2027, 3, 14) && year.weekNumber(Day(2027, 3, 14)) == 12)
        #expect(year.weekNumber(year.week(of: year.start)) == 1)
        let monday = Diary(year: 2027, fromMonday: true)
        // By the count of the ISO, the first of January 2027 is in the last week of 2026.
        #expect(monday.week(of: Day(2027, 3, 14)) == Day(2027, 3, 8) && monday.weekNumber(Day(2027, 3, 8)) == 10)
        #expect(monday.weekNumber(monday.week(of: monday.start)) == 53)
    }

    @Test(arguments: [Diary(year: 2027), Diary(year: 2027, fromMonday: true), Diary.studies(from: 2026)])
    func everyLinkLeadsToAPageAndNoTwoLieOnEachOther(diary: Diary) {
        let all = Set(diary.pages.map(\.form)), whole = CGRect(origin: .zero, size: PageGeometry.size)
        for page in diary.pages {
            let links = page.links(PageGeometry.size)
            for (i, link) in links.enumerated() {
                #expect(whole.contains(link.rect), "\(page.form) \(link.title)")
                if case .page(let to) = link.target { #expect(all.contains(to.form), "\(page.form) \(link.title)") }
                // Only what is nearby can lie on it, and a day's page is like any other day's.
                guard page.kind != .day || page.day == diary.start else { continue }
                #expect(!links[(i + 1)...].contains { $0.rect.insetBy(dx: 0.5, dy: 0.5).intersects(link.rect.insetBy(dx: 0.5, dy: 0.5)) }, "\(page.form) \(link.title)")
            }
        }
    }

    @Test func anHourOpensANewEventAndSaysOnlyWhen() throws {
        let web = try #require(DiaryLink.Target.event(Day(2027, 3, 14), hour: 22).web)
        #expect(web.query() == "action=TEMPLATE&dates=20270314T220000/20270314T230000")
        #expect(DiaryLink.Target.today.web == nil)
    }

    // MARK: In a notebook

    @Test func aDiaryOpensOnTodayAndADeletedDayIsNoPlaceToGo() throws {
        let store = store, today = Day(2027, 3, 14)
        let id = store.create(title: "יומן 2027", pages: year.sheets()).id
        let page = try #require(store.notebook(id)?.opens(on: today))
        #expect(store.notebook(id)?.pages.first { $0.id == page }?.diary == year.page(.day, today))
        store.trashPages([page], in: id)
        #expect(store.notebook(id)?.page(for: .today, on: year, today: today) == nil)
        // Outside its year, and any other notebook, where the student left it.
        let left = try #require(store.notebook(id)?.livePages[4].id)
        store.setLastPage(left, in: id)
        #expect(store.notebook(id)?.opens(on: Day(2029, 1, 1)) == left)
        let other = store.create(title: "מחברת")
        #expect(store.notebook(other.id)?.opens(on: today) == other.lastPage)
    }

    /// What a notebook opens on is found by going over its pages, so it is asked for once however many there are.
    @Test func theOpeningPageIsAskedForOnce() throws {
        let store = store, id = store.create(title: "ספר").id
        for _ in 1..<40 { store.addPage(to: id) }
        let book = try #require(store.notebook(id)), live = book.livePages
        var asked = 0
        func place(_ page: UUID?, opens: UUID?) -> Int { book.place(of: page, among: live) { _ in asked += 1; return opens } }
        #expect(place(nil, opens: live[30].id) == 30)
        #expect(asked == 1)
        #expect(place(nil, opens: UUID()) == 0) // the page it was left on is gone
        #expect(asked == 2)
        #expect(place(live[7].id, opens: live[30].id) == 7)
        #expect(asked == 2)
        store.setLastPage(live[12].id, in: id)
        #expect(store.notebook(id)?.openPage?.id == live[12].id)
    }

    /// A diary has hundreds of pages in the index, which is written whole with every change.
    @Test func aDiaryTakesLittleRoomAndIsReadByAnEarlierBuild() throws {
        let store = store
        let id = store.create(title: "יומן 2027", pages: year.sheets()).id
        let count = year.pages.count + 5
        // Said so, or the canvas would ask again and again at the diary's end.
        #expect(!store.addWaitingPage(to: id))
        #expect(store.notebook(id)?.livePages.count == count)
        let size = try Data(contentsOf: dir.appending(path: "notebooks.json")).count
        #expect(size < 250_000)
        let took = ContinuousClock().measure { for i in 0..<4 { store.setPinned(i % 2 == 0, notebook: id) } } / 4
        print("diary index: \(size) bytes, one write \(took)")
        #expect(took < .milliseconds(150) * pace)
        #expect(try Build020.read(dir).notebooks.first?.pages.count == count)
        #expect(NotebookStore(directory: dir).notebook(id)?.livePages.filter(\.isDiary).count == year.pages.count)
    }

    #if canImport(UIKit)
    @Test func aFingersTapFollowsALink() throws {
        let store = store
        let id = store.create(title: "יומן 2027", pages: year.sheets()).id
        let first = try #require(store.notebook(id)?.livePages.first?.id)
        store.setLastPage(first, in: id)
        let settings = try #require(UserDefaults(suiteName: "diary-\(UUID())"))
        let view = NotebookCanvasView(store: store, notebookID: id, settings: settings)
        view.frame = CGRect(x: 0, y: 0, width: 820, height: 1100)
        view.layoutIfNeeded()
        view.scroll(to: first, animated: false)

        func shown(_ page: UUID?) -> DiaryPage? { store.notebook(id)?.pages.first { $0.id == page }?.diary }
        func place(_ title: String, on page: UUID) throws -> CGPoint {
            let link = try #require(shown(page)?.links(PageGeometry.size).last { $0.title == title })
            return view.things.onScreen(CGPoint(x: link.rect.midX, y: link.rect.midY), of: page)
        }
        #expect(view.links.follow(at: try place("דצמבר", on: first)))
        let month = try #require(view.current)
        #expect(shown(month) == year.page(.month, Day(2027, 12, 1)))
        #expect(view.links.follow(at: try place("14", on: month)))
        let day = try #require(view.current)
        #expect(shown(day) == year.page(.day, Day(2027, 12, 14)))

        var opened: URL?
        view.links.open = { opened = $0 }
        #expect(view.links.follow(at: try place("9:00", on: day)))
        #expect(opened?.absoluteString.contains("20271214T090000") == true)
        // Where nothing is linked, and where a thing lies on the link, nothing is followed.
        #expect(!view.links.follow(at: view.things.onScreen(CGPoint(x: 400, y: 600), of: day)))
    }

    @Test func aDayWithNothingOnItKeepsNoPictureOnDisk() async throws {
        let store = store
        let id = store.create(title: "יומן 2027", pages: year.sheets()).id
        let pages = try #require(store.notebook(id)?.livePages)
        store.save(testInk(), notebook: id, page: pages[1].id)
        let thumbnails = Thumbnails(store: store)
        for page in pages.prefix(2) {
            for _ in 0..<500 where thumbnails.image(notebook: id, page: page.id, width: 200) == nil { try await Task.sleep(for: .milliseconds(10)) }
            #expect(thumbnails.image(notebook: id, page: page.id, width: 200) != nil)
        }
        let kept = try #require(store.notebook(id)).livePages.prefix(2).map { FileManager.default.fileExists(atPath: store.thumbnailURL(notebook: id, page: $0).path) }
        #expect(kept == [false, true])
    }

    /// Every kind of page draws something of its own, and a day draws fast enough to turn to.
    @Test func everyPageIsDrawn() {
        let pages = [year.page(.year, year.start), year.page(.month, Day(2027, 4, 1)), year.page(.week, Day(2027, 4, 18)), year.page(.day, Day(2027, 4, 22))]
        let pictures = pages.map { PageImage.image($0.sheet(), ink: PKDrawing(), source: nil, width: 384, scale: 1).pngData() }
        #expect(Set(pictures).count == pages.count)
        let took = ContinuousClock().measure { for page in pages { _ = PageImage.image(page.sheet(), ink: PKDrawing(), source: nil, width: 768, scale: 2) } } / 4
        print("diary page: \(took)")
        #expect(took < .milliseconds(250) * pace)
    }
    #endif
}
