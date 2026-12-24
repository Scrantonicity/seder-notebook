import Foundation

/// What the library, the trash and the page screens say and decide where it depends on a
/// number, a date or a selection. Kept out of the views so that it is tested.
enum Words {
    /// "אין עמודים", "עמוד אחד", "4 עמודים"
    static func pages(_ count: Int) -> String {
        switch count {
        case 0: "אין עמודים"
        case 1: "עמוד אחד"
        default: "\(count) עמודים"
        }
    }

    /// Under an export of which some pages did not read: "עמוד 3 לא נקרא, והוא בקובץ בלי הכתב".
    /// `places` are the pages' numbers, said where they are of one notebook.
    static func unread(_ places: [Int], ofOne: Bool) -> String {
        let kept = "במחברת לא השתנה כלום."
        if places.count == 1 { return (ofOne ? "עמוד \(places[0])" : "עמוד אחד") + " לא נקרא, והוא בקובץ בלי הכתב. " + kept }
        let which = ofOne ? "עמודים \(places.map(String.init).joined(separator: ", "))" : "\(places.count) עמודים"
        return which + " לא נקראו, והם בקובץ בלי הכתב. " + kept
    }

    /// How long ago, the way it is said: "עכשיו", "לפני שעה", "אתמול", "לפני 3 ימים", "לפני שבוע".
    /// Written out here: the system's relative formatter says "השבוע שעבר" for a week and, on
    /// some versions, numbers its singular forms ("לפני שעה (1)").
    static func age(of date: Date, now: Date, calendar: Calendar = .current) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "עכשיו" }
        if seconds < 3600 { return ago(Int(seconds / 60), "דקה", "שתי דקות", "דקות") }
        if seconds < 24 * 3600 { return ago(Int(seconds / 3600), "שעה", "שעתיים", "שעות") }
        // From a day on, by the calendar: last night is "אתמול" the next evening too.
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 1
        switch days {
        case ...1: return "אתמול"
        case ..<7: return ago(days, "יום", "יומיים", "ימים")
        case ..<30: return ago(days / 7, "שבוע", "שבועיים", "שבועות")
        case ..<365: return ago(days / 30, "חודש", "חודשיים", "חודשים")
        default: return ago(days / 365, "שנה", "שנתיים", "שנים")
        }
    }

    private static func ago(_ count: Int, _ one: String, _ two: String, _ many: String) -> String {
        switch count {
        case 1: "לפני \(one)"
        case 2: "לפני \(two)"
        default: "לפני \(count) \(many)"
        }
    }

    /// Under a notebook in the library: "לפני שעה · 4 עמודים".
    static func card(_ notebook: Notebook, now: Date) -> String {
        "\(age(of: notebook.modified, now: now)) · \(length(of: notebook))"
    }

    /// How much there is in it: "4 עמודים". A board has no pages to count.
    static func length(of notebook: Notebook) -> String { notebook.isBoard ? board : pages(notebook.pageCount) }

    static let board = "לוח"

    /// The name a copy of a notebook starts with: "סטטיסטיקה א (עותק)".
    static func copy(of title: String) -> String {
        "\(title) (עותק)"
    }

    /// How long the pencil is held still: "0.6 שניות", "שנייה".
    static func seconds(_ seconds: Double) -> String {
        abs(seconds - 1) < 0.05 ? "שנייה" : String(format: "%.1f שניות", seconds)
    }

    /// The title of the page manager, by how many pages are chosen.
    static func chosenPages(_ count: Int) -> String {
        switch count {
        case 0: "ניהול דפים"
        case 1: "עמוד אחד נבחר"
        default: "\(count) עמודים נבחרו"
        }
    }

    /// The library's title while notebooks are being chosen.
    static func chosenNotebooks(_ count: Int) -> String {
        switch count {
        case 0: "בחירת מחברות"
        case 1: "מחברת אחת נבחרה"
        default: "\(count) מחברות נבחרו"
        }
    }

    /// The head of the paper choice: "נייר לעמוד 3" for the page numbered so, or "נייר ל־2 עמודים".
    static func paper(for numbers: [Int]) -> String {
        numbers.count == 1 ? "נייר לעמוד \(numbers[0])" : "נייר ל־\(numbers.count) עמודים"
    }

    /// "נשארו 30 יום": what is left of the trash's 30 days, counting a started day.
    static func daysLeft(deletedAt: Date, now: Date) -> String {
        let left = deletedAt.addingTimeInterval(NotebookStore.trashLifetime).timeIntervalSince(now)
        let days = max(1, Int((left / (24 * 3600)).rounded(.up)))
        return days == 1 ? "נשאר יום אחד" : "נשארו \(days) יום"
    }

    /// Under a notebook's name in its top bar: "עמוד 3 מתוך 8".
    static func pageCount(_ number: Int, of count: Int) -> String {
        count == 0 ? "אין דפים" : "עמוד \(number) מתוך \(count)"
    }

    /// A key's word and the name of the system's picture for it.
    struct Key: Equatable {
        let title: String
        let icon: String
    }

    /// The key that marks a page to find again, or takes the mark off a page that has it.
    static func bookmark(on: Bool) -> Key {
        on ? Key(title: "הסרת הסימנייה", icon: "bookmark.slash") : Key(title: "סימנייה", icon: "bookmark")
    }

    /// In the strip, when only marked pages are asked for and no page is marked.
    static let noBookmarks = "אין דפים עם סימנייה"
    static let nothingWritten = "עוד לא נכתב כאן כלום"
    /// The choice at the head of the strip that leaves only the marked pages.
    static let onlyBookmarks = "רק סימניות"

    /// In the bar of the search: "3 מתוך 12".
    static func found(_ number: Int, of count: Int) -> String { "\(number) מתוך \(count)" }
    /// When the search finds nothing. It says what is not searched, so that handwriting that is
    /// on the page is not taken for lost.
    static let nothingFound = "אין תוצאות. מחפשים בטקסט מוקלד ובטקסט של קבצים, ולא בכתב יד."

    /// The zoom, shown while pinching: "125%", where 100% is the page filling the width
    /// (`fit` is the canvas' zoom scale then). Empty before the canvas has a size.
    static func zoom(_ scale: CGFloat, fit: CGFloat) -> String {
        fit > 0 ? "\(Int((scale / fit * 100).rounded()))%" : ""
    }

    /// "היום ב־12:52" on the day itself, else how long ago.
    static func deleted(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        calendar.isDate(date, inSameDayAs: now) ? "היום ב־\(SaveState.time(date))" : age(of: date, now: now, calendar: calendar)
    }
}

extension SaveState {
    /// The line at the foot of the library. With no notebook yet there is nothing that was
    /// saved, so it says where notebooks will be kept.
    func libraryLine(empty: Bool) -> String {
        switch self {
        case .saved(let date): empty ? "המחברות נשמרות באייפד" : "הכול נשמר באייפד · \(Self.time(date))"
        case .saving, .failed: label
        }
    }
}

/// One row of the trash: a notebook, or the pages of one notebook that went there together.
struct TrashItem: Identifiable {
    let notebook: Notebook
    /// The pages, in their order in the notebook. Empty for a whole notebook.
    let pages: [Page]
    let deletedAt: Date
    /// Where the pages would stand in their notebook if they were put back now, counted from 1.
    let numbers: [Int]

    var id: UUID { pages.first?.id ?? notebook.id }

    /// The page whose picture stands for the row.
    var cover: Page? { pages.first ?? notebook.livePages.first }

    var title: String {
        switch numbers.count {
        case 0: notebook.title
        case 1: "עמוד \(numbers[0]) מתוך \(notebook.title)"
        case 2: "עמודים \(numbers[0]) ו־\(numbers[1]) מתוך \(notebook.title)"
        default: "\(numbers.count) עמודים מתוך \(notebook.title)"
        }
    }

    /// "נמחק היום ב־12:52 · נשארו 30 יום", "מחברת, 2 עמודים · נמחקה אתמול · נשארו 29 יום"
    func details(now: Date, calendar: Calendar = .current) -> String {
        let when = Words.deleted(deletedAt, now: now, calendar: calendar)
        let left = Words.daysLeft(deletedAt: deletedAt, now: now)
        if pages.isEmpty { return "מחברת, \(Words.pages(notebook.pageCount)) · נמחקה \(when) · \(left)" }
        return "\(pages.count == 1 ? "נמחק" : "נמחקו") \(when) · \(left)"
    }
}

extension NotebookStore {
    /// The trash as the student sees it, what was deleted last first. Pages of one notebook
    /// that were deleted in one go are one row, and come back together.
    var trashItems: [TrashItem] {
        var items = trashedNotebooks.compactMap { notebook in
            notebook.deletedAt.map { TrashItem(notebook: notebook, pages: [], deletedAt: $0, numbers: []) }
        }
        for notebook in liveNotebooks {
            let dates = Set(notebook.pages.compactMap(\.deletedAt))
            for date in dates {
                let pages = notebook.pages.filter { $0.deletedAt == date }
                let numbers = pages.map { page in
                    1 + notebook.pages.prefix { $0.id != page.id }.filter { $0.deletedAt == nil || $0.deletedAt == date }.count
                }
                items.append(TrashItem(notebook: notebook, pages: pages, deletedAt: date, numbers: numbers))
            }
        }
        return items.sorted { ($0.deletedAt, $0.id.uuidString) > ($1.deletedAt, $1.id.uuidString) }
    }

    func restore(_ item: TrashItem) {
        if item.pages.isEmpty { restoreNotebook(item.notebook.id) }
        for page in item.pages { restorePage(page.id, in: item.notebook.id) }
    }

    /// For good: the ink goes with it.
    func deleteForever(_ item: TrashItem) {
        if item.pages.isEmpty { deleteForever(notebook: item.notebook.id) }
        for page in item.pages { deleteForever(page: page.id, in: item.notebook.id) }
    }
}

/// After a jump through the page strip: the page to offer the way back to ("חזרה לעמוד 3").
/// The offer stands while the student stays on the page they jumped to, and goes once they
/// move on from it by themselves.
struct JumpBack: Equatable {
    /// The page the student was on before they jumped. Nil: nothing to offer.
    private(set) var origin: UUID?
    private var target: UUID?
    private var arrived = false

    /// A second jump before going back still leads back to where the first one started.
    mutating func jump(from current: UUID?, to page: UUID) {
        guard let start = origin ?? current, start != page else {
            self = JumpBack()
            return
        }
        (origin, target, arrived) = (start, page, current == page)
    }

    /// The canvas reports each page that comes under the middle of the screen, also the ones
    /// a jump scrolls past: those do not count as moving on.
    mutating func pageChanged(to page: UUID) {
        guard origin != nil else { return }
        if page == target {
            arrived = true
        } else if arrived {
            self = JumpBack()
        }
    }
}

/// The page strip beside the page and the grid of the page manager.
enum PageLayout {
    /// The strip's width in a window `total` wide: the page keeps at least 85% of it.
    static func stripWidth(in total: CGFloat) -> CGFloat {
        min(168, (total * 0.15).rounded(.down))
    }

    /// The desk left showing at each side of the page, in a canvas `width` points wide, when
    /// the page is zoomed all the way out: a sheet on a desk, not a screen of paper. Narrow
    /// where room is short (beside another app, upright), wider on a screen lying on its side.
    static func margin(in width: CGFloat) -> CGFloat {
        // Canvas widths and the margin drawn for each; in between, a straight line.
        let drawn: [(width: CGFloat, margin: CGFloat)] = [(590, 20), (820, 32), (1012, 56), (1180, 88)]
        /// In whole steps of four points, as every other distance on screen.
        func step(_ margin: CGFloat) -> CGFloat { max(0, (margin / 4).rounded() * 4) }
        guard width > drawn[0].width else { return step(width * drawn[0].margin / drawn[0].width) }
        for (near, far) in zip(drawn, drawn.dropFirst()) where width <= far.width {
            return step(near.margin + (far.margin - near.margin) * (width - near.width) / (far.width - near.width))
        }
        return step(width * drawn[3].margin / drawn[3].width)
    }

    /// A page in the strip, with its number in the notebook.
    struct StripPage: Identifiable {
        let number: Int
        let page: Page

        var id: UUID { page.id }
    }

    /// What the strip shows of a notebook's live pages: all of them, or only those the student
    /// marked. A page keeps its own number either way: it is the page's place in the notebook.
    static func strip(_ pages: [Page], onlyBookmarks: Bool) -> [StripPage] {
        pages.enumerated().map { StripPage(number: $0.offset + 1, page: $0.element) }.filter { !onlyBookmarks || $0.page.isBookmarked }
    }

    /// What is offered for a page, by a long press on it or by the key under the page on screen.
    enum StripAction: Hashable {
        case bookmark, unbookmark, blankAfter, copy, cut, paste, duplicate, turn, clear, trash

        var key: Words.Key {
            switch self {
            case .bookmark: Words.bookmark(on: false)
            case .unbookmark: Words.bookmark(on: true)
            case .blankAfter: Words.Key(title: "דף ריק אחרי", icon: "plus")
            case .copy: Words.Key(title: "העתק", icon: "doc.on.doc")
            case .cut: Words.Key(title: "גזור", icon: "scissors")
            case .paste: Words.Key(title: "הדבק אחרי", icon: "doc.on.clipboard")
            case .duplicate: Words.Key(title: "שכפל", icon: "plus.square.on.square")
            case .turn: Words.Key(title: "סובב", icon: "rotate.right")
            case .clear: Words.Key(title: "נקה את הדף", icon: "eraser")
            case .trash: Words.Key(title: "העבר לסל", icon: "trash")
            }
        }
    }

    /// What is offered for `page`, in order: a marked page to lose its mark, a page of a slide
    /// to be turned, and a paste once pages were copied (`pasting`).
    static func stripMenu(for page: Page, pasting: Bool = false) -> [StripAction] {
        // The empty page that waits at the end is not thrown out: another would take its place.
        if page.waiting == true { return [.bookmark, .duplicate, .copy] + (pasting ? [.paste] : []) }
        return [page.isBookmarked ? .unbookmark : .bookmark, .blankAfter, .duplicate, .copy, .cut]
            + (pasting ? [.paste] : []) + (page.background == nil ? [] : [.turn]) + [.clear, .trash]
    }

    /// Which pages the strip shows.
    enum StripShows: String, CaseIterable, Identifiable {
        case all, bookmarks, written

        var id: Self { self }
        var key: Words.Key {
            switch self {
            case .all: Words.Key(title: "כל הדפים", icon: "rectangle.portrait.on.rectangle.portrait")
            case .bookmarks: Words.Key(title: Words.onlyBookmarks, icon: "bookmark")
            case .written: Words.Key(title: "רק דפים שכתוב בהם", icon: "pencil.line")
            }
        }
    }

    /// The pages a drag that starts on `dragged` takes along: every chosen page when it is
    /// one of them, else that page alone.
    static func moving(_ dragged: UUID, chosen: Set<UUID>) -> Set<UUID> {
        chosen.contains(dragged) ? chosen : [dragged]
    }

    /// Where pages dropped on `target` go: its place. Coming from before it they land after
    /// it, coming from after it before it, as the pages in between close up. `index` is a
    /// place among `order` as it stands before the move, which is what
    /// `NotebookStore.movePages(toLiveIndex:)` takes. Nil when the drop is on a page being moved.
    static func drop(_ moving: Set<UUID>, on target: UUID, in order: [UUID]) -> (index: Int, after: Bool)? {
        guard !moving.contains(target), let at = order.firstIndex(of: target),
              let first = order.firstIndex(where: moving.contains) else { return nil }
        let after = first < at
        return (after ? at + 1 : at, after)
    }
}

/// The library's notebooks in a pane with `width` points for them: cards of one width, as
/// many in a row as fit with a small gap, and the gap then opened up to the one drawn.
struct LibraryGrid: Equatable {
    static let card: CGFloat = 170
    /// The tile a notebook's first page lies in.
    static let tile: CGFloat = 228
    static let sideBar: CGFloat = 300
    /// The most the field that finds a notebook is wide.
    static let search: CGFloat = 320
    /// A pane narrower than this has no room for the words of the keys beside "N מחברות נבחרו".
    static let wordless: CGFloat = 640
    /// Narrower than this, the main key is its picture alone as well.
    static let tight: CGFloat = 420
    /// The least and the most between two cards, in whole steps of four points.
    static let gaps: ClosedRange<CGFloat> = 20...32
    let columns: Int
    let gap: CGFloat

    init(width: CGFloat) {
        let least = Self.gaps.lowerBound
        columns = max(1, Int((width + least) / (Self.card + least)))
        let room = columns == 1 ? least : (width - CGFloat(columns) * Self.card) / CGFloat(columns - 1)
        gap = min(Self.gaps.upperBound, max(least, (room / 4).rounded(.down) * 4))
    }
}

/// A notebook's top bar in a window `width` points wide: the way home and the notebook's name,
/// the keys, and the save state. What does not fit moves behind the key for more.
struct PageBar: Equatable {
    enum Key: String, CaseIterable { case pages, addPage, paper, share }

    /// The keys that stand in the bar, in their order.
    let keys: [Key]
    /// The keys behind the key for more; empty when there is no such key.
    let more: [Key]
    /// Whether the notebook's name and the page count are shown.
    let title: Bool

    init(keys: [Key], more: [Key], title: Bool) {
        (self.keys, self.more, self.title) = (keys, more, title)
    }

    init(width: CGFloat) {
        switch width {
        case 700...: self.init(keys: Key.allCases, more: [], title: true)
        case 480...: self.init(keys: [.pages, .addPage], more: [.paper, .share], title: true)
        default: self.init(keys: [], more: Key.allCases, title: false) // a sliver beside another app
        }
    }
}
