import CoreGraphics
import Foundation
import Observation
import Testing
@testable import SederNotebook

/// Rounds of study with breaks between them. The time is handed in, so no test waits.
@Suite struct StudyTimerTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func minutes(_ count: Double) -> TimeInterval { count * 60 }

    // MARK: One timer

    @Test func aRoundThenABreakThenARound() {
        var timer = StudyTimer(StudyPlan(study: 45, rest: 15, rounds: 2), at: start)
        #expect(timer.left(at: start) == minutes(45) && !timer.isRest && timer.round == 1)
        var goesOn = timer.advance(to: start + minutes(45))
        #expect(goesOn)
        #expect(timer.isRest && timer.round == 1 && timer.left(at: start + minutes(50)) == minutes(10))
        goesOn = timer.advance(to: start + minutes(60))
        #expect(goesOn)
        #expect(!timer.isRest && timer.round == 2)
        goesOn = timer.advance(to: start + minutes(105))
        #expect(!goesOn)
    }

    /// It keeps the moment a part ends, so a night in the drawer is only a later time.
    @Test func partsThatPassedUnseenAreCounted() {
        var timer = StudyTimer(StudyPlan(study: 30, rest: 10, rounds: 4), at: start)
        var goesOn = timer.advance(to: start + minutes(30 + 10 + 30 + 4))
        #expect(goesOn)
        #expect(timer.isRest && timer.round == 2)
        #expect(timer.left(at: start + minutes(74)) == minutes(6))
        goesOn = timer.advance(to: start + minutes(24 * 60))
        #expect(!goesOn)
    }

    @Test func oneRoundOfFourHoursHasNoBreak() {
        var timer = StudyTimer(StudyPlan(study: 240, rest: 15, rounds: 1), at: start)
        #expect(timer.left(at: start) == minutes(240))
        #expect(timer.coming.map { $0.turn } == [.over(rounds: 1)])
        var goesOn = timer.advance(to: start + minutes(239))
        #expect(goesOn)
        goesOn = timer.advance(to: start + minutes(240))
        #expect(!goesOn)
    }

    @Test func heldTimeDoesNotPass() {
        var timer = StudyTimer(StudyPlan(), at: start)
        timer.hold(at: start + minutes(20))
        #expect(timer.isHeld && timer.coming.isEmpty)
        let goesOn = timer.advance(to: start + minutes(900))
        #expect(goesOn)
        #expect(timer.left(at: start + minutes(900)) == minutes(25))
        timer.go(at: start + minutes(900))
        #expect(timer.left(at: start + minutes(905)) == minutes(20))
    }

    @Test func aBreakIsEndedEarlyAndARoundIsNot() {
        var timer = StudyTimer(StudyPlan(), at: start)
        timer.endRest(at: start)
        #expect(timer.part == 0)
        _ = timer.advance(to: start + minutes(45))
        timer.endRest(at: start + minutes(47))
        #expect(timer.round == 2 && !timer.isRest && timer.left(at: start + minutes(47)) == minutes(45))
    }

    @Test func aSegmentFillsForEachRound() {
        var timer = StudyTimer(StudyPlan(study: 60, rest: 10, rounds: 2), at: start)
        #expect(timer.filled(1, at: start + minutes(15)) == 0.25 && timer.filled(2, at: start + minutes(15)) == 0)
        _ = timer.advance(to: start + minutes(65))
        #expect(timer.filled(1, at: start + minutes(65)) == 1 && timer.filled(2, at: start + minutes(65)) == 0)
    }

    @Test func everyEndToComeHasItsLine() {
        let coming = StudyTimer(StudyPlan(study: 45, rest: 15, rounds: 2), at: start).coming
        #expect(coming.map { $0.at } == [45, 60, 105].map { start + minutes($0) })
        #expect(coming.map { $0.turn.words } == ["הסבב נגמר. הפסקה של 15 דקות.", "ההפסקה נגמרה. סבב 2 מתוך 2.", "כל הסבבים נגמרו."])
        #expect(StudyTurn.over(rounds: 1).words == "הזמן נגמר.")
    }

    /// The longest plan does not reach what the iPad holds for an app.
    @Test func theMostRoundsFitTheIPadsList() {
        #expect(StudyPlan(study: 5, rest: 5, rounds: StudyPlan.countRange.upperBound).parts <= Ring.most)
    }

    @Test func numbersOutOfRangeAreBroughtIn() {
        #expect(StudyPlan(study: 240, rest: 0, rounds: 1).fitting == StudyPlan(study: 240, rest: 5, rounds: 1))
        #expect(StudyPlan(study: 240, rest: 90, rounds: 2).fitting == StudyPlan(study: 120, rest: 60, rounds: 2))
        #expect(StudyPlan(study: -3, rest: 10, rounds: 900).fitting == StudyPlan(study: 5, rest: 10, rounds: 12))
        #expect(StudyPlan().fitting == StudyPlan(study: 45, rest: 15, rounds: 2))
    }

    @Test func timeIsReadInWholeMinutes() {
        let timer = StudyTimer(StudyPlan(), at: start)
        #expect(timer.leftInWords(at: start) == "45 דקות")
        #expect(timer.leftInWords(at: start + 1) == "45 דקות")
        #expect(timer.leftInWords(at: start + minutes(43)) == "שתי דקות")
        #expect(timer.leftInWords(at: start + minutes(44)) == "דקה")
        #expect(timer.leftInWords(at: start + minutes(44.5)) == "פחות מדקה")
    }

    // MARK: The app's timer

    /// An iPad whose clock and defaults are the test's own.
    @MainActor private final class Desk {
        var time: Date
        var up: TimeInterval = 1000
        var rung: [[Reminder]] = []
        var said: [String] = []
        var asked = 0
        var allows = true
        let defaults: UserDefaults

        init(_ time: Date) {
            self.time = time
            defaults = UserDefaults(suiteName: "study.\(UUID().uuidString)")!
        }

        /// As the app does when it opens.
        func open() -> StudyClock {
            StudyClock(defaults: defaults, bell: Bell(isAllowed: { self.allows }, ask: { self.asked += 1; return self.allows }, set: { self.rung.append($0) }),
                       say: { self.said.append($0) }, now: { self.time }, uptime: { self.up })
        }

        func pass(_ minutes: Double) {
            time += minutes * 60
            up += minutes * 60
        }
    }

    @Test func itGoesOnAfterTheAppWasClosed() {
        let desk = Desk(start)
        desk.open().start(StudyPlan(study: 30, rest: 10, rounds: 2))
        desk.pass(35)
        let clock = desk.open()
        #expect(clock.timer?.isRest == true && clock.timer?.left(at: desk.time) == minutes(5))
        // The break began five minutes ago: that is no longer news.
        #expect(clock.said == nil)
        #expect(clock.plan == StudyPlan(study: 30, rest: 10, rounds: 2))
    }

    @Test func oneThatEndedWhileTheAppWasClosedIsSaidOnce() {
        let desk = Desk(start)
        desk.open().start(StudyPlan(study: 30, rest: 10, rounds: 1))
        desk.pass(50)
        let clock = desk.open()
        #expect(clock.timer == nil && clock.said == .over(rounds: 1))
        #expect(desk.open().said == nil)
    }

    @Test func oneThatEndedYesterdayIsNotSaid() {
        let desk = Desk(start)
        desk.open().start(StudyPlan())
        desk.pass(24 * 60)
        let clock = desk.open()
        #expect(clock.timer == nil && clock.said == nil && desk.said.isEmpty)
    }

    @Test func heldThenClosedItWaits() {
        let desk = Desk(start)
        let first = desk.open()
        first.start(StudyPlan())
        desk.pass(20)
        first.hold()
        #expect(desk.rung.last?.isEmpty == true)
        desk.pass(600)
        let clock = desk.open()
        #expect(clock.timer?.isHeld == true && clock.timer?.left(at: desk.time) == minutes(25))
        clock.go()
        #expect(desk.rung.last?.first?.at == desk.time + minutes(25))
    }

    @Test func whatIsBrokenOnTheDiskIsNoTimer() {
        let desk = Desk(start)
        desk.defaults.set(Data("no".utf8), forKey: StudyClock.timerKey)
        desk.defaults.set(Data(#"{"study":-9,"rest":15,"rounds":0}"#.utf8), forKey: StudyClock.planKey)
        let clock = desk.open()
        #expect(clock.timer == nil && clock.plan == StudyPlan(study: 5, rest: 15, rounds: 1))
    }

    /// The student set the iPad's clock an hour ahead, and then back.
    @Test func aClockThatIsSetMovesNothing() {
        let desk = Desk(start)
        let clock = desk.open()
        clock.start(StudyPlan())
        desk.pass(10)
        desk.time += minutes(60)
        clock.catchUp()
        #expect(clock.timer?.left(at: desk.time) == minutes(35) && clock.timer?.isRest == false)
        #expect(desk.rung.last?.first?.at == desk.time + minutes(35))
        desk.time -= minutes(90)
        clock.catchUp()
        #expect(clock.timer?.left(at: desk.time) == minutes(35))
    }

    @Test func aClockSetBackWhileClosedLeavesAtMostOneWholeRound() {
        let desk = Desk(start)
        desk.open().start(StudyPlan())
        desk.time -= minutes(300)
        let clock = desk.open()
        #expect(clock.timer?.left(at: desk.time) == minutes(45))
        desk.pass(45)
        clock.catchUp()
        #expect(clock.timer?.isRest == true)
    }

    /// The moment a part ends is the same moment in every time zone.
    @Test func whatIsKeptHoldsNoTimeZone() throws {
        let desk = Desk(start)
        desk.open().start(StudyPlan())
        let kept = try #require(desk.defaults.data(forKey: StudyClock.timerKey))
        #expect(try JSONDecoder().decode(StudyTimer.self, from: kept).clock == .runs(until: start + minutes(45)))
    }

    @Test func aRefusalChangesNothingElse() async throws {
        let desk = Desk(start)
        desk.allows = false
        let clock = desk.open()
        clock.start(StudyPlan())
        try await until { desk.asked == 1 }
        #expect(clock.timer?.left(at: desk.time) == minutes(45))
        desk.pass(45)
        clock.catchUp()
        #expect(clock.timer?.isRest == true && clock.said == .rest(minutes: 15) && desk.said == ["הסבב נגמר. הפסקה של 15 דקות."])
    }

    @Test func openingTheAppAsksNothing() async throws {
        let desk = Desk(start)
        _ = desk.open()
        try await Task.sleep(for: .milliseconds(20))
        #expect(desk.asked == 0 && desk.rung.isEmpty)
    }

    @Test func endingItTakesItsLinesAway() {
        let desk = Desk(start)
        let clock = desk.open()
        clock.start(StudyPlan())
        #expect(desk.rung.last?.count == 3)
        clock.end()
        #expect(clock.timer == nil && clock.said == nil && desk.rung.last?.isEmpty == true)
        #expect(desk.open().timer == nil)
    }

    /// The iPad shows its line as the part ends, at the moment the app sees it too. To set the lines
    /// anew then would take that one away before it was shown.
    @Test func aPartThatEndsTakesNoLineAway() {
        let desk = Desk(start)
        let clock = desk.open()
        clock.start(StudyPlan())
        let rung = desk.rung.count
        for part in [45.0, 15, 45] {
            desk.pass(part)
            clock.catchUp()
        }
        #expect(clock.timer == nil && clock.said == .over(rounds: 2) && desk.rung.count == rung)
    }

    /// The sleep to the end of a part ends by itself, with nobody asking.
    @Test func aPartEndsByItself() async throws {
        let defaults = try #require(UserDefaults(suiteName: "study.\(UUID().uuidString)"))
        // A round with a tenth of a second left, as the disk would hold it.
        let timer = StudyTimer(StudyPlan(), at: Date() - minutes(45) + 0.1)
        defaults.set(try JSONEncoder().encode(timer), forKey: StudyClock.timerKey)
        let clock = StudyClock(defaults: defaults, bell: .silent)
        #expect(clock.timer?.isRest == false)
        try await until { clock.timer?.isRest == true }
        #expect(clock.said == .rest(minutes: 15))
    }

    /// The page is drawn again when something it reads of the timer changes. As the seconds pass
    /// nothing does, however often the time is looked at.
    @Test func nothingChangesAsSecondsPass() {
        let desk = Desk(start)
        let clock = desk.open()
        clock.start(StudyPlan())
        let changes = Changes()
        withObservationTracking {
            _ = (clock.timer, clock.said, clock.turns, clock.isOpen, clock.plan)
        } onChange: { changes.count += 1 }
        let rung = desk.rung.count
        for _ in 0..<(44 * 60) {
            desk.pass(1 / 60)
            clock.catchUp()
        }
        #expect(changes.count == 0 && desk.rung.count == rung)
        desk.pass(1)
        clock.catchUp()
        #expect(changes.count == 1)
    }

    nonisolated private final class Changes: @unchecked Sendable { var count = 0 }

    // MARK: Where the card lies

    /// The frames of what stands on a page 1000 high, as the notebook lays them out.
    @Test(arguments: [590, 820, 1180] as [CGFloat], [ToolBarDock.bottom, .top, .left, .right])
    func theCardLiesOverNoTool(width: CGFloat, dock: ToolBarDock) {
        let height: CGFloat = 1000, card = CGSize(width: 210, height: 110)
        let atFoot = dock == .bottom ? ToolBarLayout.top - ToolBarLayout.margin : 0
        // The keys at the top, and with them a recording and its player.
        let bar = CGRect(x: 0, y: 0, width: width, height: 180)
        let number = CGRect(x: width / 2 - 95, y: height - 16 - atFoot - 44, width: 190, height: 44)
        let box: CGRect = switch dock {
        case .bottom: CGRect(x: 0, y: height - 54, width: width, height: 44)
        case .top: CGRect(x: 0, y: 10, width: width, height: 44)
        case .left: CGRect(x: 10, y: 64, width: 44, height: height - 74)
        case .right: CGRect(x: width - 54, y: 64, width: 44, height: height - 74)
        }
        let place = StudyCardPlace(width: width, dock: dock, above: bar.maxY, below: 16 + atFoot - StudyCardPlace.gap, middle: number.size)
        for top in [true, false] {
            for right in [true, false] {
                let inset = place.inset(card: card.width, top: top, right: right)
                let frame = CGRect(x: right ? width - inset.width - card.width : inset.width, y: top ? inset.height : height - inset.height - card.height,
                                   width: card.width, height: card.height)
                for other in [bar, number, box] { #expect(!frame.intersects(other), "\(width) \(dock) top \(top) right \(right)") }
                #expect(CGRect(x: 0, y: 0, width: width, height: height).contains(frame))
            }
        }
    }

    /// Only the page: the card goes past the key that brings the bars back, and nothing else moves it.
    @Test func inFocusItMakesRoomForTheKeyInItsCorner() {
        let place = StudyCardPlace(width: 820, focused: true)
        #expect(place.inset(card: 90, top: false, right: false) == CGSize(width: 24, height: 24))
        #expect(place.inset(card: 90, top: false, right: false, taken: true) == CGSize(width: 24, height: 24 + 44 + 8))
    }

    /// The box grows by a row when the choices of a tool open in it, and only at the side it stands.
    @Test func itMakesRoomForTheChoicesOfATool() {
        for dock in [ToolBarDock.left, .right, .bottom, .top] {
            let place = StudyCardPlace(width: 820, dock: dock, below: 60)
            var thick = place
            thick.isThick = true
            for right in [true, false] {
                let (before, after) = (place.inset(card: 200, top: false, right: right), thick.inset(card: 200, top: false, right: right))
                #expect(after.width - before.width == (dock == (right ? .right : .left) ? ToolBarLayout.stripHeight : 0))
                #expect(after.height - before.height == (dock == .bottom ? ToolBarLayout.stripHeight : 0))
            }
        }
    }

    @Test func itStandsOnTheWritingWindow() {
        let place = StudyCardPlace(width: 820, dock: .bottom, below: 300)
        #expect(place.inset(card: 200, top: false, right: true).height == 308)
        #expect(place.inset(card: 200, top: true, right: true).height < 100)
    }
}
