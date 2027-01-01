import Foundation
import Observation

/// What the student set: the minutes of a round and of a break, and how many rounds.
nonisolated struct StudyPlan: Codable, Equatable, Sendable {
    var study = 45
    var rest = 15
    var rounds = 2

    static let studies = [15, 30, 45, 60]
    static let rests = [5, 10, 15, 20, 25]
    static let counts = [1, 2, 4, 6, 8]
    static let restRange = 5...60
    static let countRange = 1...12
    /// What a key adds to minutes of one's own.
    static let step = 5

    /// One round is an exam, which can be long.
    var studyRange: ClosedRange<Int> { Self.step...(rounds == 1 ? 240 : 120) }

    /// With every number inside its range, also when what was kept is not.
    var fitting: StudyPlan {
        func fit(_ number: Int, _ range: ClosedRange<Int>) -> Int { min(max(number, range.lowerBound), range.upperBound) }
        var plan = self
        plan.rounds = fit(rounds, Self.countRange)
        plan.study = fit(study, plan.studyRange)
        plan.rest = fit(rest, Self.restRange)
        return plan
    }

    /// The rounds and the breaks between them. After the last round there is none.
    var parts: Int { rounds * 2 - 1 }

    func length(of part: Int) -> TimeInterval { TimeInterval((part.isMultiple(of: 2) ? study : rest) * 60) }
}

/// What the end of a part brings.
nonisolated enum StudyTurn: Equatable, Sendable {
    case study(round: Int, of: Int)
    case rest(minutes: Int)
    case over(rounds: Int)

    var words: String {
        switch self {
        case .study(let round, let rounds): "ההפסקה נגמרה. סבב \(round) מתוך \(rounds)."
        case .rest(let minutes): "הסבב נגמר. הפסקה של \(StudyTimer.words(minutes: minutes))."
        case .over(let rounds): rounds == 1 ? "הזמן נגמר." : "כל הסבבים נגמרו."
        }
    }

    /// For how long it is still news. The end of all of it waits for a student who was away.
    var lasts: TimeInterval {
        if case .over = self { 3600 } else { 10 }
    }
}

/// A timer that was started: rounds of study with breaks between them. It keeps the moment a part
/// ends and not what is left, so nothing has to run for it to go on.
nonisolated struct StudyTimer: Codable, Equatable, Sendable {
    nonisolated enum Clock: Codable, Equatable, Sendable {
        case runs(until: Date)
        case held(left: TimeInterval)
    }

    let plan: StudyPlan
    /// From 0: an even one is a round, an odd one the break after it.
    private(set) var part = 0
    private(set) var clock: Clock

    init(_ plan: StudyPlan, at now: Date) {
        self.plan = plan.fitting
        clock = .runs(until: now + self.plan.length(of: 0))
    }

    var isRest: Bool { !part.isMultiple(of: 2) }
    /// From 1. A break belongs to the round before it.
    var round: Int { part / 2 + 1 }
    var length: TimeInterval { plan.length(of: part) }
    var isHeld: Bool { if case .held = clock { true } else { false } }

    func left(at now: Date) -> TimeInterval {
        let left = switch clock {
        case .runs(let end): end.timeIntervalSince(now)
        case .held(let left): left
        }
        return min(max(0, left), length)
    }

    /// How much of a round is behind the student, from 0 to 1.
    func filled(_ round: Int, at now: Date) -> Double {
        if round != self.round { return round < self.round ? 1 : 0 }
        return isRest ? 1 : 1 - left(at: now) / length
    }

    /// Goes through every part that has ended by now. False when that was the last one.
    mutating func advance(to now: Date) -> Bool {
        while case .runs(let end) = clock, end <= now {
            guard part + 1 < plan.parts else { return false }
            part += 1
            clock = .runs(until: end + length)
        }
        return true
    }

    mutating func hold(at now: Date) { clock = .held(left: left(at: now)) }
    mutating func go(at now: Date) { clock = .runs(until: now + left(at: now)) }

    mutating func endRest(at now: Date) {
        guard isRest else { return }
        part += 1
        clock = .runs(until: now + length)
    }

    /// The clock of the iPad was moved by this much, and the student did not study any more or less.
    mutating func shift(by moved: TimeInterval) {
        if case .runs(let end) = clock { clock = .runs(until: end + moved) }
    }

    /// No part has more left than its length. It would when the clock went back while the app was closed.
    /// ponytail: a clock moved by less, or forward, while the app is closed is taken for time that
    /// passed. Telling them apart needs a time from outside the iPad.
    mutating func fit(at now: Date) {
        if case .runs(let end) = clock, end.timeIntervalSince(now) > length { clock = .runs(until: now + length) }
    }

    /// What comes when a part ends.
    func turn(after part: Int) -> StudyTurn {
        if part + 1 >= plan.parts { return .over(rounds: plan.rounds) }
        return part.isMultiple(of: 2) ? .rest(minutes: plan.rest) : .study(round: part / 2 + 2, of: plan.rounds)
    }

    /// Every end that is still to come. None while it is held.
    var coming: [(at: Date, turn: StudyTurn)] {
        guard case .runs(var end) = clock else { return [] }
        return (part..<plan.parts).map { part in
            defer { end += plan.length(of: part + 1) }
            return (end, turn(after: part))
        }
    }

    /// Whether what was read from the disk can be true.
    var isWhole: Bool {
        let time = switch clock {
        case .runs(let end): end.timeIntervalSinceReferenceDate
        case .held(let left): left
        }
        return plan == plan.fitting && (0..<plan.parts).contains(part) && time.isFinite
    }

    // MARK: In words

    static func words(minutes: Int) -> String {
        switch minutes {
        case 1: "דקה"
        case 2: "שתי דקות"
        default: "\(minutes) דקות"
        }
    }

    /// What is left, in whole minutes: read aloud, it changes once a minute.
    func leftInWords(at now: Date) -> String {
        let left = left(at: now)
        return left < 60 ? "פחות מדקה" : Self.words(minutes: Int((left / 60).rounded(.up)))
    }
}

/// The app's one timer, whatever notebook or window is open. What it says changes when a part ends or
/// the student presses a key, and never as a second passes: only the card looks at the time.
@Observable
final class StudyClock {
    private(set) var timer: StudyTimer?
    /// What has just ended or begun, until a card has shown it.
    private(set) var said: StudyTurn?
    /// Goes up with each thing said.
    private(set) var turns = 0
    /// The last choice, offered the next time.
    private(set) var plan: StudyPlan
    /// The card shows its keys.
    var isOpen = false

    @ObservationIgnored private var saidAt = Date.distantPast
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let bell: Bell
    @ObservationIgnored private let say: (String) -> Void
    @ObservationIgnored let now: () -> Date
    /// Seconds that no one can set, to notice a clock that was.
    @ObservationIgnored private let uptime: () -> TimeInterval
    @ObservationIgnored private var anchor: (wall: Date, up: TimeInterval)
    @ObservationIgnored private var waiting: Task<Void, Never>?

    static let timerKey = "study.timer", planKey = "study.plan"

    init(defaults: UserDefaults, bell: Bell, say: @escaping (String) -> Void = { _ in },
         now: @escaping () -> Date = { Date() }, uptime: @escaping () -> TimeInterval = StudyClock.steady()) {
        (self.defaults, self.bell, self.say, self.now, self.uptime) = (defaults, bell, say, now, uptime)
        anchor = (now(), uptime())
        plan = Self.read(StudyPlan.self, Self.planKey, in: defaults)?.fitting ?? StudyPlan()
        timer = Self.read(StudyTimer.self, Self.timerKey, in: defaults).flatMap { $0.isWhole ? $0 : nil }
        catchUp()
        // For as long as the app is open, as this is.
        NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.catchUp() }
        }
    }

    // MARK: The student's keys

    func start(_ plan: StudyPlan) {
        self.plan = plan.fitting
        keep(self.plan, Self.planKey)
        (said, isOpen) = (nil, false)
        anchor = (now(), uptime())
        change(to: StudyTimer(self.plan, at: now()))
        // The iPad puts the question once. Refused, everything else is as it was.
        Task {
            _ = await bell.ask()
            ring()
        }
    }

    func hold() { edit { $0.hold(at: now()) } }
    func go() { edit { $0.go(at: now()) } }
    func endRest() { edit { $0.endRest(at: now()) } }

    func end() {
        (said, isOpen) = (nil, false)
        change(to: nil)
    }

    /// The line was on the page for long enough.
    func heard() { said = nil }

    // MARK: Time

    /// Goes to where the timer should be by now. When a part ends, when the clock is set, and when a
    /// card comes to the screen.
    func catchUp() {
        let time = now(), up = uptime()
        let moved = time.timeIntervalSince(anchor.wall) - (up - anchor.up)
        anchor = (time, up)
        if let said, time.timeIntervalSince(saidAt) > said.lasts { self.said = nil }
        guard let timer else { return }
        var next = timer
        if abs(moved) > 2 { next.shift(by: moved) }
        next.fit(at: time)
        // A part that ended leaves the lines that wait as they are: the iPad may be about to show its own,
        // and that is the only word of it where no card is on the screen.
        let isMoved = next != timer
        if next.advance(to: time) {
            let began = next.part == timer.part ? nil : time.addingTimeInterval(next.left(at: time) - next.length)
            if next == timer { wait() } else { change(to: next, rings: isMoved) }
            if let began { tell(next.turn(after: next.part - 1), at: began) }
        } else {
            guard case .runs(let end) = next.clock else { return }
            isOpen = false
            change(to: nil, rings: false)
            tell(next.turn(after: next.part), at: end)
        }
    }

    private func tell(_ turn: StudyTurn, at moment: Date) {
        guard now().timeIntervalSince(moment) <= turn.lasts else { return }
        (said, saidAt) = (turn, moment)
        turns += 1
        say(turn.words)
    }

    private func edit(_ change: (inout StudyTimer) -> Void) {
        catchUp() // a part may have ended under the finger
        guard var next = timer else { return }
        change(&next)
        self.change(to: next)
    }

    private func change(to next: StudyTimer?, rings: Bool = true) {
        timer = next
        keep(next, Self.timerKey)
        if rings { ring() }
        wait()
    }

    private func ring() {
        bell.set((timer?.coming ?? []).map { Reminder(at: $0.at, title: "שעון לימוד", body: $0.turn.words) })
    }

    /// One sleep to the end of the part, and nothing in between.
    private func wait() {
        waiting?.cancel()
        waiting = nil
        guard case .runs(let end) = timer?.clock else { return }
        let left = max(0.05, end.timeIntervalSince(now()))
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(left))
            if !Task.isCancelled { self?.catchUp() }
        }
    }

    // MARK: What is kept

    private func keep(_ value: (some Encodable)?, _ key: String) {
        defaults.set(value.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
    }

    private static func read<Value: Decodable>(_ type: Value.Type, _ key: String, in defaults: UserDefaults) -> Value? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    /// Seconds since now, also while the iPad sleeps.
    static func steady() -> () -> TimeInterval {
        let start = ContinuousClock.now
        return { (ContinuousClock.now - start) / .seconds(1) }
    }
}

/// Where the card lies over the page: in a corner, past everything that has a place there. The sides
/// are the screen's own and not where a line starts.
struct StudyCardPlace: Equatable {
    /// Of the page area.
    var width: CGFloat
    /// The side the box of tools stands at, if it does.
    var dock: ToolBarDock?
    /// The choices of the tool in hand are open, and the box is that much thicker.
    var isThick = false
    /// Only the page is on the screen.
    var focused = false
    /// How far down the bar and what is said under it reach.
    var above: CGFloat = 0
    /// How far up what lies along the whole foot reaches.
    var below: CGFloat = 0
    /// What lies in the middle of the foot, over that.
    var middle = CGSize.zero

    static let gap: CGFloat = 8

    /// How far a card this wide lies from the side of the page area, and from its top or bottom.
    /// `taken` is a corner that a key of focus lies in.
    func inset(card: CGFloat, top: Bool, right: Bool, taken: Bool = false) -> CGSize {
        let edge: CGFloat = focused ? 24 : ToolBarLayout.edge
        let thick = isThick ? ToolBarLayout.stripHeight : 0
        let side = dock == (right ? .right : .left) ? ToolBarLayout.top + thick : edge
        let key: CGFloat = taken ? ToolBarLayout.height + Self.gap : 0
        if top { return CGSize(width: side, height: max(edge + key, above + Self.gap)) }
        let reaches = side + card + Self.gap > (width - middle.width) / 2
        let over: CGFloat = reaches && middle.height > 0 ? middle.height + Self.gap : 0
        return CGSize(width: side, height: max(edge + key, below + (dock == .bottom ? thick : 0) + Self.gap + over))
    }
}
