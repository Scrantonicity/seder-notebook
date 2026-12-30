import Foundation

/// The learning platform in a launch: the build's own, and in a picture a made-up student who is
/// connected to a made-up one. No address is asked for a picture: this platform "said" to be left
/// alone for the next hour.
extension Launch {
    static var isPlatform: Bool { sample?.hasPrefix("platform") == true }

    /// The library of those pictures, as new each time.
    static var platformLibrary: URL { FileManager.default.temporaryDirectory.appending(path: "platform sample", directoryHint: .isDirectory) }

    /// Nil in a build that was given no address (`SederDesk.ofThisBuild`).
    static func sederDesk(store: NotebookStore, lessons: LessonDesk) -> SederDesk? {
        guard isPlatform || isSignedOut else { return .ofThisBuild(store: store, lessons: lessons, settings: toolDefaults) }
        return try? madeUpPlatform(store, lessons)
    }

    /// The subject of the first course, which has every kind of file, and of the last, which has none.
    /// The second has a date whose file did not open.
    static func platformSubject(_ store: NotebookStore) -> UUID? {
        switch sample {
        case "platform-bare": store.subjects.last?.id
        case "platform-failed-date": store.subjects.dropFirst().first?.id
        default: store.subjects.first?.id
        }
    }

    /// As after a tap on a file that has no PDF, and is here as it was written: its pages are made now.
    static func platformMade(_ desk: SederDesk?, _ store: NotebookStore) async -> UUID? {
        guard let desk, let course = platformSubject(store).flatMap({ desk.course(of: $0) }), let file = desk.files(of: course.id)?.first(where: { $0.kind == .summary }) else { return nil }
        return await desk.open(file.id, title: file.title, of: course.id)
    }

    private static let summary = """
    # סיכום פרק 3: רווחי סמך

    רווח סמך ברמה של $1-\\alpha$ לתוחלת, כשהשונות ידועה, הוא

    $$\\bar{x} \\pm z_{1-\\alpha/2} \\cdot \\frac{\\sigma}{\\sqrt{n}}$$

    כאשר $n = 36$ ו-$\\bar{x} = 12.5$. באנגלית: **confidence interval**, פרק 7.

    | רמת סמך | $z$ | באנגלית |
    |---|---|---|
    | 90% | $1.645$ | two sided |
    | 95% | $1.96$ | two sided |

    - הרווח קטן כש-$n$ גדל
    - הרווח גדל עם השונות
    """

    private struct Record: Encodable {
        let version = 1, account = "made-up"
        let quietUntil = Date.now.addingTimeInterval(3000)
    }

    private static func madeUpPlatform(_ store: NotebookStore, _ lessons: LessonDesk) throws -> SederDesk? {
        guard let address = URL(string: "https://example.com") else { return nil }
        let token = sample == "platform-again" ? nil : PenToken(token: Secret("made-up"), account: "made-up")
        let vault = TokenVault(read: { token }, save: { _ in }, clear: {})
        let connection = store.directory.appending(path: "connection", directoryHint: .isDirectory)
        if !isSignedOut { try ConnectFile.write(Record(), to: connection.appending(path: "connection.json")) }
        let made = SederConnection(address: address, library: store.directory, vault: vault)
        guard let folder = made.accountFolder else { return SederDesk(connection: made, store: store, lessons: lessons, settings: toolDefaults) }

        let courses = [("סטטיסטיקה ב", 5), ("מיקרו כלכלה", 3), ("מבוא לסטטיסטיקה לפסיכולוגים ולמדעי ההתנהגות", 1), ("מבוא ל-Machine Learning", 4), ("אנגלית למתקדמים", 6)]
            .map { PenMe.Course(id: UUID(), name: $0.0, colour: $0.1) }
        var ties = Ties()
        for course in courses {
            let subject = store.createSubject(name: course.name, colour: SederDesk.colour(course.colour) ?? "blue")
            ties.courses.append(.init(course: course.id, subject: subject.id, made: subject))
        }
        let (statistics, economics, long, learning) = (courses[0].id, courses[1].id, courses[2].id, courses[3].id)
        for (title, course) in [("הרצאה 4, דגימה", 0), ("הרצאה 5, מבחני השערות", 0), ("הרצאה 10, עצי החלטה ו-Random Forest", 3)] {
            store.setSubject(ties.courses[course].subject, notebooks: [store.create(title: title).id])
        }

        let files = platformFiles(of: statistics)
        let deck = PenFile(id: UUID(), course: learning, title: "Lecture 11: Overfitting, regularization and model selection", kind: .document, lesson: nil, pages: nil, addedAt: .now)
        func lesson(_ course: UUID, _ title: String, _ topic: String?, in minutes: Double, _ room: String?, _ material: [PenFile] = []) -> PenToday.Lesson {
            let quarter = ((Date.now.timeIntervalSinceReferenceDate / 60 + minutes) / 15).rounded() * 15 * 60
            let starts = Date(timeIntervalSinceReferenceDate: quarter)
            return .init(id: UUID(), course: course, kind: .lecture, title: title, topic: topic, starts: starts, ends: starts + 90 * 60, room: room, material: material)
        }
        let day = Day(of: .now)
        let today = sample == "platform-quiet" ? PenToday(now: .now, lessons: [], due: [], exams: [])
            : sample == "platform-evening" ? PenToday(now: .now, lessons: [
                lesson(learning, "הרצאה 11", "Overfitting, רגולריזציה ובחירת מודל", in: -120, "מעבדה 204", [deck]),
                lesson(statistics, "הרצאה 6", "רווחי סמך לתוחלת", in: 1440, "3", Array(files.prefix(2))),
            ], due: [.init(key: "1", course: economics, title: "תרגיל 5: עקומות אדישות וקו התקציב", due: .now, day: nil, material: nil)], exams: [])
            : PenToday(now: .now, lessons: [
            lesson(learning, "הרצאה 11", "Overfitting, רגולריזציה ובחירת מודל", in: sample == "platform-opened" ? 240 : -45, "מעבדה 204", [deck]),
            lesson(statistics, "הרצאה 6", "רווחי סמך לתוחלת", in: 30, "אולם 3", Array(files.prefix(2))),
            lesson(long, "תרגול", nil, in: 150, nil),
        ], due: [
            .init(key: "1", course: economics, title: "תרגיל 5: עקומות אדישות וקו התקציב", due: .now + 86_400, day: nil, material: UUID()),
            .init(key: "2", course: learning, title: "Project proposal", due: nil, day: (day + 6).name, material: nil),
        ], exams: [
            .init(course: statistics, label: "מועד א׳", day: (day + 12).name, time: "09:00"),
            .init(course: long, label: "מועד א׳", day: (day + 19).name, time: nil),
        ])
        // One lesson was opened before its file came.
        if let begun = today.lessons.first {
            let notebook = store.create(title: "\(begun.title), \(begun.topic ?? "")")
            store.setSubject(ties.courses[3].subject, notebooks: [notebook.id])
            ties.lessons.append(.init(lesson: begun.id, course: begun.course, starts: begun.starts, notebook: notebook.id))
        }
        var answers = KeptAnswers()
        answers.asked = .now
        answers.me = PenMe(account: "made-up", institution: .init(name: "המכללה לדוגמה"), courses: courses, can: .init(material: true))
        answers.today = today
        answers.files = [statistics: .init(files: files, asked: .now)]
        for course in courses.dropFirst() { answers.files[course.id] = .init(files: [], asked: .now) }
        // The slides of the next lesson were brought already.
        if sample == "platform-opened", let deck = try? slides() {
            let hash = String(repeating: "5", count: 64), kept = SederDesk.kept(in: folder)
            try FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: deck, to: kept.appending(path: "\(hash).pdf"))
            ties.hashes[files[0].id] = hash
        }
        if sample == "platform-made" {
            let hash = String(repeating: "6", count: 64), kept = SederDesk.kept(in: folder)
            try FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
            try Data(summary.utf8).write(to: kept.appending(path: "\(hash).md"))
            ties.hashes[files[6].id] = hash
        }
        try ConnectFile.write(ties, to: folder.appending(path: "ties.json"))
        try ConnectFile.write(answers, to: SederDesk.kept(in: folder).appending(path: "answers.json"))
        let desk = SederDesk(connection: made, store: store, lessons: lessons, settings: toolDefaults)
        desk.bare[files[2].id] = .now
        guard let sample, sample.hasPrefix("platform-failed") else { return desk }
        // What the student's taps left. The app coming to the front forgets it, so it is said after that.
        Task {
            try? await Task.sleep(for: .seconds(2))
            desk.gone = [files[1].id]
            desk.failed = [files[0].id: .unreadable, files[3].id: .offline, files[4].id: .unreadable]
            desk.reasons = [files[0].id: "הקובץ לא נפתח. אפשר לפתוח אותו בסדר במחשב."]
            if let date = today.due.first?.material {
                desk.failed[date] = .unreadable
                desk.reasons[date] = "הקובץ לא נפתח. אפשר לפתוח אותו בסדר במחשב."
            }
        }
        return desk
    }

    /// A term's files, with names as long and as mixed as they are, and past exams of many years.
    private static func platformFiles(of course: UUID) -> [PenFile] {
        let named: [(String, PenFileKind)] = [
            ("מצגת 6: רווח סמך", .slides), ("תרגיל 5", .assignment),
            ("פתרון מלא ומפורט של תרגיל 4, כולל בחירת המבחן הסטטיסטי המתאים וקריאת טבלאות ההתפלגות", .document),
            ("מצגת 5: מבחני השערות", .slides), ("Lecture 5: hypothesis testing (updated)", .document), ("דף נוסחאות למבחן", .formulaSheet),
            ("סיכום פרק 3", .summary), ("מצגת 4: דגימה", .slides), ("סילבוס הקורס", .syllabus),
        ]
        return (named + (2012...2025).reversed().map { ("מבחן \($0), מועד א׳", .pastExam) }).enumerated().map { at, file in
            PenFile(id: UUID(), course: course, title: file.0, kind: file.1, lesson: nil, pages: nil, addedAt: .now - Double(at) * 2.4 * 86_400)
        }
    }
}
