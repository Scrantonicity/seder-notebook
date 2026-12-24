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
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var made: [URL] = []
        for recording in recordings {
            var name = SoundExport.name(recording.title)
            // Two of one name do not write over each other.
            if made.contains(where: { $0.lastPathComponent == name + ".m4a" }) { name += " \(made.count + 1)" }
            let file = folder.appending(path: name + ".m4a")
            let sounds = Dictionary(uniqueKeysWithValues: Set(recording.clips.map(\.sound)).compactMap { id in url(of: id, in: notebook).map { (id, $0) } })
            try await SoundExport.write(recording.clips, files: sounds, to: file)
            made.append(file)
        }
        return made
    }
}
