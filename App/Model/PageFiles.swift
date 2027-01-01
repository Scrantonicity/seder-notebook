import Foundation

/// The files that are one page. They lie side by side in the notebook's folder, each named by
/// the page's id:
///
///     <notebook>/<page>.drawing          the page's ink
///     <notebook>/<page>.elements.json    its typed text and its pictures (`PageElement`)
///     <notebook>/<page>.drawing.late, .elements.late.json
///                                        what was written while one of those did not open, until it does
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
        case inkLate = "drawing.late"
        case elementsLate = "elements.late.json"

        /// The file beside this one, for what is written on the page while this one does not open.
        var late: Part {
            switch self {
            case .ink, .inkLate: .inkLate
            case .elements, .elementsLate: .elementsLate
            }
        }

        /// The most a file weighs with nothing in it: an emptied page leaves a file of ink of 42
        /// bytes, and one of elements of 44.
        var empty: Int {
            switch self {
            case .ink, .inkLate: 128
            case .elements, .elementsLate: 64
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

/// Said when something is changed in a list whose file is there and does not open. The change is not
/// made: what is known of the list is not what it holds.
nonisolated struct ListNotOpened: LocalizedError {
    var errorDescription: String? { "הרשימה לא נפתחה כרגע. היא לא נמחקה, והאפליקציה מנסה שוב." }

    /// Why a change in a list was not saved: this, or else there is no room.
    static func reason(_ error: any Error) -> String { error is Self ? error.localizedDescription : NotebookStore.noSpace }
}

extension Data {
    /// What is in a file; nil only when there is no such file. It throws when the file is there and does
    /// not open, which says nothing of what it holds: such a file is never written over or moved. One whose
    /// bytes are no longer those the app wrote (`InkSum`) gives none of them, and so reads as no ink.
    nonisolated static func opened(at url: URL) throws -> Data? {
        let file: FileHandle
        do { file = try FileHandle(forReadingFrom: url) } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile { return nil }
        defer { try? file.close() }
        // From one open file: a save meanwhile puts another in its place, with a mark of its own.
        let data = try file.readToEnd() ?? Data()
        return InkSum.denies(data, of: file) ? Data() : data
    }

    /// What a file of the connection holds, which the platform gives again; nil only when there is no such
    /// file. One that is there and does not open is empty, so it is set aside as a damaged one, and never
    /// written over. What the student made is read with `opened(at:)`.
    nonisolated static func kept(at url: URL) -> Data? {
        if let data = try? Data(contentsOf: url) { return data }
        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? Data() : nil
    }
}
