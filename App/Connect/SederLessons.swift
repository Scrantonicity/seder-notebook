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
            // One with nothing to open is passed over: the lesson's next file, or a blank page.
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

    /// The notebook of a file, made now when it has none. Nil when it did not come or did not open
    /// (`failed`), or has nothing to open (`bare`).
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
        do { job = try store.importPDF(at: pdf, name: pdf.lastPathComponent, joining: notebook, options: options("")) } catch { return store.lastError = error.localizedDescription }
        await job.task?.value
        let known = Set(before.pages.map(\.id))
        let new = store.notebook(notebook)?.pages.filter { !known.contains($0.id) && $0.background?.source == "\(hash).pdf" } ?? []
        guard !new.isEmpty else { return }
        store.lastTrashed = .changed(PageChange(notebook: notebook, message: file.kind == .slides ? "המצגת נוספה" : "הקובץ נוסף",
                                                made: Dictionary(uniqueKeysWithValues: new.map { ($0.id, $0.revision) })))
    }

    /// `margin`: the writing room, when it is not the student's own choice.
    func write(on pdf: URL, of file: UUID, title: String, margin: Margin? = nil) -> UUID? {
        var options = options(title)
        if let margin { options.margin = margin }
        // By the name it has in the cache: of pages made here, the hash of what they were made of.
        do { return try store.importPDF(at: pdf, name: pdf.lastPathComponent, options: options).notebookID } catch {
            fail(file, error)
            return nil
        }
    }

    /// The writing room is the one the student last chose for a file of their own.
    private func options(_ title: String) -> ImportOptions {
        ImportOptions(title: title, margin: settings.string(forKey: "import.room").flatMap(Margin.init(rawValue:)) ?? .none, blankAfterEach: false)
    }

    // MARK: Bringing a file

    /// The file's PDF, for a student who waits for it: what happens to it is on screen.
    func fetch(_ file: UUID) async -> URL? {
        (failed[file], reasons[file], bare[file]) = (nil, nil, nil)
        gone.remove(file)
        if let hash = ties.hashes[file], let here = cache?.file(hash) { return here }
        coming[file] = now()
        defer { coming[file] = nil }
        do {
            guard let here = try await bring(file, quietly: false) else { return nil }
            return here.pathExtension == "pdf" ? here : try await pages(of: here)
        } catch PenError.notFound {
            bare[file] = now()
            gone.insert(file)
        } catch is CancellationError {} catch { fail(file, error) }
        return nil
    }

    /// What is said of a file that came and did not open is its own reason, when it has one.
    private func fail(_ file: UUID, _ error: any Error) {
        failed[file] = error as? PenError ?? .unreadable
        guard !(error is PenError) else { return }
        reasons[file] = switch error {
        case _ where NotebookStore.isOutOfSpace(error): NotebookStore.noSpace
        case ImportError.unreadable: Words.didNotOpen
        // Its own line is for a file of the student's, who can part it.
        case MarkdownFile.Failure.tooLong: "הקובץ ארוך מדי לאייפד. אפשר לפתוח אותו ב-Seder במחשב."
        default: (error as? any LocalizedError)?.errorDescription ?? Words.didNotOpen
        }
    }

    /// The pages of a file that came as it is, made once: they take its place. Not while the pen is
    /// at work: the system's reader of documents needs the main thread for a moment at a time.
    /// ponytail: one who writes with no pause at all is waited for a minute, no longer.
    private func pages(of original: URL) async throws -> URL {
        guard let cache else { throw PenError.signedOut }
        let hash = original.deletingPathExtension().lastPathComponent
        for _ in 0..<60 where store.saveState == .saving { try await Task.sleep(for: .seconds(1)) }
        do {
            let made = try await makePages(original)
            defer { try? FileManager.default.removeItem(at: made) }
            _ = try PDFImportJob.open(made)
            guard self.cache?.folder == cache.folder else { throw CancellationError() } // signed out meanwhile
            unmade.remove(hash)
            return try cache.keep(made, for: hash)
        } catch {
            guard self.cache?.folder == cache.folder else { throw CancellationError() }
            if let here = cache.file(hash) { return here } // the same file under another id was first
            if !(error is CancellationError) { unmade.insert(hash) }
            throw error
        }
    }

    /// The file's PDF, or its original when it has none; nil when there is nothing to open. Ahead of
    /// time an original only waits here: its pages are made when the student asks for them.
    /// ponytail: a file the student taps while it is being brought ahead is downloaded twice; the
    /// first to end is kept.
    private func bring(_ file: UUID, quietly: Bool) async throws -> URL? {
        guard let cache else { throw PenError.signedOut }
        if let hash = ties.hashes[file], let here = cache.file(hash) ?? (quietly || !unmade.contains(hash) ? cache.original(hash) : nil) { return here }
        let material = try await connection.ask(quietly: quietly) { try await $0.material(file) }
        gone.remove(file)
        guard let hash = material.source?.hash else {
            bare[file] = now()
            return nil
        }
        bare[file] = nil
        let here = try await connection.ask(quietly: quietly) { try await cache.file(for: material, from: $0) }
        if ties.hashes[file] != hash { tie { $0.hashes[file] = hash } }
        return here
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
        // Also what the student is waiting for: its pages may be being made of it now.
        wanted.formUnion(coming.keys.compactMap { ties.hashes[$0] })
        cache?.clean(keeping: wanted, before: now().addingTimeInterval(-86_400))
    }
}

extension Words {
    /// A file with nothing to open here, or that gave no pages.
    static let didNotOpen = "הקובץ לא נפתח. אפשר לפתוח אותו ב-Seder במחשב."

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
