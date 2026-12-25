import Foundation
import Testing
@testable import SederNotebook

/// The answers of a new student: which question comes next, what is offered, what is made.
@MainActor
struct OpeningTests {
    private func at(_ place: OpeningAnswers.Place) -> OpeningAnswers {
        var opening = OpeningAnswers()
        opening.begin()
        opening.choose(place)
        opening.next(from: .place)
        return opening
    }

    private func scratch() throws -> UserDefaults { try #require(UserDefaults(suiteName: "opening-\(UUID().uuidString)")) }

    @Test func eachAnswerLeadsToItsOwnQuestions() {
        var opening = OpeningAnswers()
        #expect(opening.step == .start)
        opening.next(from: .start)
        #expect(opening.step == .start) // only `begin` begins
        opening.begin()
        #expect(opening.count(of: .place)?.at == 1 && opening.count(of: .place)?.of == nil)
        opening.next(from: .place)
        #expect(opening.step == .place) // nothing was chosen
        #expect(at(.degree).step == .fields && at(.further).step == .fields)
        #expect(at(.degree).count(of: .fields)?.at == 2 && at(.degree).count(of: .fields)?.of == 3)
        #expect(at(.middle).step == .courses && at(.high).step == .courses && at(.course).step == .courses)
        #expect(at(.high).count(of: .courses)?.at == 2 && at(.high).count(of: .courses)?.of == 2)
        #expect(at(.nowhere).step == .place) // there is nothing more to ask
        #expect(at(.nowhere).made.isEmpty) // an empty notebook, and no course
    }

    @Test func aSecondPressInTheMiddleOfAMovementMovesNothing() {
        var opening = at(.degree)
        opening.next(from: .place)
        #expect(opening.step == .fields)
        opening.next(from: .fields)
        opening.next(from: .fields)
        #expect(opening.step == .courses)
        opening.back(from: .courses)
        opening.back(from: .courses)
        #expect(opening.step == .fields)
        opening.back(from: .fields)
        opening.back(from: .place)
        opening.back(from: .start)
        #expect(opening.step == .start)
    }

    @Test func goingBackLosesNoChoice() {
        var opening = at(.degree)
        opening.toggle(field: "פסיכולוגיה")
        opening.next(from: .fields)
        opening.toggle(course: "שיטות מחקר")
        opening.add(course: "Intro to Neuroscience")
        opening.next(from: .courses)
        opening.back(from: .ready)
        opening.back(from: .courses)
        opening.back(from: .fields)
        #expect(opening.place == .degree && opening.fields == ["פסיכולוגיה"])
        // At school none of it is offered but what was typed, and a degree again brings it back.
        opening.choose(.high)
        opening.next(from: .place)
        #expect(opening.chosen == ["Intro to Neuroscience"])
        opening.back(from: .courses)
        opening.choose(.degree)
        #expect(opening.chosen == ["שיטות מחקר", "Intro to Neuroscience"])
    }

    @Test func suggestionsTakeTurnsBetweenTheFields() {
        var opening = at(.degree)
        opening.toggle(field: "כלכלה ומנהל עסקים")
        opening.toggle(field: "פסיכולוגיה")
        #expect(opening.offered.count == 14)
        // Statistics is in both, and is offered once.
        #expect(Array(opening.offered.prefix(5)) == ["מיקרו כלכלה", "מבוא לפסיכולוגיה", "מאקרו כלכלה", "פסיכולוגיה חברתית", "סטטיסטיקה"])
        #expect(Set(opening.offered).count == 14)
        // A chosen one stays in sight when a third field pushes it out of the fourteen.
        let last = opening.offered[13]
        opening.toggle(course: last)
        opening.toggle(field: "משפטים")
        #expect(opening.offered.count == 15 && opening.offered.last == last && opening.chosen == [last])
        // Without a field, or with one that is not in the list, there is still something to choose.
        #expect(at(.degree).offered == CourseLists.general)
        var own = at(.degree)
        own.add(field: "  תיאטרון ")
        #expect(own.fields == ["תיאטרון"] && own.ownFields == ["תיאטרון"] && own.offered == CourseLists.general)
        own.add(field: "משפטים")
        own.add(field: "משפטים")
        #expect(own.fields == ["תיאטרון", "משפטים"] && own.ownFields == ["תיאטרון"])
    }

    @Test func aTypedCourseIsChosenAndNeverTwice() {
        var opening = at(.high)
        opening.add(course: "   ")
        #expect(opening.chosen.isEmpty)
        opening.add(course: " תיאטרון  ומחול ")
        opening.add(course: "תיאטרון ומחול")
        opening.add(course: "כימיה") // in the list
        #expect(opening.chosen == ["כימיה", "תיאטרון ומחול"])
        #expect(opening.offered.filter { $0 == "כימיה" }.count == 1)
        opening.toggle(course: "תיאטרון ומחול")
        #expect(opening.chosen == ["כימיה"] && opening.offered.last == "תיאטרון ומחול")
    }

    @Test func coursesOfNumbersGetSquaredPaper() {
        for name in ["חדו״א 1", "חדו\"א ב", "מתמטיקה לכלכלנים", "סטטיסטיקה", "פיזיקה", "כימיה כללית", "מבוא להנדסה", "חשבון אינפיניטסימלי 1", "Linear Algebra"] {
            #expect(CourseLists.isOfNumbers(name), "\(name)")
        }
        for name in ["חשבונאות", "ספרות", "מיקרו כלכלה", "דיני חוזים", "לשון", "Art history"] { #expect(!CourseLists.isOfNumbers(name), "\(name)") }
    }

    @Test func theAnswersWaitWhereTheyWereLeft() throws {
        let defaults = try scratch()
        #expect(OpeningAnswers.kept(in: defaults) == OpeningAnswers())
        var opening = at(.degree)
        opening.toggle(field: "ביולוגיה")
        opening.keep(in: defaults)
        #expect(OpeningAnswers.kept(in: defaults) == opening && OpeningAnswers.kept(in: defaults).step == .fields)
        opening.finish(in: defaults)
        #expect(OpeningAnswers.kept(in: defaults) == OpeningAnswers())
        #expect(defaults.bool(forKey: OpeningAnswers.done) && defaults.bool(forKey: OpeningAnswers.forDegree))
        at(.high).finish(in: defaults)
        #expect(!defaults.bool(forKey: OpeningAnswers.forDegree))
    }

    @Test func itComesByItselfOnlyToAnEmptyLibraryAndOnce() throws {
        let store = NotebookStore(directory: tempDirectory()), defaults = try scratch()
        #expect(OpeningAnswers.isDue(store, defaults: defaults))
        #expect(OpeningAnswers.isDue(store, defaults: defaults)) // left in the middle, it is there again
        OpeningAnswers().finish(in: defaults)
        #expect(!OpeningAnswers.isDue(store, defaults: defaults))
        // Notebooks that are all in the trash are still notebooks someone made here, and it does
        // not come later either, when they are gone.
        let other = try scratch(), mine = store.create(title: "שלי").id
        store.trashNotebook(mine)
        #expect(!OpeningAnswers.isDue(store, defaults: other))
        store.deleteForever(notebook: mine)
        #expect(store.notebooks.isEmpty && !OpeningAnswers.isDue(store, defaults: other))
    }

    /// Notebooks that no index lists are found on disk, and are notebooks someone made here.
    @Test func itDoesNotComeOverNotebooksThatWereRecovered() throws {
        let dir = tempDirectory(), lost = UUID()
        let folder = dir.appending(path: lost.uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data([1]).write(to: folder.appending(path: "\(UUID().uuidString).drawing"))
        let store = NotebookStore(directory: dir)
        #expect(store.notebooks.map(\.id) == [lost])
        #expect(!OpeningAnswers.isDue(store, defaults: try scratch()))
    }

    @Test func eachChosenCourseBecomesASubjectWithOneNotebook() throws {
        let store = NotebookStore(directory: tempDirectory())
        var opening = at(.high)
        #expect(store.make(opening.made).isEmpty && store.notebooks.isEmpty)
        for name in ["ספרות", "מתמטיקה"] { opening.toggle(course: name) }
        opening.add(course: "תיאטרון")
        let made = store.make(opening.made)
        #expect(made.map(\.title) == ["מתמטיקה", "ספרות", "תיאטרון"])
        #expect(made.map { $0.pages[0].paper } == [.grid, .lined, .lined])
        #expect(store.subjects.map(\.name) == ["מתמטיקה", "ספרות", "תיאטרון"])
        #expect(made.map(\.subject) == store.subjects.map(\.id))
        #expect(store.subjects.allSatisfy { $0.colour != nil && Subject.palette.contains($0.colour ?? "") })

        // Gone through once more, nothing is made but what is new.
        opening.toggle(course: "כימיה")
        let again = store.make(opening.made)
        #expect(store.notebooks.count == 4 && store.subjects.count == 4)
        #expect(again.filter { !made.map(\.id).contains($0.id) }.map(\.title) == ["כימיה"])
        #expect(NotebookStore(directory: store.directory).notebooks.count == 4)
    }

    @Test func fourteenChosenAreFourteenMade() {
        let store = NotebookStore(directory: tempDirectory())
        var opening = at(.high)
        for name in opening.offered { opening.toggle(course: name) }
        #expect(store.make(opening.made).count == 14 && store.subjects.count == 14)
    }

    /// The names as the app finds their drawings: by the words in `courses.json`.
    @Test func everyOfferedCourseHasADrawingOfItsOwnFamily() throws {
        struct Family: Decodable { let words: String }
        let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "App/Art/courses.json")
        let data = try Data(contentsOf: file)
        let words = try JSONDecoder().decode([String: Family].self, from: data).values.map {
            try NSRegularExpression(pattern: "(?<![א-תa-z])[ובהלמכש]{0,3}(?:\($0.words))", options: .caseInsensitive)
        }
        for name in CourseLists.all {
            let text = name.replacing(/["'״׳]/, with: "").replacing(/[־–-]/, with: " ")
            #expect(words.contains { $0.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil }, "\(name)")
        }
        #if canImport(UIKit)
        for name in CourseLists.all { #expect(CourseArt.family(of: name) != "pages", "\(name)") }
        #endif
        #expect(CourseLists.fields.count == 12 && CourseLists.fields.allSatisfy { $0.courses.count == 14 && Set($0.courses).count == 14 })
    }

    /// Once more, after three notebooks were written in, and only to whoever learns for a degree.
    @Test func anAccountIsOfferedOnceMoreAndThenNotAgain() throws {
        let store = NotebookStore(directory: tempDirectory()), kept = try scratch()
        at(.degree).finish(in: kept)
        func isDue(_ state: SederConnection.State = .signedOut) -> Bool { SederDesk.offersSignUp(store, state: state, settings: kept) }
        for number in 1...3 {
            #expect(!isDue())
            let made = store.create(title: "מחברת \(number)")
            store.save([PageElement(frame: CGRect(x: 0, y: 0, width: 100, height: 40), kind: .text(TextBody(string: "שלום")))], notebook: made.id, page: made.pages[0].id)
        }
        #expect(isDue() && !isDue(.connected) && !isDue(.needsSignIn))
        kept.set(true, forKey: OpeningAnswers.wasOffered)
        #expect(!isDue())
        kept.removeObject(forKey: OpeningAnswers.wasOffered)
        at(.high).finish(in: kept)
        #expect(!isDue())
    }

    /// The box on the first page says only what is so on this iPad.
    @Test func whatIsTriedGoesByTheSettings() throws {
        let kept = try scratch()
        Tries.start(in: kept)
        #expect(kept.integer(forKey: Tries.key) == 1 && Tries.after(1) == 2 && Tries.after(2) == 3 && Tries.after(3) == 0)
        #expect(!Tries.Hand(snaps: true, defaults: kept).holds) // no pencil was here yet
        kept.set(true, forKey: InputSettings.pencilSeen)
        #expect(Tries.Hand(snaps: true, defaults: kept) == Tries.Hand() && !Tries.Hand(snaps: false, defaults: kept).holds)
        #expect(Tries.words(2, done: false, .init()).title.contains("בשתי אצבעות"))
        #expect(!Tries.words(2, done: false, .init(twoFingers: false)).title.contains("אצבעות"))
        #expect(Tries.words(2, done: true, .init(threeFingers: false)).line.isEmpty)
        #expect(Tries.words(3, done: false, .init()).title != Tries.words(3, done: false, .init(holds: false)).title)
    }
}

#if canImport(UIKit)
import SwiftUI
import UIKit

struct ColourChoiceTests {
    /// While something moves, the system asks a colour which it is away from the main thread. One
    /// that could only answer on it stopped the app as the first page said that a line was gone.
    @Test func everyColourChoosesAwayFromTheMainThread() async {
        let tones = CourseTones(colour: "blue", shade: nil)
        let colours = [UIColor(tones.stage), UIColor(tones.card), UIColor(tones.cardWords), tones.ground, UIColor(Color.marker), .text]
        let (light, dark) = await Task.detached {
            let looks = [UIUserInterfaceStyle.light, .dark].map { UITraitCollection(userInterfaceStyle: $0) }
            return (colours.map { $0.resolvedColor(with: looks[0]) }, colours.map { $0.resolvedColor(with: looks[1]) })
        }.value
        for (day, night) in zip(light, dark) { #expect(day != night) }
    }
}
#endif
