import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// What the library's screen decides: which shelf stands, where a new notebook lands, where
/// notebooks can be moved, and what is said before a subject goes.
@MainActor
struct LibraryScreenTests {
    let start = Date(timeIntervalSince1970: 1_796_000_000)

    private func notebook(_ title: String, subject: UUID? = nil, trashed: Bool = false, pinned: Bool? = nil) -> Notebook {
        Notebook(id: UUID(), title: title, created: start, modified: start, pages: [], deletedAt: trashed ? start : nil,
                 pinned: pinned, subject: subject)
    }

    private func subject(_ name: String, _ colour: String? = nil) -> Subject {
        Subject(id: UUID(), name: name, colour: colour, created: start)
    }

    @Test func theShelfOnScreenStandsWhileTheSideBarListsIt() {
        let (maths, economics) = (subject("מתמטיקה"), subject("כלכלה"))
        let notebooks = [notebook("הסתברות", subject: maths.id), notebook("טיוטה")]
        func standing(_ shelf: Library.Shelf, _ notebooks: [Notebook], _ subjects: [Subject]) -> Library.Shelf {
            Library.standing(shelf, notebooks: notebooks, subjects: subjects)
        }
        #expect(standing(.all, notebooks, [maths, economics]) == .all)
        #expect(standing(.subject(maths.id), notebooks, [maths, economics]) == .subject(maths.id))
        // A subject with no notebook yet is a shelf all the same.
        #expect(standing(.subject(economics.id), notebooks, [maths, economics]) == .subject(economics.id))
        #expect(standing(.noSubject, notebooks, [maths, economics]) == .noSubject)

        // The subject was deleted: back to everything.
        #expect(standing(.subject(economics.id), notebooks, [maths]) == .all)
        // The last notebook under none was given a subject, or went to the trash.
        #expect(standing(.noSubject, [notebooks[0], notebook("טיוטה", trashed: true)], [maths]) == .all)
        // With no subject at all there is no shelf for "none".
        #expect(standing(.noSubject, notebooks, []) == .all)
    }

    @Test func aNewNotebookLandsInTheSubjectOnScreen() {
        let maths = UUID()
        #expect(Library.landing(on: .subject(maths)) == maths)
        #expect(Library.landing(on: .all) == nil)
        #expect(Library.landing(on: .noSubject) == nil)
    }

    @Test func aSecondNotebookOfOneDayIsNumbered() {
        #expect(Library.freeTitle("מחברת 6 בדצמ׳", among: []) == "מחברת 6 בדצמ׳")
        #expect(Library.freeTitle("מחברת 6 בדצמ׳", among: ["הסתברות"]) == "מחברת 6 בדצמ׳")
        #expect(Library.freeTitle("מחברת 6 בדצמ׳", among: ["מחברת 6 בדצמ׳"]) == "מחברת 6 בדצמ׳ 2")
        // The first number that is free, also between others.
        #expect(Library.freeTitle("מחברת", among: ["מחברת", "מחברת 3", "מחברת 2", "מחברת 5"]) == "מחברת 4")
    }

    @Test func aNewNotebookBeginsWithThePaperUsedLast() {
        func made(_ after: TimeInterval, _ paper: Paper, _ color: PaperColor, file: Bool = false, sample: Bool = false, trashedFirst: Bool = false) -> Notebook {
            var page = Page(id: UUID(), paper: paper, paperColor: color)
            if file { page.background = PageBackground(source: "a.pdf", pageIndex: 0, slideRect: .zero) }
            var pages = [page]
            if trashedFirst {
                var old = Page(id: UUID(), paper: .blank, paperColor: .white)
                old.deletedAt = start
                pages.insert(old, at: 0)
            }
            return Notebook(id: UUID(), title: "", created: start + after, modified: start, pages: pages, isSample: sample)
        }
        func last(_ notebooks: [Notebook]) -> [String] {
            let style = Library.lastPaper(notebooks)
            return [style.paper.rawValue, style.color.rawValue]
        }
        #expect(last([]) == ["lined", "white"])
        #expect(last([made(2, .grid, .cream), made(1, .dotted, .white)]) == ["grid", "cream"])
        // A file's pages and the sample say nothing about paper; a page in the trash is not the first.
        #expect(last([made(1, .dotted, .white, trashedFirst: true), made(2, .blank, .white, file: true), made(3, .grid, .white, sample: true)])
            == ["dotted", "white"])
        #expect(last([made(1, .blank, .white, file: true)]) == ["lined", "white"])
    }

    @Test func aNewSubjectTakesTheFirstColourNoSubjectHas() {
        #expect(Library.nextColour(after: []) == "red")
        #expect(Library.nextColour(after: [subject("א", "red"), subject("ב", "orange")]) == "yellow")
        // A colour that was let go is taken again; a subject with none takes none of them.
        #expect(Library.nextColour(after: [subject("א", "orange"), subject("ב"), subject("ג", "mauve")]) == "red")
        // A colour an older build gave counts as the one it is drawn in now.
        #expect(Library.nextColour(after: [subject("א", "pink")]) == "orange")
        // All six are taken: by turn.
        let six = SubjectColour.allCases.map { subject($0.title, $0.stored) }
        #expect(Library.nextColour(after: six) == "red")
        #expect(Library.nextColour(after: six + [subject("שביעי", "red")]) == "orange")
    }

    @Test func notebooksCanBeMovedToAnySubjectOrToNone() {
        let (maths, economics) = (subject("מתמטיקה", "blue"), subject("כלכלה"))
        let (a, b, c) = (notebook("הסתברות", subject: maths.id), notebook("חדו״א", subject: maths.id), notebook("טיוטה"))
        typealias Target = Library.Target

        // Each subject in the student's order, then none. Where the notebook is now is marked.
        #expect(Library.targets(for: [a], subjects: [maths, economics]) == [
            Target(subject: maths.id, title: "מתמטיקה", colour: "blue", on: true),
            Target(subject: economics.id, title: "כלכלה", colour: nil, on: false),
            Target(subject: nil, title: "ללא נושא", colour: nil, on: false),
        ])
        #expect(Library.targets(for: [c], subjects: [maths, economics]).map(\.on) == [false, false, true])
        // Several: a place is marked only when all of them are there.
        #expect(Library.targets(for: [a, b], subjects: [maths, economics]).map(\.on) == [true, false, false])
        #expect(Library.targets(for: [a, c], subjects: [maths, economics]).map(\.on) == [false, false, false])
        // A subject that is gone counts as none.
        #expect(Library.targets(for: [notebook("ישן", subject: UUID())], subjects: [maths]).map(\.on) == [false, true])
        // Nothing chosen: nowhere is marked. No subject yet: nowhere to move to but a new one.
        #expect(Library.targets(for: [], subjects: [maths]).map(\.on) == [false, false])
        #expect(Library.targets(for: [c], subjects: []).isEmpty)
    }

    @Test func deletingASubjectSaysHowMuchIsInIt() {
        let maths = subject("מתמטיקה")
        var inner = subject("תרגילים")
        inner.parent = maths.id
        let notebooks = [notebook("הסתברות", subject: maths.id), notebook("חדו״א", subject: maths.id),
                         notebook("ישן", subject: maths.id, trashed: true), notebook("טיוטה")]
        #expect(Words.subjectDeletion(maths, notebooks: notebooks, subjects: [maths])
            == Words.Question(title: "למחוק את הנושא ״מתמטיקה״?", message: "יש בו 2 מחברות"))
        #expect(Words.subjectDeletion(maths, notebooks: [notebooks[3]], subjects: [maths]).message == "אין בו מחברות")
        #expect(Words.subjectDeletion(maths, notebooks: [notebooks[3]], subjects: [maths, inner]).message == "יש בו נושא אחד")
        #expect(Words.subjectDeletion(maths, notebooks: notebooks + [notebook("דף", subject: inner.id)], subjects: [maths, inner]).message
            == "יש בו 3 מחברות ונושא אחד")
    }

    @Test func aShelfWithNothingOnItSaysSoInOneLine() {
        #expect(Words.nothingHere(on: .subject(UUID())) == "אין עדיין מחברות בנושא הזה")
        #expect(Words.nothingHere(on: .all) == "אין כאן מחברות")
        // A search that found nothing says so, whatever the shelf; spaces alone are no search.
        #expect(Words.nothingHere(on: .all, query: "סטט") == "לא נמצאה מחברת לפי ״סטט״")
        #expect(Words.nothingHere(on: .subject(UUID()), query: " סטט ") == "לא נמצאה מחברת לפי ״סטט״")
        #expect(Words.nothingHere(on: .subject(UUID()), query: "  ") == "אין עדיין מחברות בנושא הזה")
    }

    @Test func aLongPressOnANotebookOffersWhatFitsItsState() {
        typealias Action = Library.CardAction
        #expect(Library.cardMenu(for: notebook("הסתברות")) == [.rename, .duplicate, .pin, .move, .cover, .export, .lock, .details, .trash])
        #expect(Library.cardMenu(for: notebook("הסתברות", pinned: true)) == [.rename, .duplicate, .unpin, .move, .cover, .export, .lock, .details, .trash])
        // A notebook that was pinned once and let go is offered the pin again.
        #expect(Library.cardMenu(for: notebook("הסתברות", pinned: false)).contains(.pin))
        #expect([Action.rename, .duplicate, .pin, .unpin, .move, .cover, .export, .trash].map(\.title)
            == ["שינוי שם", "שכפול", "הוספה למועדפות", "הסרה מהמועדפות", "העברה לנושא", "כריכה", "ייצוא", "העברה לסל"])
        // Each has a picture of its own.
        #expect(Set([Action.rename, .duplicate, .pin, .unpin, .move, .cover, .export, .trash].map(\.icon)).count == 8)
    }

    /// The field over the notebooks finds among those on the shelf on screen, in the chosen
    /// order, with the pinned ones first.
    @Test func whatIsTypedFindsAmongTheNotebooksOnScreen() {
        let maths = subject("מתמטיקה")
        var (a, b, c) = (notebook("הסתברות · הרצאה 2", subject: maths.id), notebook("חדו״א · הרצאה 1", subject: maths.id, pinned: true),
                         notebook("מבוא לכלכלה · הרצאה 4"))
        (a.modified, b.modified, c.modified) = (start + 30, start + 10, start + 20)
        func shown(_ shelf: Library.Shelf, _ query: String, _ sort: Library.Sort = .recent) -> [String] {
            Library.shown([a, b, c], on: shelf, subjects: [maths], query: query, sort: sort).map(\.title)
        }
        #expect(shown(.all, "הרצאה") == [b.title, a.title, c.title])
        #expect(shown(.all, "הרצאה", .name) == [b.title, a.title, c.title])
        #expect(shown(.subject(maths.id), "הרצאה") == [b.title, a.title])
        #expect(shown(.subject(maths.id), "חדוא") == [b.title])
        #expect(shown(.subject(maths.id), "כלכלה").isEmpty)
        // The order kept on the iPad is read back by its name there.
        #expect(Library.Sort(rawValue: "name") == .name && Library.Sort(rawValue: "recent") == .recent)
    }

    /// Six colours by number. What is on disk is a name every build can read, and the two
    /// colours no longer offered are drawn as the nearest of the six.
    @Test func aSubjectHasOneOfSixColours() {
        #expect(SubjectColour.allCases.map(\.rawValue) == [1, 2, 3, 4, 5, 6])
        #expect(SubjectColour.allCases.allSatisfy { Subject.palette.contains($0.stored) && SubjectColour(stored: $0.stored) == $0 })
        #expect(Subject.palette.allSatisfy { SubjectColour(stored: $0) != nil })
        #expect(SubjectColour(stored: "teal") == .green && SubjectColour(stored: "pink") == .red)
        #expect(SubjectColour(stored: "mauve") == nil && SubjectColour(stored: nil) == nil)
        #expect(SubjectColour.allCases.map(\.title) == ["אדום", "כתום", "צהוב", "ירוק", "כחול", "סגול"])
    }

    /// The first look at the library says where the student stopped.
    @Test func theLastNotebookIsTheOneOpenedLastWhileItIsHere() {
        var (a, b, gone) = (notebook("הסתברות"), notebook("חדו״א"), notebook("ישן", trashed: true))
        (a.modified, b.modified, gone.modified) = (start + 10, start + 20, start + 30)
        #expect(Library.last([a, b, gone], opened: a.id)?.id == a.id)
        // Never opened here, or in the trash by now: the one changed last.
        #expect(Library.last([a, b, gone], opened: nil)?.id == b.id)
        #expect(Library.last([a, b, gone], opened: gone.id)?.id == b.id)
        // One notebook needs no line that points to it.
        #expect(Library.last([a, gone], opened: a.id) == nil)
        #expect(Library.last([], opened: nil) == nil)
    }

    @Test func theLastNotebookSaysWhichPageItWasLeftOn() {
        var one = notebook("הסתברות")
        one.pages = (0..<3).map { _ in Page(id: UUID(), paper: .lined, paperColor: .white) }
        one.modified = start
        let now = start + 3600
        #expect(Words.leftAt(one, now: now) == "לפני שעה · 3 עמודים")
        one.lastPage = one.pages[1].id
        #expect(Words.leftAt(one, now: now) == "עמוד 2 מתוך 3 · לפני שעה")
        // The page it was left on is in the trash.
        one.pages[1].deletedAt = start
        #expect(Words.leftAt(one, now: now) == "לפני שעה · 2 עמודים")
        // "Page 1 of 1" says nothing.
        one.pages = [one.pages[0]]
        one.lastPage = one.pages[0].id
        #expect(Words.leftAt(one, now: now) == "לפני שעה · עמוד אחד")
    }

    /// Notebooks to look at or lines to read: what was chosen is read back by its name.
    @Test func theLibraryIsAGridOrAList() {
        #expect(Library.Layout(rawValue: "grid") == .grid && Library.Layout(rawValue: "list") == .list)
        #expect(Library.Layout.grid.other == .list && Library.Layout.list.other == .grid)
        #expect(Set(Library.Layout.allCases.map(\.icon)).count == 2)
    }

    /// A pin for several: it lets go only when all of them are pinned.
    @Test func severalNotebooksArePinnedTogether() {
        let (pinned, loose) = (notebook("הסתברות", pinned: true), notebook("חדו״א"))
        #expect(Library.pinAction(for: [loose]) == .pin)
        #expect(Library.pinAction(for: [pinned, loose]) == .pin)
        #expect(Library.pinAction(for: [pinned]) == .unpin)
        #expect(Library.pinAction(for: []) == .pin)
    }

    /// Dragging one of the chosen notebooks takes all of them; any other goes alone.
    @Test func aDragTakesWhatIsChosen() {
        let ids = (0..<4).map { _ in UUID() }
        #expect(Library.dragged(ids[1], chosen: [ids[2], ids[1]], order: ids) == [ids[1], ids[2]])
        #expect(Library.dragged(ids[0], chosen: [ids[2], ids[1]], order: ids) == [ids[0]])
        #expect(Library.dragged(ids[0], chosen: nil, order: ids) == [ids[0]])
        // What is carried is read back, and text from anywhere else is no notebook.
        #expect(Library.notebooks(inDrag: Library.dragText([ids[1], ids[2]])) == [ids[1], ids[2]])
        #expect(Library.notebooks(inDrag: "שלום\nעולם").isEmpty)
    }

    @Test func twoFingersChooseAllThatIsBetweenThem() {
        let order = (0..<5).map { _ in UUID() }
        func swept(_ first: Int, _ last: Int, _ chosen: Set<UUID> = []) -> Set<UUID> {
            Library.swept(from: order[first], to: order[last], order: order, chosen: chosen)
        }
        #expect(swept(1, 3) == Set(order[1...3]))
        // Up the list as well as down it, and on one notebook alone.
        #expect(swept(3, 1) == Set(order[1...3]))
        #expect(swept(2, 2) == [order[2]])
        // What was chosen before stays.
        #expect(swept(1, 2, [order[4]]) == [order[1], order[2], order[4]])
        // From a notebook that is chosen, they are taken out of the choice.
        #expect(swept(1, 2, Set(order)) == [order[0], order[3], order[4]])
        // One that is not on screen changes nothing.
        #expect(Library.swept(from: UUID(), to: order[0], order: order, chosen: [order[4]]) == [order[4]])
    }
}
