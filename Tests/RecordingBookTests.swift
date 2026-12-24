import Foundation
import Testing
@testable import SederNotebook

/// Times of day, files and what the student sees of them, with no sound at all.
struct RecordingBookTests {
    typealias Book = RecordingBook
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let a = UUID(), b = UUID()

    /// One recording that stopped for a call: 100 seconds, 50 seconds of nothing, 60 seconds more.
    var paused: Book {
        var book = Book()
        book.sounds = [.init(id: a, file: "a.aac", seconds: 100), .init(id: b, file: "b.aac", seconds: 60)]
        book.spans = [.init(sound: b, at: start.addingTimeInterval(150), seconds: 60), .init(sound: a, at: start, seconds: 100)]
        book.recordings = [.init(title: "הקלטה 1", made: start, clips: [.init(sound: a, from: 0, to: 100), .init(sound: b, from: 0, to: 60)])]
        return book
    }

    private func second(_ book: Book, after seconds: Double, in recording: Int = 0) -> Double? {
        book.map.moment(at: start.addingTimeInterval(seconds)).flatMap { book.recordings[recording].second(of: $0) }
    }

    @Test func aStrokeFindsItsSecondAcrossAPause() {
        #expect(second(paused, after: -1) == nil)
        #expect(second(paused, after: 40) == 40)
        #expect(second(paused, after: 120) == nil) // nothing was recorded then
        #expect(second(paused, after: 160) == 110) // the pause takes no time in the recording
        #expect(second(paused, after: 211) == nil)
    }

    @Test func aTrimKeepsTheInkOnItsMoment() {
        var book = paused
        book.trim(book.recordings[0].id, from: 30, to: 120)
        #expect(book.recordings[0].seconds == 90)
        #expect(second(book, after: 40) == 10)
        #expect(second(book, after: 160) == 80)
        #expect(second(book, after: 10) == nil) // its sound was cut away
        // Nothing is kept: the recording stays as it was.
        book.trim(book.recordings[0].id, from: 500, to: 600)
        #expect(book.recordings[0].seconds == 90)
    }

    @Test func aSplitGivesEachPartItsInk() throws {
        var book = paused
        let part = book.split(book.recordings[0].id, at: 70) // a check cannot hold a call that changes the book
        let rest = try #require(part)
        #expect(book.recordings.map(\.seconds) == [70, 90])
        #expect(book.recordings[1].id == rest)
        #expect(second(book, after: 40, in: 0) == 40)
        #expect(second(book, after: 80, in: 0) == nil)
        #expect(second(book, after: 80, in: 1) == 10)
        #expect(second(book, after: 160, in: 1) == 40)
        let moment = try #require(book.map.moment(at: start.addingTimeInterval(80)))
        #expect(book.place(of: moment, first: book.recordings[0].id)?.recording == rest)
        // At its very ends there is nothing to cut.
        let ends = [book.split(rest, at: 0), book.split(rest, at: 90)]
        #expect(ends == [nil, nil])
    }

    @Test func aMergeIsTheSplitTakenBack() {
        var book = paused
        book.split(book.recordings[0].id, at: 70)
        book.merge(Set(book.recordings.map(\.id)))
        #expect(book.recordings.count == 1)
        #expect(book.recordings[0].seconds == 160)
        #expect(second(book, after: 80) == 80)
        #expect(second(book, after: 160) == 110)
    }

    @Test func inkWrittenWhilePlayingIsTiedToWhatWasHeard() {
        var book = paused
        // A day later it is played from second 90, at speed 2, for 10 seconds: 20 seconds of it,
        // the first 10 in one file and the rest in the next.
        let later = start.addingTimeInterval(86_400)
        book.spans += book.recordings[0].spans(from: 90, to: 110, at: later, rate: 2)
        func heard(_ passed: Double) -> Double? {
            book.map.moment(at: later.addingTimeInterval(passed)).flatMap { book.recordings[0].second(of: $0) }
        }
        #expect(heard(2) == 94)
        #expect(heard(7) == 104)
        #expect(heard(11) == nil)
        #expect(second(book, after: 40) == 40)
    }

    @Test func theOrderIsTheStudents() {
        var book = Book()
        book.recordings = ["א", "ב", "ג"].map { .init(title: $0, made: start) }
        book.recordings.append(.init(title: "ד", made: start, deleted: start))
        book.move(fromOffsets: [0], toOffset: 3)
        #expect(book.recordings.map(\.title) == ["ב", "ג", "א", "ד"])
        book.move(fromOffsets: [2], toOffset: 0)
        #expect(book.live.map(\.title) == ["א", "ב", "ג"])
    }

    @Test func aFileGoesOnlyWithTheLastRecordingThatNeedsIt() {
        var book = paused
        let first = book.recordings[0].id
        book.split(first, at: 100)
        book.trash([first], at: start)
        #expect(book.live.count == 1)
        let early = book.purge(before: start) // not old enough
        #expect(early.isEmpty)
        let gone = book.purge(before: start.addingTimeInterval(1))
        #expect(gone == ["a.aac"])
        #expect(book.sounds.map(\.id) == [b])
        #expect(book.spans.map(\.sound) == [b])
    }

    /// A part that is cut out whole waits in the trash its days, and comes back from it with its ink.
    @Test func aPartThatIsCutOutWholeGoesToTheTrashAndNotFromTheDisk() throws {
        var book = paused
        book.trim(book.recordings[0].id, from: 0, to: 60, at: start) // all of the second file is cut
        #expect(book.live.count == 1 && book.trashed.count == 1)
        let early = book.purge(before: start) // the next launch
        #expect(early.isEmpty && book.sounds.count == 2)
        let cut = try #require(book.trashed.first)
        #expect(cut.clips == [.init(sound: b, from: 0, to: 60)])
        book.restore(cut.id)
        #expect(second(book, after: 160, in: 1) == 10)

        var old = paused
        old.trim(old.recordings[0].id, from: 0, to: 60, at: start)
        let gone = old.purge(before: start.addingTimeInterval(1))
        #expect(gone == ["b.aac"])
    }

    @Test func namesAreCountedAndNeverEmpty() {
        var book = Book()
        book.recordings = [.init(title: book.nextTitle, made: start)]
        #expect(book.recordings[0].title == "הקלטה 1")
        #expect(book.nextTitle == "הקלטה 2")
        book.rename(book.recordings[0].id, to: "  ")
        #expect(book.recordings[0].title == "הקלטה 1")
        book.rename(book.recordings[0].id, to: " שיעור 4 ")
        #expect(book.recordings[0].title == "שיעור 4")
    }

    @Test func itIsReadBackAsWritten() throws {
        var book = paused
        book.added[UUID().uuidString] = start
        #expect(try JSONDecoder().decode(Book.self, from: JSONEncoder().encode(book)) == book)
    }
}
