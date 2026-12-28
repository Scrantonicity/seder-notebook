import Foundation

// The files of a course, and the dates the platform knows.

extension SederDesk {
    /// The files of a course, the newest first. Nil until they first came.
    func files(of course: UUID) -> [PenFile]? { hasFiles ? kept.files[course]?.files : nil }

    /// When the page of a course opens, if the last answer is over ten minutes old.
    func askFiles(of course: UUID) async {
        guard hasFiles, isOld(kept.files[course]?.asked ?? .distantPast), asking.insert(course).inserted else { return }
        defer { asking.remove(course) }
        let isFirst = kept.files[course] == nil
        var (found, next) = ([PenFile](), String?.none)
        do {
            repeat {
                let part = try await connection.ask { [next] in try await $0.material(course: course, after: next) }
                found += part.items
                next = found.count < 2000 ? part.next : nil // a list that never ends is not followed
                // The newest are shown as soon as they are here, when there were none to show.
                if isFirst || next == nil {
                    change { $0.files[course] = .init(files: found, asked: next == nil ? now() : .distantPast) }
                }
            } while next != nil
        } catch PenError.notFound {
            change { $0.files[course] = nil }
        } catch {} // no network, or a refusal the connection learned from: what was known stays
    }

    /// A file the platform no longer has.
    func drop(_ file: UUID) {
        change { kept in
            for course in kept.files.keys { kept.files[course]?.files.removeAll { $0.id == file } }
        }
    }

    /// The notebook of each file of the course that has one.
    func notebooks(of files: [PenFile]) -> [UUID: UUID] {
        var holders: [String: UUID] = [:]
        for notebook in store.liveNotebooks.sorted(by: { $0.created < $1.created }) {
            for page in notebook.pages where page.deletedAt == nil {
                if let source = page.background?.source, holders[source] == nil { holders[source] = notebook.id }
            }
        }
        return files.reduce(into: [:]) { found, file in
            if let hash = ties.hashes[file.id] { found[file.id] = holders["\(hash).pdf"] }
        }
    }

    /// The files a search finds, by their names and kinds: every word of it.
    static func files(_ files: [PenFile], matching query: String) -> [PenFile] {
        let words = Library.folded(query).split(separator: " ")
        guard !words.isEmpty else { return files }
        return files.filter { file in
            let text = Library.folded("\(file.title) \(Words.kind(file.kind))")
            return words.allSatisfy { text.contains($0) }
        }
    }

    // MARK: Dates

    /// What is due and the exams of the next days, by day.
    func dates(within days: Int = 21) -> [CourseDate] {
        guard isShown, let said = kept.today else { return [] }
        let today = Day(of: now()), last = today + days
        let due = said.due.compactMap { due -> CourseDate? in
            guard let day = due.due.map({ Day(of: $0).name }) ?? due.day else { return nil }
            return courseDate(due.key, title: due.title, course: due.course, day: day, minute: due.due.map(Self.minute), file: due.material)
        }
        let exams = (said.exams ?? []).map { exam in
            courseDate("\(exam.course) \(exam.label) \(exam.day)", title: Words.exam(exam.label), course: exam.course, day: exam.day,
                       minute: exam.time.flatMap(Self.minute), isExam: true)
        }
        return (due + exams).filter { date in Day(name: date.date.day).map { $0 >= today && $0 <= last } ?? false }
    }

    private func courseDate(_ id: String, title: String, course: UUID?, day: String, minute: Int?, file: UUID? = nil, isExam: Bool = false) -> CourseDate {
        let theirs = kept.me?.courses.first { $0.id == course }?.name
        return CourseDate(id: id, date: OwnDate(title: title, course: name(of: course), day: day, minute: minute), course: course,
                          file: hasFiles ? file : nil, isExam: isExam, names: [name(of: course), theirs ?? ""].filter { !$0.isEmpty })
    }

    private static func minute(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// "09:00"
    private static func minute(_ time: String) -> Int? {
        let parts = time.split(separator: ":").prefix(2).compactMap { Int($0) }
        return parts.count == 2 && (0..<24).contains(parts[0]) && (0..<60).contains(parts[1]) ? parts[0] * 60 + parts[1] : nil
    }
}

/// A date the platform gave. It is not edited here.
struct CourseDate: Identifiable, Equatable {
    let id: String
    let date: OwnDate
    let course: UUID?
    let file: UUID?
    let isExam: Bool
    /// What the course is called, by the student and by the platform.
    let names: [String]

    /// Whether this is the date the student keeps by hand: on its day, of its course, and called
    /// alike. An exam of a course has only one on a day, whatever it is called.
    func isSame(as own: OwnDate) -> Bool {
        guard own.day == date.day else { return false }
        let ofCourse = names.contains { Library.areAlike($0, own.course) }
        guard ofCourse || own.course.isEmpty else { return false }
        return Library.areAlike(own.title, date.title) || (isExam && (ofCourse || names.contains { Library.areAlike($0, own.title) }))
    }
}

/// A card among the dates ahead: one kept by hand, or one of the platform's.
enum DateAhead: Identifiable, Equatable {
    case own(OwnDate), course(CourseDate)

    var id: String {
        switch self {
        case .own(let date): date.id.uuidString
        case .course(let date): date.id
        }
    }
    var date: OwnDate {
        switch self {
        case .own(let date): date
        case .course(let date): date.date
        }
    }

    /// An exam, by what the platform says or by what the student called it; anything else is to be handed in.
    var isExam: Bool {
        if case .course(let date) = self { return date.isExam }
        return Words.isExam(date.title)
    }

    /// Whether it is of the course that is called so.
    func isOf(_ course: UUID, named name: String) -> Bool {
        if case .course(let date) = self { return date.course == course }
        return !date.course.isEmpty && Library.areAlike(date.course, name)
    }

    /// By day and hour. A date that is in both is there once, the platform's; the one kept by
    /// hand stays among the student's dates, with its reminder.
    static func all(_ own: [OwnDate], _ theirs: [CourseDate]) -> [DateAhead] {
        (own.filter { own in !theirs.contains { $0.isSame(as: own) } }.map(DateAhead.own) + theirs.map(DateAhead.course))
            .sorted { ($0.date.day, $0.date.minute ?? 0) < ($1.date.day, $1.date.minute ?? 0) }
    }
}

extension Words {
    /// "מבחן, מועד א׳"
    static func exam(_ label: String) -> String {
        isExam(label) ? label : ["מבחן", label].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func isExam(_ title: String) -> Bool { ["מבחן", "בוחן", "בחינה"].contains { title.contains($0) } }

    static func kind(_ kind: PenFileKind) -> String {
        switch kind {
        case .slides: "מצגת"
        case .lecture: "הרצאה"
        case .summary: "סיכום"
        case .pastExam: "מבחן עבר"
        case .syllabus: "סילבוס"
        case .announcement: "הודעה"
        case .formulaSheet: "דף נוסחאות"
        case .assignment: "מטלה"
        case .handout: "דף תרגול"
        case .document: "מסמך"
        case .other: "קובץ"
        }
    }
}
