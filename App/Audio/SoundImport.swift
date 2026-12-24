import AVFoundation
import Foundation
import UniformTypeIdentifiers

/// Sound files that were not recorded here.
nonisolated enum SoundImport {
    /// What can be brought in: a sound of a kind the iPad plays, or the sound of a film.
    static let kinds: [UTType] = [.audio, .mpeg4Movie, .quickTimeMovie]

    static func reads(_ file: URL) -> Bool {
        guard let type = UTType(filenameExtension: file.pathExtension) else { return false }
        return kinds.contains { type.conforms(to: $0) }
    }
}

extension SoundImport {
    /// Puts a copy of the sound in `folder`. Of a film only its sound is kept. A name of its own
    /// comes last, so that a copy that was cut short is never taken for a recording.
    @concurrent static func copy(_ file: URL, into folder: URL, as id: UUID) async throws -> RecordingBook.Sound {
        let allowed = file.startAccessingSecurityScopedResource()
        defer { if allowed { file.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = AVURLAsset(url: file)
        guard try await !source.loadTracks(withMediaType: .audio).isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        let isFilm = try await !source.loadTracks(withMediaType: .video).isEmpty
        let part = folder.appending(path: "\(id.uuidString).part")
        defer { try? fm.removeItem(at: part) }
        if isFilm {
            try await SoundExport.write(source, to: part)
        } else {
            try fm.copyItem(at: file, to: part)
        }
        let name = "\(id.uuidString).\(isFilm ? "m4a" : file.pathExtension.lowercased())"
        let seconds = try await source.load(.duration).seconds
        guard seconds.isFinite, seconds > 0 else { throw CocoaError(.fileReadCorruptFile) }
        try fm.moveItem(at: part, to: folder.appending(path: name))
        return RecordingBook.Sound(id: id, file: name, seconds: seconds, imported: true)
    }
}

extension RecordingShelf {
    /// Adds the files to the notebook as recordings. Gives back the names of those with no sound
    /// that can be used.
    func bring(_ files: [URL], into notebook: UUID) async -> [String] {
        open(notebook)
        var failed: [String] = []
        for file in files {
            do {
                let sound = try await SoundImport.copy(file, into: folder(notebook), as: UUID())
                change(notebook) { book in
                    book.sounds.append(sound)
                    // No span: ink is tied to it only once it is played here.
                    book.recordings.append(.init(title: file.deletingPathExtension().lastPathComponent, made: .now,
                                                 clips: [.init(sound: sound.id, from: 0, to: sound.seconds)]))
                }
                forgetSteps(notebook)
            } catch {
                if NotebookStore.isOutOfSpace(error) { store.lastError = NotebookStore.noSpace }
                failed.append(file.lastPathComponent)
            }
        }
        return failed
    }
}
