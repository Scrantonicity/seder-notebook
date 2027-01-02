import Foundation

// An assignment from its card to the file that goes out (`HandIn`): which cards are one, and the
// notebook of each.

extension DateAhead {
    /// What is to be handed in and has a notebook of its own. Nil for an exam, for a quiz, which is
    /// taken on the course's site, and for a date the student keeps by hand.
    var assignment: CourseDate? {
        guard case .course(let date) = self, !date.isExam else { return nil }
        let title = date.date.title.lowercased()
        let isQuiz = Words.isExam(title) || ["quiz", "exam", "חידון"].contains { title.contains($0) }
        // "תרגיל חזרה למבחן" is handed in.
        let isWork = ["תרגיל", "מטלה", "מטלת", "עבודה", "עבודת", "דוח", "assignment", "homework"].contains { title.contains($0) }
        return isQuiz && !isWork ? nil : date
    }

    /// The cards there are, in their order: what was marked as handed in comes last, until its day
    /// has passed, and what went out and was not marked stays two days after its day.
    static func shown(_ all: [DateAhead], days: (OwnDate) -> Int, state: (CourseDate) -> HandIn.State?) -> [DateAhead] {
        var (first, last) = ([DateAhead](), [DateAhead]())
        for ahead in all {
            let days = days(ahead.date)
            switch ahead.assignment.flatMap(state) {
            case .marked: if days >= 0 { last.append(ahead) }
            case .out, .changed: if days >= -Self.stays { first.append(ahead) }
            case .fresh, nil: if days >= 0 { first.append(ahead) }
            }
        }
        return first + last
    }

    /// How many days one that went out and was not marked stays after its own.
    static let stays = 2
}

extension SederDesk {
    /// The assignment's own notebook: the one it has, or one of its file's pages that answers
    /// nothing yet, or one made now, with no writing room beside the pages. Nil when the file did not
    /// come; the card then says why, and the next tap tries again. One with no file gets squared paper.
    func open(assignment: CourseDate) async -> UUID? {
        if let notebook = has(assignment) { return notebook }
        var pdf: URL?
        if let file = assignment.file, !isWithoutFile(assignment) {
            guard coming[file] == nil else { return nil }
            pdf = await fetch(file)
            // Another tap, or the student's own import, can have come first.
            if let notebook = has(assignment) { return notebook }
            guard pdf != nil else { return nil }
        }
        let title = assignment.date.title, notebook: UUID?
        if let pdf, let file = assignment.file { notebook = write(on: pdf, of: file, title: title, margin: Margin.none) } else {
            notebook = store.create(title: title, style: PageStyle(paper: .grid)).id
        }
        guard let notebook else { return nil }
        store.setSubject(subject(of: assignment.course)?.id, notebooks: [notebook])
        store.setHandIn(HandIn(key: assignment.id), in: notebook)
        return notebook
    }

    /// The student was already told that there is no file to bring: the next tap opens squared paper.
    func isWithoutFile(_ assignment: CourseDate) -> Bool { assignment.file.flatMap { bare[$0] }.map { !isOld($0) } ?? (assignment.file == nil) }

    /// By the assignment and not by its file: two can be given the same one. One that is found by the
    /// file is taken when it is that file's alone, and not the notebook of another assignment.
    private func has(_ assignment: CourseDate) -> UUID? {
        if let notebook = store.notebook(answering: assignment.id) { return notebook.id }
        guard let source = assignment.file.flatMap({ ties.hashes[$0] }).map({ "\($0).pdf" }) else { return nil }
        let subject = subject(of: assignment.course)?.id
        let free = store.liveNotebooks.filter { notebook in
            let sources = Set(notebook.livePages.filter { !$0.isOwn }.compactMap { $0.background?.source })
            return notebook.handIn == nil && sources == [source]
        }
        guard let notebook = free.min(by: { ($0.subject == subject ? 0 : 1, $0.created) < ($1.subject == subject ? 0 : 1, $1.created) }) else { return nil }
        store.setHandIn(HandIn(key: assignment.id), in: notebook.id)
        return notebook.id
    }
}

extension NotebookStore {
    /// "סטטיסטיקה א - מטלה 4": what the file of an assignment is called until the student says otherwise.
    /// By what the platform calls it now, and by the notebook when the platform does not say.
    func handInName(of notebook: Notebook, _ seder: SederDesk?) -> String {
        let date = seder?.dates(within: 365, past: 30).first { $0.id == notebook.handIn?.key }
        let course = date?.date.course ?? Library.subject(of: notebook, in: subjects)?.name ?? ""
        return [course, date?.date.title ?? notebook.title].filter { !$0.isEmpty }.joined(separator: " - ")
    }
}
