import Foundation
import Testing
@testable import SederNotebook

/// The one list of the files that are a page: a file is a page's by its name alone, a copy of
/// a page is whole or is not there, and deleting for good takes every file.
@MainActor
struct PageFilesTests {
    let folder = tempDirectory()
    let fm = FileManager.default

    private func page(_ id: UUID = UUID()) -> PageFiles { PageFiles(folder: folder, page: id) }
    private func names() throws -> [String] { try fm.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).sorted() }
    private func write(_ text: String, to url: URL) throws {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    @Test func aFileIsAPagesByItsExactName() throws {
        let id = try #require(UUID(uuidString: "02DFBBAD-7CE1-42F6-932F-359491AFFF41"))
        for part in PageFiles.Part.allCases {
            let name = page(id).url(part).lastPathComponent
            #expect(name == "\(id.uuidString).\(part.rawValue)")
            let found = try #require(PageFiles.part(named: name))
            #expect(found.page == id)
            #expect(found.part == part)
        }
        #expect(page(id).url(.ink).lastPathComponent == "02DFBBAD-7CE1-42F6-932F-359491AFFF41.drawing") // where every build put the ink

        // Not a page's file: one that was set aside, a name in another case, anything else.
        for name in ["\(id.uuidString).drawing.corrupt-1796000000", "\(id.uuidString.lowercased()).drawing", "\(id.uuidString).png",
                     "\(id.uuidString)", "\(id.uuidString)-3.png", "notes.drawing", "import.json", ".drawing", ""] {
            #expect(PageFiles.part(named: name) == nil, "\(name)")
        }
    }

    @Test func aCopyTakesEveryFileAndLeavesTheOriginal() throws {
        let (original, copy, empty) = (page(), page(), page())
        for part in PageFiles.Part.allCases { try write(part.rawValue, to: original.url(part)) }

        try original.copy(to: copy)
        for part in PageFiles.Part.allCases {
            #expect(try Data(contentsOf: copy.url(part)) == Data(part.rawValue.utf8))
            #expect(try Data(contentsOf: original.url(part)) == Data(part.rawValue.utf8))
        }
        // A page that was never written on has no file, and neither has its copy.
        let before = try names()
        try empty.copy(to: page())
        #expect(try names() == before)
    }

    @Test func aCopyThatCannotBeWholeLeavesNothing() throws {
        let (original, copy) = (page(), page())
        for part in PageFiles.Part.allCases { try write(part.rawValue, to: original.url(part)) }
        // Something already sits where the last file of the copy goes.
        let last = try #require(PageFiles.Part.allCases.last)
        try write("in the way", to: copy.url(last))

        #expect(throws: (any Error).self) { try original.copy(to: copy) }
        for part in PageFiles.Part.allCases where part != last {
            #expect(!fm.fileExists(atPath: copy.url(part).path(percentEncoded: false)))
        }
        #expect(try Data(contentsOf: copy.url(last)) == Data("in the way".utf8)) // not this copy's to remove
        for part in PageFiles.Part.allCases { #expect(try Data(contentsOf: original.url(part)) == Data(part.rawValue.utf8)) }
    }

    @Test func removingTakesEveryFileOfThePageAndNoOther() throws {
        let (gone, kept) = (page(), page())
        for part in PageFiles.Part.allCases {
            try write("gone", to: gone.url(part))
            try write("kept", to: kept.url(part))
        }
        let aside = gone.url(.ink).appendingPathExtension("corrupt-1796000000")
        try write("aside", to: aside)

        try gone.remove()
        #expect(try names() == (PageFiles.Part.allCases.map { kept.url($0).lastPathComponent } + [aside.lastPathComponent]).sorted())
        try gone.remove() // nothing left to remove is not a failure
        try page().remove()
    }
}
