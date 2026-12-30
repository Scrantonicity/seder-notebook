import AVFoundation
import Foundation

/// A recording as one file, for another app: trimmed and joined as the student left it.
nonisolated enum SoundExport {
    @concurrent static func write(_ sound: AVAsset, to file: URL) async throws {
        guard let session = AVAssetExportSession(asset: sound, presetName: AVAssetExportPresetAppleM4A) else { throw CocoaError(.fileWriteUnknown) }
        session.outputURL = file
        session.outputFileType = .m4a
        await session.export()
        if let error = session.error { throw error }
    }

    @concurrent static func write(_ clips: [RecordingBook.Clip], files: [UUID: URL], to file: URL) async throws {
        try await write(await SoundTrack.joined(clips, files: files), to: file)
    }

    /// The same, told whether all of it is heard: a sound that does not read is silent in the file, and
    /// where none of them reads there is no file.
    @concurrent static func writeWhole(_ clips: [RecordingBook.Clip], files: [UUID: URL], to file: URL) async throws -> Bool {
        let asked = Set(clips.map(\.sound))
        var read = 0
        for id in asked {
            guard let url = files[id], let tracks = try? await AVURLAsset(url: url).loadTracks(withMediaType: .audio), !tracks.isEmpty else { continue }
            read += 1
        }
        guard read > 0 else { throw CocoaError(.fileReadCorruptFile) }
        try await write(clips, files: files, to: file)
        return read == asked.count
    }

    /// The recordings as files with their names, in `folder`. `sounds`: where each sound is.
    @concurrent static func files(of recordings: [RecordingBook.Recording], sounds: [UUID: URL], in folder: URL) async throws -> [URL] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var made: [URL] = []
        for recording in recordings {
            try Task.checkCancellation()
            var name = Self.name(recording.title)
            // Two of one name do not write over each other.
            if made.contains(where: { $0.lastPathComponent == name + ".m4a" }) { name += " \(made.count + 1)" }
            let file = folder.appending(path: name + ".m4a")
            try await write(recording.clips, files: sounds, to: file)
            made.append(file)
        }
        return made
    }

    /// The folder of a notebook's recordings in a ZIP.
    static let inZip = "הקלטות"

    /// `file` and the recordings of the notebook whose sounds are in `audio`, in one ZIP of the
    /// file's name, in its place. The file as it is when there are no recordings.
    @concurrent static func pack(_ file: URL, withSoundOf audio: URL) async throws -> URL {
        let fm = FileManager.default
        guard let book = RecordingBook.sent(from: audio) else { return file }
        let folder = file.deletingPathExtension()
        try await recordings(of: book, from: audio, in: folder.appending(path: inZip, directoryHint: .isDirectory))
        try fm.moveItem(at: file, to: folder.appending(path: file.lastPathComponent))
        return try zip(folder)
    }

    /// The recordings of that notebook in a ZIP that may be thrown away after. Nil: it has none.
    @concurrent static func zip(soundOf audio: URL) async throws -> URL? {
        guard let book = RecordingBook.sent(from: audio) else { return nil }
        let folder = FileManager.default.temporaryDirectory.appending(path: "recordings-\(UUID().uuidString)").appending(path: inZip, directoryHint: .isDirectory)
        try await recordings(of: book, from: audio, in: folder)
        return try zip(folder)
    }

    @concurrent private static func recordings(of book: RecordingBook, from audio: URL, in folder: URL) async throws {
        let sounds = Dictionary(book.sounds.map { ($0.id, audio.appending(path: $0.file)) }) { first, _ in first }
        _ = try await files(of: book.recordings, sounds: sounds, in: folder)
    }

    /// `folder` as a ZIP beside it, and the folder goes. The system makes one of a folder that is
    /// to be sent, and takes it back when the reading ends.
    private static func zip(_ folder: URL) throws -> URL {
        let fm = FileManager.default, zip = folder.deletingLastPathComponent().appending(path: folder.lastPathComponent + ".zip")
        var failure: NSError?, result: Result<Void, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &failure) { made in
            result = Result { try fm.moveItem(at: made, to: zip) }
        }
        try? fm.removeItem(at: folder)
        guard let result else { throw failure ?? CocoaError(.fileWriteUnknown) }
        try result.get()
        return zip
    }

    /// A title is free text, and a file's name is not.
    static func name(_ title: String) -> String {
        let clean = title.components(separatedBy: CharacterSet(charactersIn: "/\\:?*\"<>|\n")).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return clean.isEmpty ? "הקלטה" : String(clean.prefix(80))
    }
}

extension RecordingShelf {
    /// The recordings as files with their names, in a folder of their own that the system clears.
    func files(of recordings: [RecordingBook.Recording], in notebook: UUID) async throws -> [URL] {
        let folder = FileManager.default.temporaryDirectory.appending(path: "recordings-\(UUID().uuidString)")
        let sounds = Dictionary(uniqueKeysWithValues: Set(recordings.flatMap(\.clips).map(\.sound)).compactMap { id in url(of: id, in: notebook).map { (id, $0) } })
        return try await SoundExport.files(of: recordings, sounds: sounds, in: folder)
    }
}
