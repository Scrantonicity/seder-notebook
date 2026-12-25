import CryptoKit
import Foundation

/// The courses' files as they came, each once and under the hash of what is in it. Handed to the
/// import as any file is, never shared, and in a folder that no backup of the iPad has.
nonisolated struct MaterialCache: Sendable {
    let folder: URL

    /// The file with this hash, when it is on this iPad.
    func file(_ hash: String) -> URL? {
        let file = folder.appending(path: "\(hash).pdf")
        return FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) ? file : nil
    }

    /// The file on this iPad, downloaded when it is not here yet. It stays the cache's: copy it,
    /// do not move or change it. Throws `.unreadable` for a file whose bytes are not the ones the
    /// platform named.
    @concurrent func file(for material: PenMaterial, from api: PenAPI) async throws -> URL {
        // A hash becomes a file name only when it is one: it comes from outside.
        guard let hash = material.sha256?.lowercased(), hash.utf8.count == 64, hash.allSatisfy(\.isHexDigit), let link = material.url else {
            throw PenError.unreadable
        }
        if let here = file(hash) { return here }
        let new = try await api.download(link)
        defer { try? FileManager.default.removeItem(at: new) }
        // Mapped, not read: a deck can be hundreds of megabytes.
        let found = SHA256.hash(data: try Data(contentsOf: new, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard found == hash else { throw PenError.unreadable }
        try Self.make(folder)
        let place = folder.appending(path: "\(hash).pdf")
        do { try FileManager.default.moveItem(at: new, to: place) } catch {
            // Another download of the same file ended first, or there is no room for it.
            guard file(hash) != nil else { throw error }
        }
        return place
    }

    /// Removes the files that came before `day` and are not among `hashes`. A notebook made of one
    /// has its own copy.
    func clean(keeping hashes: Set<String>, before day: Date) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where file.pathExtension == "pdf" && !hashes.contains(file.deletingPathExtension().lastPathComponent) {
            guard let came = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, came < day else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    static func make(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var (folder, values) = (folder, URLResourceValues())
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }
}
