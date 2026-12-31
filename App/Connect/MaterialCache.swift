import CryptoKit
import Foundation

/// The courses' files as they came, each once and under the hash of what is in it. One that has no
/// PDF waits here as it is until its pages are made, and they take its place under the same hash.
/// Handed to the import as any file is, never shared, and in a folder that no backup of the iPad has.
nonisolated struct MaterialCache: Sendable {
    let folder: URL

    /// The PDF with this hash, when it is on this iPad.
    func file(_ hash: String) -> URL? { there("\(hash).pdf") }

    /// The original with this hash, when it is on this iPad and its pages were not made yet.
    func original(_ hash: String) -> URL? { CoursePages.endings.values.lazy.compactMap { there("\(hash).\($0)") }.first }

    private func there(_ name: String) -> URL? {
        let file = folder.appending(path: name)
        return FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) ? file : nil
    }

    /// The file on this iPad, its PDF or its original, downloaded when it is not here yet. It stays
    /// the cache's: copy it, do not move or change it. Throws `.unreadable` for a file whose bytes are not the ones the
    /// platform named.
    @concurrent func file(for material: PenMaterial, from api: PenAPI) async throws -> URL {
        // A hash becomes a file name only when it is one: it comes from outside.
        guard let (hash, link, ending) = material.source, hash.utf8.count == 64, hash.allSatisfy(\.isHexDigit) else {
            throw PenError.unreadable
        }
        if let here = file(hash) ?? original(hash) { return here }
        let new = try await api.download(link)
        defer { try? FileManager.default.removeItem(at: new) }
        // Mapped, not read: a deck can be hundreds of megabytes.
        let found = SHA256.hash(data: try Data(contentsOf: new, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard found == hash else { throw PenError.unreadable }
        try Self.make(folder)
        return try put(new, as: "\(hash).\(ending)")
    }

    /// The pages made of the original with this hash, in its place from now on.
    func keep(_ pages: URL, for hash: String) throws -> URL {
        try Self.make(folder)
        let pdf = try put(pages, as: "\(hash).pdf")
        original(hash).map { try? FileManager.default.removeItem(at: $0) }
        return pdf
    }

    private func put(_ new: URL, as name: String) throws -> URL {
        let place = folder.appending(path: name)
        do { try FileManager.default.moveItem(at: new, to: place) } catch {
            // Another of the same file ended first, or there is no room for it.
            guard there(name) != nil else { throw error }
        }
        return place
    }

    /// Removes the files that came before `day` and are not among `hashes`. A notebook made of one
    /// has its own copy.
    func clean(keeping hashes: Set<String>, before day: Date) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where (file.pathExtension == "pdf" || CoursePages.endings.values.contains(file.pathExtension)) && !hashes.contains(file.deletingPathExtension().lastPathComponent) {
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
