import Foundation

/// The recordings of every notebook that was opened: in memory, and on disk beside the pages.
///
///     <notebook>/audio/recordings.json      what there is (`RecordingBook`)
///     <notebook>/audio/<id>.aac             a stretch of sound recorded here
///     <notebook>/audio/<id>.m4a, ...        a file that was brought in
///     <notebook>/audio/<id>.words.json      the words heard in a file (`SoundWords`)
///
/// The rule it keeps is the store's: a recording is never lost by the app. A list that cannot
/// be read is set aside, and a sound file that no list names comes back as a recording. One that
/// does not open is left as it is and tried again (`KeptFile`). A recording that was running when
/// the app was closed is found with all that reached the disk.
@Observable
final class RecordingShelf {
    private var lists: [UUID: KeptFile<RecordingBook>] = [:]
    /// The notebooks whose list was gone over since it was read (`change`).
    @ObservationIgnored private var healed: Set<UUID> = []
    /// Recordings that were cut short by the app being closed and were found since, by
    /// notebook: said to the student once.
    var found: [UUID: UUID] = [:]
    /// The recordings as they were before each change to their arrangement, by notebook.
    private var before: [UUID: [[RecordingBook.Recording]]] = [:]

    @ObservationIgnored let store: NotebookStore
    private let now: () -> Date

    init(store: NotebookStore, now: @escaping () -> Date = Date.init) {
        (self.store, self.now) = (store, now)
    }

    func book(_ notebook: UUID) -> RecordingBook { lists[notebook]?.value ?? RecordingBook() }

    func folder(_ notebook: UUID) -> URL { store.audioFolder(notebook) }

    func url(of sound: UUID, in notebook: UUID) -> URL? {
        book(notebook).sounds.first { $0.id == sound }.map { folder(notebook).appending(path: $0.file) }
    }

    /// Reads the notebook's recordings, once in the app's run. While their list does not open nothing is
    /// written and nothing is let go.
    func open(_ notebook: UUID) {
        guard lists[notebook] == nil else { return }
        let list = KeptFile(folder(notebook).appending(path: "recordings.json"), empty: RecordingBook(), now: now, mend: { book in
            // One of a later build is kept as it is, and the sound files speak for themselves.
            guard book.version == RecordingBook.current else { throw CocoaError(.fileReadCorruptFile) }
            return book
        })
        lists[notebook] = list
        list.opened = { [weak self] in self?.change(notebook) { _ in } }
        if list.found != .unopened { change(notebook) { _ in } }
    }

    /// Gives back what a closed app left behind: the length of a recording that never ended.
    private func close(_ book: inout RecordingBook, in notebook: UUID) {
        let folder = folder(notebook)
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
    }

    /// Brings back the sound files that no recording names, each as a recording.
    private func gather(_ book: inout RecordingBook, in notebook: UUID) {
        let known = Set(book.sounds.map(\.file))
        let keys: Set<URLResourceKey> = [.creationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder(notebook), includingPropertiesForKeys: Array(keys))) ?? []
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

    /// Every change goes through here: in memory, and on disk. The first one after the list was read goes
    /// over what a closed app left behind, and lets go of what was in the trash for long enough.
    func change(_ notebook: UUID, _ change: (inout RecordingBook) -> Void) {
        open(notebook)
        guard let list = lists[notebook], store.notebook(notebook) != nil else { return } // deleted for good, with its folder
        do {
            try list.change(keeping: true) { book in
                guard !healed.contains(notebook) else { return change(&book) }
                close(&book, in: notebook) // before the change: what it begins to record is not left behind
                let was = book
                change(&book)
                guard list.found != .unopened || book != was else { return } // one that did not open is not begun anew for nothing
                healed.insert(notebook)
                gather(&book, in: notebook) // after the change: it may name a file that was just put there
                for file in book.purge(before: now().addingTimeInterval(-NotebookStore.trashLifetime)) { remove(file, in: notebook) }
            }
        } catch {
            // The sound itself is in its own file, and comes back without the list.
            store.lastError = NotebookStore.isOutOfSpace(error) ? NotebookStore.noSpace : "רשימת ההקלטות לא נשמרה: \(error.localizedDescription)"
        }
    }

    // MARK: What the student arranges, which can be taken back

    func arrange(_ notebook: UUID, _ change: (inout RecordingBook) -> Void) {
        self.change(notebook) { _ in } // a list that opens only now is gone over first: that is no step to take back
        var was: [RecordingBook.Recording] = []
        self.change(notebook) { book in
            was = book.recordings
            change(&book)
        }
        if book(notebook).recordings != was { before[notebook, default: []].append(was) }
    }

    func canUndo(_ notebook: UUID) -> Bool { !(before[notebook] ?? []).isEmpty }

    func undo(_ notebook: UUID) {
        guard let was = before[notebook]?.popLast() else { return }
        change(notebook) { $0.recordings = was }
    }

    /// From here on the steps before cannot be taken back: a recording was added or deleted for
    /// good since, and a step back would drop it or bring back one whose file is gone.
    func forgetSteps(_ notebook: UUID) { before[notebook] = nil }

    func trash(_ ids: Set<UUID>, in notebook: UUID) {
        let date = now()
        arrange(notebook) { $0.trash(ids, at: date) }
    }

    func deleteForever(_ id: UUID, in notebook: UUID) {
        var files: [String]?
        change(notebook) { book in
            guard book.recording(id)?.deleted != nil else { return }
            book.recordings.removeAll { $0.id == id }
            files = book.purge(before: .distantPast)
        }
        guard let files else { return }
        for file in files { remove(file, in: notebook) }
        forgetSteps(notebook)
    }
}
