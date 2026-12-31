import CryptoKit
import Foundation
import Testing
@testable import SederNotebook

struct ConnectMaterialCacheTests {
    let cache = MaterialCache(folder: tempDirectory())
    let bytes = Data("%PDF-1.7 a deck".utf8)
    var hash: String { SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }

    private func material(_ hash: String?, at url: URL?) -> PenMaterial {
        PenMaterial(id: UUID(), course: UUID(), title: "מצגת", kind: .slides, lesson: nil, pages: 1, addedAt: .now,
                    mime: "application/pdf", bytes: bytes.count, sha256: hash, url: url, expiresAt: nil)
    }

    @Test func aFileIsDownloadedOnceAndWithoutTheToken() async throws {
        let storage = StubPlatform { [bytes] _ in .status(200, bytes) }
        let deck = material(hash, at: storage.origin.appending(path: "signed"))
        async let one = cache.file(for: deck, from: storage.api)
        async let two = cache.file(for: deck, from: storage.api) // side by side, both end well
        let came = try await [one, two, cache.file(for: deck, from: storage.api)]
        #expect(Set(came).count == 1 && came[0].lastPathComponent == "\(hash).pdf")
        #expect(try Data(contentsOf: came[0]) == bytes)
        #expect((1...2).contains(storage.asked.count) && storage.asked.allSatisfy { $0.headers["Authorization"] == nil })
        #expect(files(under: cache.folder) == ["\(hash).pdf"])
    }

    /// Cut short, changed on the way, or a sign-in page of the network.
    @Test func otherBytesThanWerePromisedAreNotKept() async throws {
        let storage = StubPlatform { _ in .status(200, Data("%PDF".utf8)) }
        await #expect(throws: PenError.unreadable) { try await cache.file(for: material(hash, at: storage.origin), from: storage.api) }
        #expect(files(under: cache.folder).isEmpty)
    }

    @Test(arguments: [nil, "", "../../library", "abc", String(repeating: "g", count: 64), String(repeating: "a", count: 63) + "/"])
    func aNameThatIsNoHashIsNotUsed(_ name: String?) async throws {
        let storage = StubPlatform { [bytes] _ in .status(200, bytes) }
        await #expect(throws: PenError.unreadable) { try await cache.file(for: material(name, at: storage.origin), from: storage.api) }
        #expect(storage.asked.isEmpty)
    }

    /// It waits under its own ending, its pages take its place, and what no lesson needs goes with the rest.
    @Test func anOriginalWaitsUntilItsPagesAreMade() async throws {
        let storage = StubPlatform { [bytes] _ in .status(200, bytes) }
        var file = material(nil, at: nil)
        file.original = .init(mime: "text/markdown", bytes: bytes.count, sha256: hash.uppercased(), url: storage.origin.appending(path: "signed"), expiresAt: nil)
        let came = try await cache.file(for: file, from: storage.api)
        #expect(came.lastPathComponent == "\(hash).md" && cache.original(hash) == came && cache.file(hash) == nil)
        #expect(try await cache.file(for: file, from: storage.api) == came && storage.asked.count == 1)
        #expect(storage.asked.allSatisfy { $0.headers["Authorization"] == nil })

        let made = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).pdf")
        try testPDF(2).write(to: made)
        let pdf = try cache.keep(made, for: hash)
        #expect(files(under: cache.folder) == ["\(hash).pdf"] && cache.file(hash) == pdf && cache.original(hash) == nil)
        #expect(!FileManager.default.fileExists(atPath: made.path(percentEncoded: false)))
        #expect(try await cache.file(for: file, from: storage.api) == pdf && storage.asked.count == 1)

        for name in ["a.docx", "b.jpg", "c.pdf", "answers.json"] { try bytes.write(to: cache.folder.appending(path: name)) }
        cache.clean(keeping: ["b"], before: .now + 60)
        #expect(files(under: cache.folder) == ["answers.json", "b.jpg"])
    }

    @Test func aFileWithNoPDFIsNotAsked() async throws {
        let storage = StubPlatform()
        await #expect(throws: PenError.unreadable) { try await cache.file(for: material(nil, at: nil), from: storage.api) }
        #expect(storage.asked.isEmpty)
    }
}
