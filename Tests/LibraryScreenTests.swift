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

    @Test func aNewSubjectTakesTheFirstColourNoSubjectHas() {
        #expect(Library.nextColour(after: []) == "red")
        #expect(Library.nextColour(after: [subject("א", "red"), subject("ב", "orange")]) == "yellow")
        // A colour that was let go is taken again; a subject with none takes none of them.
        #expect(Library.nextColour(after: [subject("א", "orange"), subject("ב"), subject("ג", "mauve")]) == "red")
        // All eight are taken: by turn.
        let eight = Subject.palette.map { subject($0, $0) }
        #expect(Library.nextColour(after: eight) == "red")
        #expect(Library.nextColour(after: eight + [subject("תשיעי", "red")]) == "orange")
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

    @Test func deletingASubjectSaysThatItsNotebooksStay() {
        let maths = subject("מתמטיקה")
        let notebooks = [notebook("הסתברות", subject: maths.id), notebook("חדו״א", subject: maths.id),
                         notebook("ישן", subject: maths.id, trashed: true), notebook("טיוטה")]
        #expect(Words.subjectDeletion(maths, notebooks: notebooks)
            == Words.Question(title: "למחוק את הנושא ״מתמטיקה״?", message: "2 המחברות שבו נשארות בספרייה, ללא נושא"))
        #expect(Words.subjectDeletion(maths, notebooks: [notebooks[0]]).message == "המחברת שבו נשארת בספרייה, ללא נושא")
        #expect(Words.subjectDeletion(maths, notebooks: [notebooks[3]]).message == "אין בו מחברות")
    }

    @Test func aShelfWithNothingOnItSaysSoInOneLine() {
        #expect(Words.nothingHere(on: .subject(UUID())) == "אין עדיין מחברות בנושא הזה")
        #expect(Words.nothingHere(on: .all) == "אין כאן מחברות")
        // A search that found nothing says so, whatever the shelf; spaces alone are no search.
        #expect(Words.nothingHere(on: .all, query: "סטט") == "אין מחברת בשם הזה")
        #expect(Words.nothingHere(on: .subject(UUID()), query: " סטט ") == "אין מחברת בשם הזה")
        #expect(Words.nothingHere(on: .subject(UUID()), query: "  ") == "אין עדיין מחברות בנושא הזה")
    }

    @Test func aLongPressOnANotebookOffersWhatFitsItsState() {
        typealias Action = Library.CardAction
        #expect(Library.cardMenu(for: notebook("הסתברות")) == [.rename, .duplicate, .pin, .move, .trash])
        #expect(Library.cardMenu(for: notebook("הסתברות", pinned: true)) == [.rename, .duplicate, .unpin, .move, .trash])
        // A notebook that was pinned once and let go is offered the pin again.
        #expect(Library.cardMenu(for: notebook("הסתברות", pinned: false)).contains(.pin))
        #expect([Action.rename, .duplicate, .pin, .unpin, .move, .trash].map(\.title)
            == ["שינוי שם", "שכפול", "הצמדה", "ביטול הצמדה", "העברה לנושא", "העברה לסל"])
        // Each has a picture of its own.
        #expect(Set([Action.rename, .duplicate, .pin, .unpin, .move, .trash].map(\.icon)).count == 6)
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

    @Test func everyColourOfThePaletteHasAName() {
        #expect(Subject.palette.map(Words.colour) == ["אדום", "כתום", "צהוב", "ירוק", "טורקיז", "כחול", "סגול", "ורוד"])
        #expect(Words.colour("mauve") == "ללא צבע")
    }
}
