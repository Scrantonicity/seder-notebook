import Foundation

/// The answers to the few questions a new student is asked, and what they come to. Nothing is made
/// in the library until the last key or the skip, and nothing is sent anywhere.
nonisolated struct OpeningAnswers: Codable, Equatable, Sendable {
    enum Place: String, Codable, CaseIterable, Identifiable, Sendable {
        case middle, high, degree, further, course, nowhere
        var id: Self { self }
        /// Learns for a degree: is asked for the fields, and may be offered the platform.
        var isDegree: Bool { self == .degree || self == .further }
        var isSchool: Bool { self == .middle || self == .high }
    }

    enum Step: Int, Codable, Sendable { case start, place, fields, courses, ready }

    /// What becomes a subject with one notebook.
    struct Made: Equatable, Sendable {
        let name: String
        let colour: String
        let squared: Bool
    }

    private(set) var step = Step.start
    private(set) var place: Place?
    /// The chosen fields by name, in the order they were chosen, those of one's own among them.
    private(set) var fields: [String] = []
    /// Every course that was touched on. What counts is `chosen`: a course of a field that was
    /// given up waits here, for a student who takes the field back.
    private var picked: [String] = []
    private var typed: [String] = []

    // MARK: The way

    /// The steps with a question, on the way of this student.
    var questions: [Step] {
        switch place {
        case .degree, .further: [.place, .fields, .courses]
        case .middle, .high, .course: [.place, .courses]
        case .nowhere, nil: [.place]
        }
    }

    /// Which question this is and out of how many; how many is not known before the first answer.
    func count(of step: Step) -> (at: Int, of: Int?)? {
        questions.firstIndex(of: step).map { ($0 + 1, questions.count == 1 ? nil : questions.count) }
    }

    mutating func begin() { if step == .start { step = .place } }

    /// The first answer. The next question follows by itself (`next(from:)`), once the choice was seen.
    mutating func choose(_ place: Place) { self.place = place }

    /// Moves on from the step the key was on. A second press, in the middle of the movement, comes
    /// from a step that is gone, and does nothing.
    mutating func next(from: Step) {
        guard step == from, let at = questions.firstIndex(of: from), questions.count > 1 else { return }
        step = at + 1 < questions.count ? questions[at + 1] : .ready
    }

    mutating func back(from: Step) {
        guard step == from else { return }
        switch step {
        case .start: break
        case .ready: step = .courses
        default: step = questions.firstIndex(of: step).flatMap { $0 > 0 ? questions[$0 - 1] : nil } ?? .start
        }
    }

    // MARK: Fields

    mutating func toggle(field: String) {
        if let at = fields.firstIndex(of: field) { fields.remove(at: at) } else { fields.append(field) }
    }

    /// A field that is not in the list. One that is there is chosen in its place.
    mutating func add(field name: String) {
        guard let name = Self.name(name) else { return }
        let known = (CourseLists.fields.map(\.name) + fields).first { Library.folded($0) == Library.folded(name) } ?? name
        if !fields.contains(known) { fields.append(known) }
    }

    /// The fields of one's own among the chosen.
    var ownFields: [String] { fields.filter { name in !CourseLists.fields.contains { $0.name == name } } }

    // MARK: Courses

    static let most = 14

    /// Everything the answers lead to: with more than one field, a course of each in turn.
    private var all: [String] {
        let lists: [[String]] = switch place {
        case .middle: [CourseLists.middle]
        case .high: [CourseLists.high]
        case .course: [CourseLists.course]
        default: fields.compactMap { name in CourseLists.fields.first { $0.name == name }?.courses }
        }
        var all: [String] = []
        for turn in 0..<(lists.map(\.count).max() ?? 0) {
            for list in lists where turn < list.count && !all.contains(list[turn]) { all.append(list[turn]) }
        }
        return all.isEmpty ? CourseLists.general : all
    }

    /// The courses to choose from: up to fourteen, and after them those chosen or typed that are
    /// not among them, so that a choice is never out of sight.
    var offered: [String] {
        let all = all, first = Array(all.prefix(Self.most))
        return first + all.dropFirst(Self.most).filter(picked.contains) + typed.filter { !all.contains($0) }
    }

    /// The chosen courses, in the order they are shown.
    var chosen: [String] { offered.filter(picked.contains) }

    mutating func toggle(course: String) {
        if let at = picked.firstIndex(of: course) { picked.remove(at: at) } else { picked.append(course) }
    }

    /// A course by the name that was typed. One that is shown already is chosen, and not made twice.
    mutating func add(course name: String) {
        guard let name = Self.name(name) else { return }
        let known = (all + typed).first { Library.folded($0) == Library.folded(name) } ?? name
        if !all.contains(known), !typed.contains(known) { typed.append(known) }
        if !picked.contains(known) { picked.append(known) }
    }

    private static func name(_ text: String) -> String? {
        let name = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return name.isEmpty ? nil : name
    }

    // MARK: What comes of it

    /// The colour of a course where it is shown, which its notebook keeps: no two beside each other alike.
    static func colour(at place: Int) -> String { colours[(place + 2 * (place / 5)) % colours.count] }
    private static let colours = ["blue", "green", "purple", "pink", "orange", "teal"]

    var made: [Made] {
        place == .nowhere ? [] : offered.enumerated().compactMap { at, name in
            picked.contains(name) ? Made(name: name, colour: Self.colour(at: at), squared: CourseLists.isOfNumbers(name)) : nil
        }
    }

    // MARK: Kept on the iPad

    private static let key = "opening.answers"

    /// The answers as they were left, on the question they were left at.
    static func kept(in defaults: UserDefaults) -> OpeningAnswers {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(OpeningAnswers.self, from: $0) } ?? OpeningAnswers()
    }

    func keep(in defaults: UserDefaults) { defaults.set(try? JSONEncoder().encode(self), forKey: Self.key) }

    /// The opening was gone through, or is not for this iPad. The key is the one of earlier builds,
    /// which had another first launch: who saw that one is not new here.
    static let done = "welcome.done"

    /// Whether the opening comes by itself: once, on an iPad with nothing in the library.
    @MainActor static func isDue(_ store: NotebookStore, defaults: UserDefaults) -> Bool {
        guard !defaults.bool(forKey: done) else { return false }
        guard store.notebooks.isEmpty, store.subjects.isEmpty else {
            defaults.set(true, forKey: done) // not later either, when all of them were deleted
            return false
        }
        return true
    }

    /// Whether the student learns for a degree is kept: the offer to sign up depends on it.
    static let forDegree = "opening.degree"

    /// An account was offered, and answered one way or the other: it is not offered again.
    static let wasOffered = "opening.offered"

    /// Everything that is kept of the opening.
    static let keys = [key, done, forDegree, wasOffered, Tries.key]

    func finish(in defaults: UserDefaults) {
        defaults.set(true, forKey: Self.done)
        defaults.set(place?.isDegree ?? false, forKey: Self.forDegree)
        defaults.removeObject(forKey: Self.key)
    }
}

extension NotebookStore {
    /// The chosen courses, each a subject with one notebook in it, and the first of them. A subject
    /// of that name that is here already is that course, and nothing is made for it beside a
    /// notebook where it has none.
    @discardableResult
    func make(_ courses: [OpeningAnswers.Made]) -> [Notebook] {
        courses.map { course in
            let subject = subjects.first { $0.parent == nil && Library.folded($0.name) == Library.folded(course.name) }
                ?? createSubject(name: course.name, colour: course.colour)
            if let here = liveNotebooks.first(where: { $0.subject == subject.id }) { return here }
            let made = create(title: course.name, style: PageStyle(paper: course.squared ? .grid : .lined))
            setSubject(subject.id, notebooks: [made.id])
            return notebook(made.id) ?? made
        }
    }
}
