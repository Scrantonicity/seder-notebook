import Foundation

/// What the platform last said, so that a day with no network shows it. In no backup: it may go
/// at any time, and is asked for again.
nonisolated struct KeptAnswers: Codable, Equatable {
    struct Files: Codable, Equatable {
        /// The newest first, as the platform gives them.
        var files: [PenFile]
        var asked: Date
    }
    var version = 1
    /// When the platform last answered for the student.
    var asked = Date.distantPast
    var me: PenMe?
    var today: PenToday?
    /// The files of each course whose page was opened.
    var files: [UUID: Files] = [:]
}

/// Which of the student's own subjects and notebooks belong to what on the platform. By id on
/// both sides, so that a rename on either does not break it. The subjects and the notebooks
/// themselves know nothing of it.
nonisolated struct Ties: Codable, Equatable {
    struct Course: Codable, Equatable {
        let course: UUID
        let subject: UUID
        /// The subject as the connection made it. Nil: it was the student's before.
        let made: Subject?
    }
    struct Lesson: Codable, Equatable {
        /// Nil until the platform gives the lesson an id.
        var lesson: UUID?
        let course: UUID
        var starts: Date
        var notebook: UUID
    }
    var version = 1
    var courses: [Course] = []
    var lessons: [Lesson] = []
    /// What is in each file that was brought: the name its pages know it by, in whatever notebook they are.
    var hashes: [UUID: String] = [:]
}
