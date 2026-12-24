import Foundation

/// The files that are one page. They lie side by side in the notebook's folder, each named by
/// the page's id:
///
///     <notebook>/<page>.drawing          the page's ink
///     <notebook>/<page>.elements.json    its typed text and its pictures (`PageElement`)
///
/// This is the one list of them. What is done to a page as a whole is done to every file
/// listed here: a copy of the page copies them all, deleting it for good removes them all, and
/// a notebook that the index lost is found by any of them. The trash moves no file: a page in
/// the trash keeps them where they are, and a restore finds them there. A new kind of content
/// is a new case of `Part`, and travels with its page from then on.
///
/// A plain value with no actor of its own: pages are also read off the main actor.
nonisolated struct PageFiles: Sendable {
    /// One file of a page. The raw value is what follows the page's id in the file's name.
    enum Part: String, CaseIterable, Sendable {
        case ink = "drawing"
        case elements = "elements.json"

        /// The most a file weighs with nothing in it: an emptied page leaves a file of ink of 42
        /// bytes, and one of elements of 44.
        var empty: Int {
            switch self {
            case .ink: 128
            case .elements: 64
            }
        }
    }

    /// The notebook's folder.
    let folder: URL
    let page: UUID

    func url(_ part: Part) -> URL {
        folder.appending(path: "\(page.uuidString).\(part.rawValue)")
    }

    /// The page and the part that a file in a notebook's folder is, when its name is exactly
    /// one this type gives. A file that was set aside (`….corrupt-<time>`) is none.
    static func part(named name: String) -> (page: UUID, part: Part)? {
        let id = String(name.prefix(36))
        guard let page = UUID(uuidString: id), page.uuidString == id,
              let part = Part(rawValue: String(name.dropFirst(37))), name == "\(id).\(part.rawValue)" else { return nil }
        return (page, part)
    }

    /// Copies every file the page has to `copy`, a page that has none yet. A copy is whole or
    /// is not there: when one file cannot be copied, those already copied are removed again.
    func copy(to copy: PageFiles) throws {
        let fm = FileManager.default
        var made: [URL] = []
        do {
            for part in Part.allCases where fm.fileExists(atPath: url(part).path(percentEncoded: false)) {
                try fm.copyItem(at: url(part), to: copy.url(part))
                made.append(copy.url(part))
            }
        } catch {
            for url in made { try? fm.removeItem(at: url) }
            throw error
        }
    }

    /// Removes every file the page has. Only for a page that is deleted for good.
    func remove() throws {
        let fm = FileManager.default
        for part in Part.allCases where fm.fileExists(atPath: url(part).path(percentEncoded: false)) {
            try fm.removeItem(at: url(part))
        }
    }
}

nonisolated extension FileManager {
    /// The bytes of a file, nil when there is no such file. One that is there and does not open throws:
    /// what it holds is not known, and nobody may take it for nothing.
    func data(at url: URL) throws -> Data? {
        do { return try Data(contentsOf: url) } catch CocoaError.fileReadNoSuchFile { return nil }
    }

    /// The names in a folder, none when there is no such folder. One that does not say them throws.
    func names(in folder: URL) throws -> [String] {
        do { return try contentsOfDirectory(atPath: folder.path(percentEncoded: false)) } catch CocoaError.fileReadNoSuchFile { return [] }
    }
}
