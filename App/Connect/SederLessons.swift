import Foundation

// Today's lessons by the platform, the notebook of each, and the files that are written on.

extension SederDesk {
    /// A lesson by the platform's id, and one that has none yet by its course and when it starts.
    static func key(_ lesson: PenToday.Lesson) -> String {
        lesson.id?.uuidString ?? "\(lesson.course) \(lesson.starts.timeIntervalSince1970) \(lesson.title)"
    }

    /// As the home shows it, with the lessons of every other source.
    func card(_ lesson: PenToday.Lesson) -> Lesson {
        Lesson(id: Self.key(lesson), title: name(of: lesson.course), start: lesson.starts, end: lesson.ends, place: lesson.room)
    }

    /// The platform's lesson behind a card. Nil for a card of another source.
    func lesson(_ card: Lesson) -> PenToday.Lesson? {
        isShown ? kept.today?.lessons.first { Self.key($0) == card.id } : nil
    }

    // MARK: The notebook of a lesson

    /// The one it was opened with before, else one that already has the lesson's file in it.
    func notebook(of lesson: PenToday.Lesson) -> Notebook? {
        tied(lesson) ?? file(of: lesson).flatMap { notebook(with: $0.id, of: lesson.course) }
    }

    /// Nil also when it is in the trash: the lesson then starts anew.
    private func tied(_ lesson: PenToday.Lesson) -> Notebook? {
        place(of: lesson).flatMap { store.notebook(ties.lessons[$0].notebook) }.flatMap { $0.deletedAt == nil ? $0 : nil }
    }

    /// Where the lesson is among those that have a notebook: by its id, or by its course and hour
    /// while one side or the other has none.
    private func place(of lesson: PenToday.Lesson) -> Int? {
        if let id = lesson.id, let known = ties.lessons.firstIndex(where: { $0.lesson == id }) { return known }
        return ties.lessons.firstIndex { $0.course == lesson.course && $0.starts == lesson.starts && (lesson.id == nil || $0.lesson == nil) }
    }

    /// A lesson that was opened before it had an id gets the one the platform has given it since,
    /// and one that was moved its new hour.
    func settleLessons() {
        var settled = ties
        for lesson in kept.today?.lessons ?? [] {
            guard let id = lesson.id, let at = place(of: lesson) else { continue }
            (settled.lessons[at].lesson, settled.lessons[at].starts) = (id, lesson.starts)
        }
        if settled != ties { tie { $0 = settled } }
    }

    /// The lesson's own notebook: the one it has, or one made now of the file the card names, or
    /// of a blank page when there is none. Nil when that file did not come. The card then says so,
    /// and the next tap opens the lesson without it, as does a second tap while it is on its way.
    /// `waits`: whether for a file that is not on the iPad yet.
    func open(_ lesson: PenToday.Lesson, blank style: PageStyle, waits: Bool = true) async -> UUID? {
        if let notebook = notebook(of: lesson) { return tie(lesson, to: notebook.id) }
        guard let file = file(of: lesson), waits || ties.hashes[file.id].flatMap({ cache?.file($0) }) != nil else {
            return begin(lesson, store.create(title: Words.notebook(of: lesson), style: style).id)
        }
        if let since = coming[file.id], now().timeIntervalSince(since) < 1 { return nil } // the second half of a double tap
        if coming[file.id] != nil || failed[file.id] != nil {
            return begin(lesson, store.create(title: Words.notebook(of: lesson), style: style).id)
        }
        let pdf = await fetch(file.id)
        guard tied(lesson) == nil else { return nil } // it was opened without the file meanwhile
        guard let pdf else {
            // One that has no PDF is passed over: the lesson's next file, or a blank page.
            return bare[file.id] != nil ? await open(lesson, blank: style) : nil
        }
        // The same file can have come under another id, or by the student's own import.
        if let notebook = notebook(of: lesson) { return tie(lesson, to: notebook.id) }
        return begin(lesson, write(on: pdf, of: file.id, title: Words.notebook(of: lesson)))
    }

    private func begin(_ lesson: PenToday.Lesson, _ notebook: UUID?) -> UUID? {
        guard let notebook else { return nil }
        store.setSubject(subject(of: lesson.course)?.id, notebooks: [notebook])
        return tie(lesson, to: notebook)
    }

    /// Whatever the student opens for the lesson from now on is this notebook.
    @discardableResult func tie(_ lesson: PenToday.Lesson, to notebook: UUID) -> UUID {
        if let at = place(of: lesson) {
            if ties.lessons[at].notebook != notebook { tie { $0.lessons[at].notebook = notebook } }
        } else {
            tie { $0.lessons.append(.init(lesson: lesson.id, course: lesson.course, starts: lesson.starts, notebook: notebook)) }
        }
        return notebook
    }

    // MARK: The files of a lesson

    /// The file a tap opens: the first added of the best kind the lesson has. A past exam, an
    /// assignment and the rest are never opened by themselves.
    func file(of lesson: PenToday.Lesson) -> PenFile? {
        guard hasFiles else { return nil }
        let best: [PenFileKind] = [.slides, .lecture, .document, .summary, .handout]
        let files = lesson.material.filter { file in bare[file.id].map(isOld) ?? true }
        return best.lazy.compactMap { kind in files.filter { $0.kind == kind }.min { $0.addedAt < $1.addedAt } }.first
    }

    /// The lesson's file, when its notebook was made without it.
    func late(_ lesson: PenToday.Lesson) -> PenFile? {
        guard let notebook = notebook(of: lesson), let file = file(of: lesson), !Self.has(notebook, ties.hashes[file.id]) else { return nil }
        return file
    }

    /// What else the lesson has, beside the file its card names.
    func others(of lesson: PenToday.Lesson) -> [PenFile] {
        guard hasFiles else { return [] }
        let first = file(of: lesson)?.id
        return lesson.material.filter { $0.id != first }
    }

    /// The live notebook that has this file's pages in it: the one in its course's subject before
    /// another, and the first before a copy of it.
    func notebook(with file: UUID, of course: UUID?) -> Notebook? {
        guard let hash = ties.hashes[file] else { return nil }
        let subject = subject(of: course)?.id
        return store.liveNotebooks.filter { Self.has($0, hash) }
            .min { ($0.subject == subject ? 0 : 1, $0.created) < ($1.subject == subject ? 0 : 1, $1.created) }
    }

    private static func has(_ notebook: Notebook, _ hash: String?) -> Bool {
        guard let hash else { return false }
        return notebook.pages.contains { $0.deletedAt == nil && $0.background?.source == "\(hash).pdf" }
    }

    // MARK: A file to write on

    /// The notebook of a file, made now when it has none. Nil when it did not come (`failed`) or
    /// has no PDF (`bare`).
    func open(_ file: UUID, title: String, of course: UUID?) async -> UUID? {
        if let notebook = notebook(with: file, of: course) { return notebook.id }
        guard coming[file] == nil, let pdf = await fetch(file) else { return nil }
        if let notebook = notebook(with: file, of: course) { return notebook.id } // under another id, or by hand
        guard let notebook = write(on: pdf, of: file, title: title) else { return nil }
        store.setSubject(subject(of: course)?.id, notebooks: [notebook])
        return notebook
    }

    /// Puts the lesson's file at the end of the notebook it already has. One step to take back.
    func add(_ file: PenFile, to notebook: UUID) async {
        guard coming[file.id] == nil, let pdf = await fetch(file.id), let hash = ties.hashes[file.id],
              let before = store.notebook(notebook), !Self.has(before, hash) else { return }
        let job: PDFImportJob
        do { job = try store.importPDF(at: pdf, joining: notebook, options: options("")) } catch { return store.lastError = error.localizedDescription }
        await job.task?.value
        let known = Set(before.pages.map(\.id))
        let new = store.notebook(notebook)?.pages.filter { !known.contains($0.id) && $0.background?.source == "\(hash).pdf" } ?? []
        guard !new.isEmpty else { return }
        store.lastTrashed = .changed(PageChange(notebook: notebook, message: file.kind == .slides ? "המצגת נוספה" : "הקובץ נוסף",
                                                made: Dictionary(uniqueKeysWithValues: new.map { ($0.id, $0.revision) })))
    }

    private func write(on pdf: URL, of file: UUID, title: String) -> UUID? {
        do { return try store.importPDF(at: pdf, options: options(title)).notebookID } catch {
            failed[file] = .unreadable
            return nil
        }
    }

    /// The writing room is the one the student last chose for a file of their own.
    private func options(_ title: String) -> ImportOptions {
        ImportOptions(title: title, margin: settings.string(forKey: "import.room").flatMap(Margin.init(rawValue:)) ?? .none, blankAfterEach: false)
    }

    // MARK: Bringing a file

    /// The file's PDF, for a student who waits for it: what happens to it is on screen.
    private func fetch(_ file: UUID) async -> URL? {
        (failed[file], bare[file]) = (nil, nil)
        if let hash = ties.hashes[file], let here = cache?.file(hash) { return here }
        coming[file] = now()
        defer { coming[file] = nil }
        do { return try await bring(file, quietly: false) } catch PenError.notFound {
            bare[file] = now()
            drop(file)
        } catch {
            if !(error is CancellationError) { failed[file] = error as? PenError ?? .unreadable }
        }
        return nil
    }

    /// Nil when the platform has no PDF of it.
    /// ponytail: a file the student taps while it is being brought ahead is downloaded twice; the
    /// first to end is kept.
    private func bring(_ file: UUID, quietly: Bool) async throws -> URL? {
        guard let cache else { throw PenError.signedOut }
        if let hash = ties.hashes[file], let here = cache.file(hash) { return here }
        let material = try await connection.ask(quietly: quietly) { try await $0.material(file) }
        guard material.url != nil, let hash = material.sha256?.lowercased() else {
            bare[file] = now()
            return nil
        }
        let pdf = try await connection.ask(quietly: quietly) { try await cache.file(for: material, from: $0) }
        if ties.hashes[file] != hash { tie { $0.hashes[file] = hash } }
        return pdf
    }

    /// The files of today's and tomorrow's lessons, before anyone asks: a tap then opens them at
    /// once, also in a room with no network. Only on a network that costs nothing, and not when
    /// the iPad is short of room.
    func bringAhead() {
        isBringingWanted = true
        guard bringing == nil else { return }
        bringing = Task {
            while isBringingWanted {
                isBringingWanted = false
                await bringTodayAndTomorrow()
            }
            bringing = nil
        }
    }

    private func bringTodayAndTomorrow() async {
        let today = Calendar.current.startOfDay(for: now())
        guard hasFiles, connection.state == .connected, let after = Calendar.current.date(byAdding: .day, value: 2, to: today),
              !Storage.isLow(await Storage.room(at: store.directory)) else { return }
        var wanted: Set<String> = []
        for lesson in kept.today?.lessons ?? [] where lesson.starts >= today && lesson.starts < after {
            while let file = file(of: lesson) {
                do {
                    if notebook(with: file.id, of: file.course) == nil { _ = try await bring(file.id, quietly: true) }
                } catch PenError.notFound, PenError.unreadable {
                    break // this one is not to be had; the next lesson's may be
                } catch {
                    return
                }
                if let hash = ties.hashes[file.id] {
                    wanted.insert(hash)
                    break
                }
            }
        }
        cache?.clean(keeping: wanted, before: now().addingTimeInterval(-86_400))
    }
}

extension Words {
    /// "הרצאה 6, רווחי סמך לתוחלת"
    static func about(_ lesson: PenToday.Lesson) -> String {
        [lesson.title, lesson.topic ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// The name of a lesson's notebook: as its card says, and with its day when that would be the name of any other.
    static func notebook(of lesson: PenToday.Lesson) -> String {
        let name = about(lesson)
        return (lesson.topic ?? "").isEmpty && !name.contains(where: \.isNumber)
            ? [name, Day(of: lesson.starts).title].filter { !$0.isEmpty }.joined(separator: ", ") : name
    }
}
