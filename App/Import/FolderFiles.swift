import Foundation
import UniformTypeIdentifiers

/// A file found in a folder the student chose, and the folders it lies in, the outermost first.
nonisolated struct FolderFile: Equatable, Sendable {
    var url: URL
    var folders: [String]

    /// The most one folder brings in: a folder of a whole disk may be chosen by mistake.
    static let most = 500

    /// A package that looks like one file, as some apps keep their documents, is not a folder.
    static func isFolder(_ url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let about = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]) else { return false }
        return about.isDirectory == true && about.isPackage != true
    }

    /// By its ending.
    static func isOf(_ types: [UTType], _ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension).map { type in types.contains(where: type.conforms(to:)) } ?? false
    }

    /// The files of `types` in `folder` and in the folders in it, by name, a folder's own files
    /// before those further in. `left`: the other files there were, and why each stays out; the
    /// folder itself when there were none at all.
    @concurrent static func all(in folder: URL, of types: [UTType], most: Int = most) async -> (files: [FolderFile], left: [(url: URL, why: ImportError)]) {
        var files: [FolderFile] = [], left: [(url: URL, why: ImportError)] = []
        func look(in folder: URL, _ folders: [String]) {
            let inside = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])) ?? []
            var further: [URL] = []
            for url in inside.compactMap(named).sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
                // A link can lead out of the folder, or back to one it is in.
                if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true { continue }
                if isFolder(url) {
                    further.append(url)
                } else if !isOf(types, url) {
                    left.append((url, .notTaken))
                } else if files.count < most {
                    files.append(FolderFile(url: url, folders: folders))
                } else {
                    left.append((url, .tooMany))
                }
            }
            for url in further { look(in: url, folders + [name(url)]) }
        }
        look(in: folder, [name(folder)])
        if files.isEmpty, left.isEmpty { left.append((folder, .emptyFolder)) }
        // One that is still in the cloud comes down when it is asked for.
        for file in files { NSFileCoordinator().coordinate(readingItemAt: file.url, options: .withoutChanges, error: nil) { _ in } }
        return (files, left)
    }

    private static func name(_ folder: URL) -> String { folder.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The file by its own name. ".name.pdf.icloud" stands for one that has not come down yet;
    /// nil for a hidden file.
    static func named(_ url: URL) -> URL? {
        let name = url.lastPathComponent
        guard name.hasPrefix(".") else { return url }
        guard name.hasSuffix(".icloud") else { return nil }
        return url.deletingLastPathComponent().appending(path: String(name.dropFirst().dropLast(7)))
    }
}

extension NotebookStore {
    /// Puts a notebook further in than it is: in a subject for each of `folders`. A subject of that
    /// name that is already there is the one used, and folders deeper than subjects go stay together
    /// in the innermost.
    func goInside(_ folders: [String], notebook id: UUID) {
        guard !folders.isEmpty else { return }
        setSubject(place(of: folders, in: notebook(id)?.subject), notebooks: [id])
    }

    /// The innermost of those subjects, beginning from `subject`. One that is not there is made.
    func place(of folders: [String], in subject: UUID?) -> UUID? {
        var place = subject
        for name in folders where chain(to: place).count < Library.levels {
            place = (subjects.first { $0.parent == place && $0.name == name }
                ?? createSubject(name: name, colour: Library.nextColour(after: subjects), in: place)).id
        }
        return place
    }
}
