import Foundation
import Observation

/// What the connection to the platform brings to the library: the courses as subjects, today's
/// lessons, the dates ahead and the courses' files. The screens ask it, and it asks the platform
/// through `SederConnection`.
///
/// What the student wrote is sent only when they hand a question back, and then its pages alone
/// (`SederAnswers.swift`). In no state is a notebook moved, renamed or deleted by it. A page is added
/// to one only when the student asks for a file to be.
///
///     <library>/connection/<account>/ties.json            which subject and notebook belong to what (`Ties`)
///     <library>/connection/<account>/handed.json          the questions solved here, and what was handed back (`HandBacks`)
///     <library>/connection/<account>/sending/             the pictures of pages that were handed back and did not leave yet
///     <library>/connection/<account>/kept/answers.json    what the platform last said (`KeptAnswers`)
///     <library>/connection/<account>/kept/<sha256>.pdf    files brought ahead (`MaterialCache`)
///     <library>/connection/<account>/kept/<sha256>.docx   one that has no PDF, until its pages are made (`CoursePages`)
///
/// `kept` is in no backup of the iPad. It is not in the system's caches either: those are emptied
/// when the disk is full, and a lesson's slides are to be there in a room with no network.
@Observable
final class SederDesk {
    let connection: SederConnection
    private(set) var kept = KeptAnswers()
    private(set) var ties = Ties()
    /// The files on their way because the student asked, and since when.
    var coming: [UUID: Date] = [:]
    /// Why a file the student asked for did not come. Forgotten when the app comes to the front.
    var failed: [UUID: PenError] = [:]
    /// What such a file says of itself, when it came and could not be opened.
    var reasons: [UUID: String] = [:]
    /// The files with nothing to open here, neither a PDF nor an original of a kind that is made
    /// into pages, and when the platform said so: it may still be making one.
    var bare: [UUID: Date] = [:]
    /// Those of them that are no longer in the course.
    var gone: Set<UUID> = []
    /// The originals that gave no pages, by their hash. The next tap asks the platform again: it may
    /// have a PDF by then.
    @ObservationIgnored var unmade: Set<String> = []

    /// The questions chosen on the platform to be solved by hand, as it last said (`SederAsks.swift`).
    var asks: [PenAsk] = []
    /// Those that have their page here, while the platform is yet to be told.
    var opened: Set<UUID> = []
    /// Whether a pencil is down, of each notebook on the screen: nothing is asked meanwhile.
    @ObservationIgnored var pens: [ObjectIdentifier: () -> Bool] = [:]
    @ObservationIgnored var asksAsked = Date.distantPast
    /// When there was last something new to wait for: the app came to the front, or a question came.
    @ObservationIgnored var asksStirred = Date.distantPast
    /// The platform refused, and is not asked again before the app comes to the front.
    @ObservationIgnored var asksRest = false
    @ObservationIgnored var areAsksWanted = false
    @ObservationIgnored var telling: Task<Void, Never>?

    /// The questions this account solved here, and what was handed back of each (`SederAnswers.swift`).
    var handed = HandBacks()
    /// Why the last handing back of a question did not go through.
    var handTrouble: [UUID: HandTrouble] = [:]
    /// The question whose pages are on their way.
    var leaving: UUID?
    @ObservationIgnored var handing: Task<Void, Never>?
    /// Asks the system to let the app run on for some seconds after it is left. Gives what ends that.
    @ObservationIgnored let seconds: () -> () -> Void
    /// Ends the seconds that were asked for.
    @ObservationIgnored var endSeconds: (() -> Void)?
    /// What waits is not tried again before this.
    @ObservationIgnored var handNext = Date.distantPast

    @ObservationIgnored let store: NotebookStore
    @ObservationIgnored let lessons: LessonDesk
    @ObservationIgnored let settings: UserDefaults
    @ObservationIgnored let now: () -> Date
    /// Makes a new temporary PDF of an original.
    @ObservationIgnored let makePages: (URL) async throws -> URL
    /// The courses whose files are being asked for.
    var asking: Set<UUID> = []
    @ObservationIgnored private var isAsking = false
    @ObservationIgnored private var isWanted = false
    @ObservationIgnored private var isForced = false
    /// The day an account that was deleted from here is erased on. Until then signing in again keeps it.
    private(set) var erasedOn: Day? {
        didSet { settings.set(erasedOn?.name, forKey: Self.erasedKey) }
    }
    static let erasedKey = "seder.erasedOn"
    /// Files being brought ahead. Coming to the front again while it runs has it look again.
    @ObservationIgnored var bringing: Task<Void, Never>?
    @ObservationIgnored var isBringingWanted = false

    init(connection: SederConnection, store: NotebookStore, lessons: LessonDesk, settings: UserDefaults = .standard, now: @escaping () -> Date = { .now },
         pages: @escaping (URL) async throws -> URL = { try await CoursePages.pdf(of: $0) },
         seconds: @escaping () -> () -> Void = { SederDesk.moreSeconds() }) {
        (makePages, self.seconds) = (pages, seconds)
        (self.connection, self.store, self.lessons, self.settings, self.now) = (connection, store, lessons, settings, now)
        erasedOn = settings.string(forKey: Self.erasedKey).flatMap(Day.init(name:)).flatMap { $0 < Day(of: now()) ? nil : $0 }
        load()
    }

    /// The desk of this build. None in a build that was given no address: there nothing is asked,
    /// shown or written, and every screen is as it is without a platform.
    static func ofThisBuild(store: NotebookStore, lessons: LessonDesk, settings: UserDefaults) -> SederDesk? {
        SederConnection.builtInAddress.map {
            SederDesk(connection: SederConnection(address: $0, library: store.directory), store: store, lessons: lessons, settings: settings)
        }
    }

    /// Whether what the platform said is shown: to whoever is connected, also after their token
    /// ended. Not while the institution has it closed.
    var isShown: Bool { kept.me != nil && (connection.state == .connected || connection.state == .needsSignIn) }

    /// Whether the courses' files are open to the student.
    var hasFiles: Bool { isShown && kept.me?.can.material == true }

    // MARK: Asking

    /// At the opening and when the app comes to the front, and never by a timer. What was answered
    /// in the last ten minutes is not asked again.
    func refresh(anyway: Bool = false) async {
        (failed, reasons) = ([:], [:])
        show() // the day may have changed
        // An account of the notebook alone has nothing of what follows: no courses, and no questions.
        guard connection.state != .signedOut else { return await connection.notebook.refresh(anyway: anyway) }
        (isWanted, isForced) = (true, isForced || anyway)
        // One that was under way when the app was put aside ends with no answer: it is asked again.
        guard !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        while isWanted {
            isWanted = false
            // Who comes back from giving a consent is not to wait for it.
            if isForced || connection.missingConsent != nil || isOld(kept.asked) {
                isForced = false
                await ask()
            }
        }
        bringAhead()
        await connection.notebook.refresh() // nobody's any more, unless a key of it waits to be ended
    }

    func isOld(_ asked: Date) -> Bool { !(0..<600).contains(now().timeIntervalSince(asked)) }

    private func ask() async {
        do {
            kept.me = try await connection.whoAmI()
            erasedOn = nil // the account here is not the one that was deleted
            settleSubjects()
            kept.today = try await connection.ask { try await $0.today() }
            kept.asked = now()
            settleLessons()
        } catch PenError.closedByInstitution {
            kept.asked = now()
        } catch {} // no network, or a refusal the connection learned from: what was known stays
        keepAnswers()
        show()
        if erasedOn != nil, connection.state == .needsSignIn { await disconnect() }
    }

    /// A question came that was not known: its course, or what is open to the student, may be new
    /// too. What was known stays where this does not get through.
    func learnMe() async {
        let folder = connection.accountFolder
        guard let me = try? await connection.whoAmI(), folder == connection.accountFolder else { return show() }
        kept.me = me
        settleSubjects()
        keepAnswers()
        show()
    }

    /// Hands the lessons to the desk that shows them with those of every other source.
    private func show() {
        lessons.platform = isShown ? (kept.today?.lessons ?? []).map(card) : nil
    }

    // MARK: Connecting

    /// Throws `CancellationError` when the student chose not to, or closed the page. Gives which kind
    /// of account signed in.
    @discardableResult func connect(device: String, browser: SederConnection.Browser) async throws -> PenTrade.Kind {
        let before = connection.accountFolder
        let kind = try await connection.signIn(device: device, browser: browser)
        if connection.accountFolder != before {
            leave(before)
            load()
        }
        await refresh(anyway: true)
        wakeAsks()
        return kind
    }

    /// Deletes the student's account of the platform, on its own page. Then the platform is asked who
    /// is connected here: whose account was deleted is disconnected, and another one stays. Until an
    /// answer comes nothing changes, and with none the app coming to the front asks again.
    func deleteAccount(browser: SederConnection.Browser) async throws {
        erasedOn = try await connection.deleteAccount(browser: browser)
        await refresh(anyway: true)
    }

    /// The subjects the student has not touched go, and so does what the platform said. Every
    /// notebook stays where it is, and what it belongs to is known again to the same account.
    func disconnect() async {
        leave(connection.accountFolder)
        show()
        await connection.signOut()
    }

    /// Takes from the library what the connection of the account in `folder` made and the student never used.
    private func leave(_ folder: URL?) {
        for tie in ties.courses {
            guard let subject = store.subjects.first(where: { $0.id == tie.subject }) else { continue }
            if isUntouched(subject, as: tie.made) { store.deleteSubject(subject.id) }
        }
        ties.courses.removeAll { tie in !store.subjects.contains { $0.id == tie.subject } }
        keepTies(in: folder)
        if let folder { try? FileManager.default.removeItem(at: Self.kept(in: folder)) }
        leaveAnswers(folder)
        (kept, ties, coming, failed, bare) = (KeptAnswers(), Ties(), [:], [:], [:])
        (asks, opened, asksAsked) = ([], [], .distantPast)
        (reasons, gone, unmade) = ([:], [], [])
    }

    // MARK: Courses are subjects

    /// Each course is a subject from the first time it is seen: the one of its name, or a new one.
    /// From then on they are tied, and neither a rename nor a deletion by the student is undone.
    private func settleSubjects() {
        for course in kept.me?.courses ?? [] where !ties.courses.contains(where: { $0.course == course.id }) {
            let name = Library.folded(course.name)
            if let own = store.subjects.first(where: { subject in
                Library.folded(subject.name) == name && !ties.courses.contains { $0.subject == subject.id }
            }) {
                ties.courses.append(.init(course: course.id, subject: own.id, made: nil))
            } else {
                let made = store.createSubject(name: course.name, colour: Self.colour(course.colour) ?? Library.nextColour(after: store.subjects))
                ties.courses.append(.init(course: course.id, subject: made.id, made: made))
            }
        }
        keepTies()
    }

    /// As the connection made it, with nothing in it, the trash included.
    private func isUntouched(_ subject: Subject, as made: Subject?) -> Bool {
        guard var made else { return false }
        made.created = subject.created // the disk keeps whole seconds
        return subject == made && !store.locks.isOn(subject.id)
            && !store.notebooks.contains { $0.subject == subject.id } && !store.subjects.contains { $0.parent == subject.id }
    }

    /// The subject colour nearest to each of the platform's six.
    static func colour(_ number: Int) -> String? {
        let near = ["purple", "yellow", "green", "teal", "blue", "orange"]
        return near.indices.contains(number - 1) ? near[number - 1] : nil
    }

    /// The student's subject of a course, by the student's own name for it. Nil when they deleted it.
    func subject(of course: UUID?) -> Subject? {
        guard let tie = ties.courses.first(where: { $0.course == course }) else { return nil }
        return store.subjects.first { $0.id == tie.subject }
    }

    func course(of subject: UUID) -> PenMe.Course? {
        guard isShown, let tie = ties.courses.first(where: { $0.subject == subject }) else { return nil }
        return kept.me?.courses.first { $0.id == tie.course }
    }

    /// What a course is called here: as the student called its subject, else as the platform does.
    func name(of course: UUID?) -> String {
        subject(of: course)?.name ?? kept.me?.courses.first { $0.id == course }?.name ?? ""
    }

    // MARK: What is kept

    static func kept(in folder: URL) -> URL { folder.appending(path: "kept", directoryHint: .isDirectory) }

    /// The files brought ahead for whoever is connected.
    var cache: MaterialCache? { connection.accountFolder.map { MaterialCache(folder: Self.kept(in: $0)) } }

    private func load() {
        guard let folder = connection.accountFolder else { return }
        kept = ConnectFile.read(KeptAnswers.self, at: Self.kept(in: folder).appending(path: "answers.json")) ?? KeptAnswers()
        ties = ConnectFile.read(Ties.self, at: folder.appending(path: "ties.json")) ?? Ties()
        handed = ConnectFile.read(HandBacks.self, at: Self.handed(in: folder)) ?? HandBacks()
        show()
    }

    func change(_ change: (inout KeptAnswers) -> Void) {
        change(&kept)
        keepAnswers()
    }

    private func keepAnswers() {
        guard let folder = connection.accountFolder.map(Self.kept) else { return }
        try? MaterialCache.make(folder)
        try? ConnectFile.write(kept, to: folder.appending(path: "answers.json"))
    }

    func tie(_ change: (inout Ties) -> Void) {
        change(&ties)
        keepTies()
    }

    private func keepTies() { keepTies(in: connection.accountFolder) }

    private func keepTies(in folder: URL?) {
        guard let folder else { return }
        try? ConnectFile.write(ties, to: folder.appending(path: "ties.json"))
    }
}
