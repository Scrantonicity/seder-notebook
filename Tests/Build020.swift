import Foundation
@testable import SederNotebook

/// The index as build 0.2.0 reads and writes it: the records of that build, field for field,
/// kept here so that what a later build writes is checked against them. That build decodes
/// with these shapes, ignores a key it does not know, and writes back only what is here.
/// It knows no file of a page but `<page>.drawing`.
enum Build020 {
    struct Index: Codable {
        var schemaVersion = 2
        var notebooks: [Notebook]
    }

    struct Notebook: Codable, Equatable {
        let id: UUID
        var title: String
        var created: Date
        var modified: Date
        var pages: [Page]
        var deletedAt: Date?
        var isSample = false
        var lastPage: UUID?
    }

    struct Page: Codable, Equatable {
        let id: UUID
        var size = PageGeometry.size
        var paper: Paper
        var paperColor: PaperColor
        var background: PageBackground?
        var deletedAt: Date?
        var revision = 0
    }

    private static func indexURL(_ directory: URL) -> URL { directory.appending(path: "notebooks.json") }

    /// The index in `directory` as that build reads it. It takes only schema 2.
    static func read(_ directory: URL) throws -> Index {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let index = try decoder.decode(Index.self, from: Data(contentsOf: indexURL(directory)))
        guard index.schemaVersion == 2 else { throw CocoaError(.fileReadCorruptFile) }
        return index
    }

    /// What any change made in that build does to the index: read, and written back whole.
    static func rewrite(_ directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(try read(directory)).write(to: indexURL(directory), options: .atomic)
    }
}
