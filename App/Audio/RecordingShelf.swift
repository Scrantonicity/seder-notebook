import Foundation

/// The recordings of every notebook that was opened: in memory, and on disk beside the pages.
///
///     <notebook>/audio/recordings.json      what there is (`RecordingBook`)
///     <notebook>/audio/<id>.aac             a stretch of sound recorded here
///     <notebook>/audio/<id>.m4a, ...        a file that was brought in
///     <notebook>/audio/<id>.words.json      the words heard in a file (`SoundWords`)
///
/// The rule it keeps is the store's: a recording is never lost by the app. A list that cannot
/// be read is set aside, and a sound file that no list names comes back as a recording. A list that
/// does not open stays as it is until it does; what is recorded meanwhile is added to it then. A
/// recording that was running when the app was closed is found with all that reached the disk.
@Observable
final class RecordingShelf {
    private(set) var books: [UUID: RecordingBook] = [:]
    /// Recordings that were cut short by the app being closed and were found since, by
    /// notebook: said to the student once.
    var found: [UUID: UUID] = [:]
    /// The notebooks whose list is there and does not open. What is in their books is from this run alone.
    @ObservationIgnored private var unopened: Set<UUID> = []
    /// The recordings as they were before and after each change to their arrangement, by notebook.
    private var before: [UUID: [(was: [RecordingBook.Recording], made: [RecordingBook.Recording])]] = [:]

    @ObservationIgnored let store: NotebookStore
    private let now: () -> Date

    init(store: NotebookStore, now: @escaping () -> Date = Date.init) {
        (self.store, self.now) = (store, now)
    }

    func book(_ notebook: UUID) -> RecordingBook { books[notebook] ?? RecordingBook() }

    func folder(_ notebook: UUID) -> URL { store.audioFolder(notebook) }

    private func listURL(_ notebook: UUID) -> URL { folder(notebook).appending(path: "recordings.json") }

    func url(of sound: UUID, in notebook: UUID) -> URL? {
        book(notebook).sounds.first { $0.id == sound }.map { folder(notebook).appending(path: $0.file) }
    }

    /// Reads the notebook's recordings, once in the app's run. A notebook with none costs one
    /// look at the disk.
    func open(_ notebook: UUID) {
        guard books[notebook] == nil else { return }
        let fm = FileManager.default
        guard fm.fileExists(atPath: folder(notebook).path(percentEncoded: false)) else {
            books[notebook] = RecordingBook()
            return
        }
        guard !read(notebook) else { return }
        books[notebook] = RecordingBook()
        unopened.insert(notebook)
        store.lastError = "רשימת ההקלטות לא נפתחה כרגע. היא לא נמחקה, והאפליקציה מנסה שוב."
        store.tryAgain { [weak self] in self?.read(notebook) ?? true }
    }

    /// Reads the list and looks after what it lists. False when it is there and does not open: then
    /// nothing is touched, since no sound file is known to be in no list.
    private func read(_ notebook: UUID) -> Bool {
        guard case .success(let data) = Result(catching: { try Data.opened(at: listURL(notebook)) }) else { return false }
        let fm = FileManager.default, new = books[notebook] ?? RecordingBook()
        var book = RecordingBook()
        if let data {
            if let read = try? JSONDecoder().decode(RecordingBook.self, from: data), read.version == RecordingBook.current {
                book = read
            } else {
                // Damaged, or of a later build: kept as it is, and the sound files speak for themselves.
                try? fm.moveItem(at: listURL(notebook), to: listURL(notebook).appendingPathExtension("corrupt-\(Int(now().timeIntervalSince1970))"))
            }
        }
        let read = book
        heal(&book, in: notebook, but: new.sounds)
        for file in book.purge(before: now().addingTimeInterval(-NotebookStore.trashLifetime)) {
            remove(file, in: notebook)
        }
        book.add(new)
        (books[notebook], before[notebook]) = (book, nil) // no step back to a book that was not known whole
        unopened.remove(notebook)
        if book != read { write(notebook) }
        return true
    }

    /// Gives back what a closed app left behind: the length of a recording that never ended,
    /// and the sound files that no recording names, `new` ones apart.
    private func heal(_ book: inout RecordingBook, in notebook: UUID, but new: [RecordingBook.Sound]) {
        let folder = folder(notebook)
        let fm = FileManager.default
        for i in book.recordings.indices where book.recordings[i].running != nil {
            for (c, clip) in book.recordings[i].clips.enumerated() {
                guard let s = book.sounds.firstIndex(where: { $0.id == clip.sound }), book.sounds[s].seconds == 0,
                      let seconds = SoundWriter.seconds(of: folder.appending(path: book.sounds[s].file)) else { continue }
                book.sounds[s].seconds = seconds
                book.recordings[i].clips[c].to = seconds
                for n in book.spans.indices where book.spans[n].sound == clip.sound { book.spans[n].seconds = seconds }
            }
            // A file with something in it that cannot be read today is tried again next time.
            let unread = book.recordings[i].clips.contains { clip in
                clip.seconds == 0 && book.sounds.contains { $0.id == clip.sound && size(folder.appending(path: $0.file)) > 0 }
            }
            guard !unread else { continue }
            book.recordings[i].running = nil
            book.recordings[i].clips.removeAll { $0.seconds == 0 }
            if !book.recordings[i].clips.isEmpty { found[notebook] = book.recordings[i].id }
        }
        // Stopped before the first sound: nothing was recorded.
        book.recordings.removeAll { $0.clips.isEmpty && $0.running == nil }
        let known = Set((book.sounds + new).map(\.file))
        let keys: Set<URLResourceKey> = [.creationDateKey]
        let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
        for file in files where SoundImport.reads(file) && !known.contains(file.lastPathComponent) {
            guard let seconds = SoundWriter.seconds(of: file) else { continue }
            let made = (try? file.resourceValues(forKeys: keys))?.creationDate ?? now()
            let sound = RecordingBook.Sound(id: UUID(uuidString: file.deletingPathExtension().lastPathComponent) ?? UUID(),
                                            file: file.lastPathComponent, seconds: seconds)
            let recording = RecordingBook.Recording(title: book.nextTitle, made: made, clips: [.init(sound: sound.id, from: 0, to: seconds)])
            book.sounds.append(sound)
            book.spans.append(.init(sound: sound.id, at: made, seconds: seconds))
            book.recordings.append(recording)
            found[notebook] = recording.id
        }
    }

    /// A sound file that no recording needs, with the words that were heard in it.
    private func remove(_ file: String, in notebook: UUID) {
        let sound = folder(notebook).appending(path: file)
        try? FileManager.default.removeItem(at: sound)
        try? FileManager.default.removeItem(at: sound.deletingPathExtension().appendingPathExtension("words.json"))
    }

    private func size(_ url: URL) -> Int { (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }

    /// Every change goes through here: in memory, then on disk.
    func change(_ notebook: UUID, _ change: (inout RecordingBook) -> Void) {
        open(notebook)
        var book = book(notebook)
        change(&book)
        guard book != books[notebook] else { return }
        books[notebook] = book
        write(notebook)
    }

    private func write(_ notebook: UUID) {
        guard store.notebook(notebook) != nil else { return } // deleted for good, with its folder
        guard !unopened.contains(notebook) else { return } // `read` adds to the list what is new, once it opens
        do {
            try FileManager.default.createDirectory(at: folder(notebook), withIntermediateDirectories: true)
            try JSONEncoder().encode(book(notebook)).write(to: listURL(notebook), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            // The sound itself is in its own file, and comes back without the list.
            store.lastError = NotebookStore.isOutOfSpace(error) ? NotebookStore.noSpace : "רשימת ההקלטות לא נשמרה: \(error.localizedDescription)"
        }
    }

    // MARK: What the student arranges, which can be taken back

    func arrange(_ notebook: UUID, _ change: (inout RecordingBook) -> Void) {
        let was = book(notebook).recordings
        self.change(notebook, change)
        let made = book(notebook).recordings
        if made != was { before[notebook, default: []].append((was, made)) }
    }

    func canUndo(_ notebook: UUID) -> Bool { !(before[notebook] ?? []).isEmpty }

    /// Takes back what the step changed and nothing else. A recording that it left as it was may have
    /// ended since: that one stays as it is now.
    func undo(_ notebook: UUID) {
        guard let (was, made) = before[notebook]?.popLast() else { return }
        change(notebook) { book in
            let here = book.recordings
            book.recordings = was.compactMap { old in made.contains(old) ? here.first { $0.id == old.id } : old }
        }
    }

    /// From here on the steps before cannot be taken back: a recording was added or deleted for
    /// good since, and a step back would drop it or bring back one whose file is gone.
    func forgetSteps(_ notebook: UUID) { before[notebook] = nil }

    func trash(_ ids: Set<UUID>, in notebook: UUID) {
        let date = now()
        arrange(notebook) { $0.trash(ids, at: date) }
    }

    func deleteForever(_ id: UUID, in notebook: UUID) {
        guard book(notebook).recording(id)?.deleted != nil else { return }
        var files: [String] = []
        change(notebook) {
            $0.recordings.removeAll { $0.id == id }
            files = $0.purge(before: .distantPast)
        }
        for file in files { remove(file, in: notebook) }
        forgetSteps(notebook)
    }
}
