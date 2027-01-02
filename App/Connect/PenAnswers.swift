import Foundation

// What the platform's answers hold, field by field as they are sent (`PenAPI`). Times are read
// from any zone and ids in any case. Those that are `Codable` are also kept on the iPad.

/// A value out of a list the platform may add to: one this build does not know is `.other`.
nonisolated protocol OpenList: RawRepresentable, Codable, Sendable where RawValue == String {
    static var other: Self { get }
}

extension OpenList {
    nonisolated init(from decoder: Decoder) throws {
        self = Self(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
    }
}

nonisolated struct PenToken: Codable, Equatable, Sendable {
    let token: Secret
    /// Who signed in, as a name that says nothing about them.
    let account: String
}

/// What a sign-in gave, and to which of the two kinds of account. A platform from before there were
/// two does not say, and then it is its own. A kind this build does not know is no answer.
nonisolated struct PenTrade: Decodable, Equatable, Sendable {
    enum Kind: String, Decodable, Sendable { case seder, notebook }
    let token: Secret
    let kind: Kind
    /// Nil for an account of the notebook alone: the platform gives no name for it.
    let account: String?

    private enum CodingKeys: CodingKey { case token, kind, account }

    init(from decoder: Decoder) throws {
        let said = try decoder.container(keyedBy: CodingKeys.self)
        token = try said.decode(Secret.self, forKey: .token)
        kind = try said.decodeIfPresent(Kind.self, forKey: .kind) ?? .seder
        account = kind == .seder ? try said.decode(String.self, forKey: .account) : nil
        // A key of one kind under the name of the other would be sent where it does not belong.
        guard token.isOfNotebook == (kind == .notebook) else {
            throw DecodingError.dataCorruptedError(forKey: .token, in: said, debugDescription: "not a key of its kind")
        }
    }
}

/// An account of the notebook alone, as the platform knows it.
nonisolated struct NotebookMe: Codable, Equatable, Sendable {
    /// `ready`: the same person has an account of the platform too, and signing in again connects it.
    enum Seder: String, OpenList { case none, ready, other }
    var name: String?
    var address: String?
    var seder: Seder?
}

nonisolated struct PenMe: Codable, Equatable, Sendable {
    struct Institution: Codable, Equatable, Sendable { let name: String }
    struct Course: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        let name: String
        /// 1 to 6.
        let colour: Int
    }
    /// What the institution has open. What an earlier platform does not say is not open.
    struct Can: Codable, Equatable, Sendable {
        let material: Bool
        var asks: Bool?
        /// Whether a page may be handed back.
        var pages: Bool?
    }
    let account: String
    let institution: Institution
    let courses: [Course]
    let can: Can
}

/// A part of a list. `next` goes back as it came, to ask for the part after.
nonisolated struct PenList<Item: Decodable & Sendable>: Decodable, Sendable {
    let items: [Item]
    let next: String?
}

nonisolated enum PenFileKind: String, OpenList {
    case lecture, slides, summary, pastExam = "past_exam", syllabus, announcement
    case formulaSheet = "formula_sheet", assignment, handout, document, other
}

nonisolated struct PenFile: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let course: UUID
    let title: String
    let kind: PenFileKind
    /// Nil: of the course, and of no one lesson.
    let lesson: UUID?
    /// Nil in a list, and until the platform has read the file.
    let pages: Int?
    let addedAt: Date
}

/// A file with a signed link to its PDF, good for some minutes. All five are nil when it has no
/// PDF, and then there may be an `original`. Never kept: the link opens the file for whoever holds it.
nonisolated struct PenMaterial: Decodable, Equatable, Identifiable, Sendable {
    let id: UUID
    let course: UUID
    let title: String
    let kind: PenFileKind
    let lesson: UUID?
    let pages: Int?
    let addedAt: Date
    let mime: String?
    let bytes: Int?
    let sha256: String?
    let url: URL?
    let expiresAt: Date?
    /// The file as the lecturer gave it, when it has no PDF. Nil from a platform that does not send it.
    var original: Original? = nil

    struct Original: Decodable, Equatable, Sendable {
        let mime: String?
        let bytes: Int?
        let sha256: String?
        let url: URL?
        let expiresAt: Date?
    }

    /// What there is to download: the PDF, or the original when it is of a kind that is made into
    /// pages here. Nil when there is neither.
    var source: (hash: String, link: URL, ending: String)? {
        if let url { return sha256.map { ($0.lowercased(), url, "pdf") } }
        guard let original, let link = original.url, let hash = original.sha256, let ending = CoursePages.ending(of: original.mime) else { return nil }
        return (hash.lowercased(), link, ending)
    }
}

/// A question the student chose, on the platform, to solve by hand.
nonisolated struct PenAsk: Codable, Equatable, Identifiable, Sendable {
    enum State: String, OpenList { case open, other }
    /// The page the question is on. `page` counts from 1, and is nil when it is not known.
    struct Source: Codable, Equatable, Sendable {
        let id: UUID
        let page: Int?
    }
    let id: UUID
    let at: Date
    let course: UUID
    let title: String
    /// Its words. Nil when the platform has only the page.
    let question: String?
    let material: Source?
    let state: State
    /// Whether it takes pages back. What is not said is no.
    var back: Bool? = nil
}

/// What is asked before a page's picture is sent. Ids are written as they are sent, in small letters.
nonisolated struct PenPut: Codable, Equatable, Sendable {
    let ask: String
    /// The name of this sending: the same one again is the same page, and is not taken twice.
    let upload: String
    let bytes: Int
    let revision: Int
    /// The revision the site was last known to have. Nil for none, and sent as null.
    let base: Int?

    func encode(to encoder: Encoder) throws {
        var all = encoder.container(keyedBy: CodingKeys.self)
        try all.encode(ask, forKey: .ask)
        try all.encode(upload, forKey: .upload)
        try all.encode(bytes, forKey: .bytes)
        try all.encode(revision, forKey: .revision)
        try all.encode(base, forKey: .base)
    }
}

/// Where to put the picture.
nonisolated struct PenPlace: Decodable, Equatable, Sendable {
    let url: URL
    let headers: [String: String]?
}

/// The picture is there: from now on it is the page on the site.
nonisolated struct PenDone: Codable, Equatable, Sendable {
    struct Size: Codable, Equatable, Sendable { let width: Double, height: Double }
    let ask: String
    let upload: String
    let revision: Int
    let base: Int?
    /// The page's, in points.
    let size: Size
    let changedAt: Date

    func encode(to encoder: Encoder) throws {
        var all = encoder.container(keyedBy: CodingKeys.self)
        try all.encode(ask, forKey: .ask)
        try all.encode(upload, forKey: .upload)
        try all.encode(revision, forKey: .revision)
        try all.encode(base, forKey: .base)
        // A page beside a slide is seldom a whole number of points high, and the platform takes nothing else.
        try all.encode(Size(width: size.width.rounded(), height: size.height.rounded()), forKey: .size)
        try all.encode(changedAt, forKey: .changedAt)
    }
}

/// What came of an answer: the pages the site does not have. With one of them, nothing was taken.
nonisolated struct PenTaken: Decodable, Equatable, Sendable { let missing: [String] }

/// The lessons of this week, what is due, and the exams ahead.
nonisolated struct PenToday: Codable, Equatable, Sendable {
    enum LessonKind: String, OpenList { case lecture, tutorial, lab, other }
    struct Lesson: Codable, Hashable, Sendable {
        /// Nil for a meeting the platform has no lesson for yet: known by its course and `starts`.
        let id: UUID?
        let course: UUID
        let kind: LessonKind
        let title: String
        /// What it is about, by the syllabus. Nil when that is not known, and from a platform that does not say.
        let topic: String?
        let starts: Date
        let ends: Date
        let room: String?
        let material: [PenFile]
    }
    struct Due: Codable, Equatable, Sendable {
        let key: String
        let course: UUID?
        let title: String
        /// Nil for a day without an hour: then only `day`.
        let due: Date?
        /// "2026-12-28".
        let day: String?
        let material: UUID?
    }
    struct Exam: Codable, Equatable, Sendable {
        let course: UUID
        /// "מועד א׳".
        let label: String
        let day: String
        /// "09:00", or nil when only the day is known.
        let time: String?
    }
    let now: Date
    let lessons: [Lesson]
    let due: [Due]
    /// Nil from a platform that does not say: none.
    let exams: [Exam]?
}
