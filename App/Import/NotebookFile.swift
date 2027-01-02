import Foundation

/// A notebook as one file, to send or to keep. It opens again as a notebook, with its ink, its
/// pictures and, when they were left in, its recordings:
///
///     8 bytes     what the file is
///     8 bytes     how long the record is, the lowest byte first
///     the record  a `CopyRecord`: the notebook, and how long each of its files is, by its path
///     the files   their bytes, one after another in the order of their paths, not packed
///
/// The lengths in the record come to the length of the file, so one that did not come whole is
/// known before anything is read out of it, and nothing in it can grow when it is opened. Only
/// what the pages show goes in: no pages or recordings of the trash, no earlier versions, no subject.
nonisolated enum NotebookFile {
    static let ending = "sedernotebook"
    private static let mark = Data("SEDERNB1".utf8)
    /// More than the record of any notebook: a page takes less than a thousand bytes in it.
    private static let longestRecord = 64 << 20

    static func reads(_ url: URL) -> Bool { url.pathExtension.lowercased() == ending }

    enum Failure: LocalizedError {
        case damaged, newer

        var errorDescription: String? {
            switch self {
            case .damaged: "קובץ המחברת פגום או לא הגיע כולו. כדאי לבקש אותו שוב."
            case .newer: "הקובץ נוצר בגרסה חדשה יותר של האפליקציה. צריך לעדכן אותה קודם."
            }
        }
    }

    // MARK: Out

    /// Writes `notebook`, with the pages it has here, from its folder to `url`. `waiting`: files of
    /// its pages, by name, that are newer in memory than on disk.
    static func write(_ notebook: Notebook, from folder: URL, waiting: [String: Data] = [:], recordings: Bool, to url: URL) throws {
        let fm = FileManager.default
        var paths: Set<String> = [], ready = waiting
        for page in notebook.pages {
            let files = PageFiles(folder: folder, page: page.id)
            paths.formUnion(PageFiles.Part.allCases.map { files.url($0).lastPathComponent })
            if let source = page.background?.source { paths.insert("sources/\(source)") }
            let name = files.url(.elements).lastPathComponent
            guard let data = waiting[name] ?? (try? Data(contentsOf: folder.appending(path: name))) else { continue }
            // Things that cannot be read here may be read there: then no picture is left behind.
            let pictures = PageElements.decode(data)?.compactMap(\.pictureFile)
                ?? (try? fm.contentsOfDirectory(atPath: folder.appending(path: "media").path(percentEncoded: false))) ?? []
            paths.formUnion(pictures.filter(PageElements.isFileName).map { "media/\($0)" })
        }
        if recordings, let book = RecordingBook.sent(from: folder.appending(path: "audio")) {
            ready["audio/recordings.json"] = try JSONEncoder().encode(book)
            paths.insert("audio/recordings.json")
            for file in book.sounds.map(\.file) {
                paths.insert("audio/\(file)")
                paths.insert("audio/\((file as NSString).deletingPathExtension).words.json")
            }
        }

        var files: [String: CopyRecord.Stamp] = [:]
        for path in paths {
            let size = ready[path]?.count ?? (try? fm.attributesOfItem(atPath: folder.appending(path: path).path(percentEncoded: false)))?[.size] as? Int
            files[path] = size.map { CopyRecord.Stamp(size: $0, date: notebook.modified) }
        }
        var sent = notebook
        (sent.deletedAt, sent.isSample, sent.pinned, sent.subject, sent.readOnly, sent.textOnly, sent.handIn) = (nil, false, nil, nil, nil, nil, nil)
        let record = try JSONEncoder().encode(CopyRecord(notebook: sent, subjects: [], files: files))

        try Data().write(to: url)
        let out = try FileHandle(forWritingTo: url)
        defer { try? out.close() }
        try out.write(contentsOf: mark + (0..<8).map { UInt8(truncatingIfNeeded: record.count >> ($0 * 8)) } + record)
        for path in files.keys.sorted() {
            if let data = ready[path] { try out.write(contentsOf: data); continue }
            let file = try FileHandle(forReadingFrom: folder.appending(path: path))
            defer { try? file.close() }
            // It was written again since it was measured: another try finds it at rest.
            guard try file.seekToEnd() == files[path]?.size ?? 0 else { throw CocoaError(.fileReadUnknown) }
            try file.seek(toOffset: 0)
            try pour(files[path]?.size ?? 0, from: file, to: out)
        }
    }

    // MARK: In

    /// Lays the notebook in a file out in a new folder, which the caller deletes. The file may come
    /// from anywhere: every name, length and measure in it is looked at before anything is written.
    @concurrent static func open(_ url: URL) async throws -> CopyFound {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let whole = Int(try file.seekToEnd())
        try file.seek(toOffset: 0)
        guard let head = try file.read(upToCount: 16), head.count == 16, head.prefix(8) == mark else { throw Failure.damaged }
        let length = head.suffix(8).reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        guard length <= longestRecord, Int(length) <= whole - 16, let data = try file.read(upToCount: Int(length)), data.count == Int(length) else { throw Failure.damaged }

        struct Version: Decodable { let version: Int }
        guard let version = try? JSONDecoder().decode(Version.self, from: data).version else { throw Failure.damaged }
        guard version <= CopyRecord.current else { throw Failure.newer }
        guard var record = try? JSONDecoder().decode(CopyRecord.self, from: data), isSound(record, of: whole - 16 - Int(length)) else { throw Failure.damaged }
        let title = record.notebook.title.components(separatedBy: .controlCharacters.union(.newlines)).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        record.notebook.title = title.isEmpty ? "מחברת" : String(title.prefix(200))

        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appending(path: "arrived-\(UUID().uuidString)", directoryHint: .isDirectory)
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for (path, stamp) in record.files.sorted(by: { $0.key < $1.key }) {
                let place = folder.appending(path: path)
                try fm.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data().write(to: place)
                let out = try FileHandle(forWritingTo: place)
                defer { try? out.close() }
                try pour(stamp.size, from: file, to: out)
            }
            guard isSound(folder, record.notebook) else { throw Failure.damaged }
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
        return CopyFound(folder: folder, record: record)
    }

    /// Whether this is a record the app writes, with files that come to `length` bytes.
    private static func isSound(_ record: CopyRecord, of length: Int) -> Bool {
        let pages = record.notebook.pages
        guard !pages.isEmpty, Set(pages.map(\.id)).count == pages.count, record.notebook.scale?.isGood ?? true else { return false }
        let places = pages.allSatisfy { page in
            [PageGeometry.size.width, Board.size.width].contains(page.size.width) && (1...100_000).contains(page.size.height)
                && (0...1_000_000_000).contains(page.revision) && (0...1_000_000_000).contains(page.elementsRevision ?? 0)
                && page.background.map { PageElements.isFileName($0.source) && (0...1_000_000).contains($0.pageIndex) && isSound($0.slideRect) } ?? true
        }
        var left = length
        for (path, stamp) in record.files {
            let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
            let named = parts.count == 1 ? PageFiles.part(named: path) != nil
                : parts.count == 2 && ["media", "sources", "audio"].contains(parts[0]) && PageElements.isFileName(parts[1]) && !parts[1].hasPrefix(".")
            guard named, (0...left).contains(stamp.size) else { return false }
            left -= stamp.size
        }
        return places && left == 0
    }

    /// Whether the files name nothing outside the notebook, and put nothing where no page is.
    private static func isSound(_ folder: URL, _ notebook: Notebook) -> Bool {
        let audio = folder.appending(path: "audio")
        if let data = try? Data(contentsOf: audio.appending(path: "recordings.json")), let book = try? JSONDecoder().decode(RecordingBook.self, from: data) {
            let seconds = book.sounds.map(\.seconds) + book.spans.flatMap { [$0.from, $0.seconds, $0.rate] } + book.recordings.flatMap { $0.clips.flatMap { [$0.from, $0.to] } }
            guard book.sounds.allSatisfy({ PageElements.isFileName($0.file) }), seconds.allSatisfy({ (0...10_000_000).contains($0) }) else { return false }
        }
        return notebook.pages.allSatisfy { page in
            let files = PageFiles(folder: folder, page: page.id)
            return (PageElements.read(files.url(.elements)) + PageElements.read(files.url(.elementsLate))).allSatisfy {
                isSound($0.frame) && abs($0.angle) < 1_000_000 && ($0.pictureFile.map(PageElements.isFileName) ?? true)
            }
        }
    }

    private static func isSound(_ rect: CGRect) -> Bool {
        [rect.origin.x, rect.origin.y, rect.size.width, rect.size.height].allSatisfy { abs($0) < 1_000_000 }
    }

    /// Moves the next `size` bytes of one file to another, a piece at a time.
    private static func pour(_ size: Int, from: FileHandle, to: FileHandle) throws {
        var left = size
        while left > 0 {
            try Task.checkCancellation()
            let read = try autoreleasepool {
                let piece = try from.read(upToCount: min(left, 1 << 20)) ?? Data()
                try to.write(contentsOf: piece)
                return piece.count
            }
            guard read > 0 else { throw Failure.damaged }
            left -= read
        }
    }
}

nonisolated extension RecordingBook {
    /// The recordings in a notebook's `audio` folder that can go out with it: not those in the
    /// trash, and not one that is still running. Nil when there are none.
    static func sent(from audio: URL) -> RecordingBook? {
        guard let data = try? Data(contentsOf: audio.appending(path: "recordings.json")), var book = try? JSONDecoder().decode(RecordingBook.self, from: data) else { return nil }
        book.recordings.removeAll { $0.deleted != nil || $0.running != nil }
        _ = book.purge(before: .distantPast)
        book.sounds.removeAll { !PageElements.isFileName($0.file) }
        return book.recordings.isEmpty ? nil : book
    }
}
