import Foundation
import Testing
@testable import SederNotebook

/// A thing the app keeps in a file of its own: what is not known is never taken for nothing.
struct KeptFileTests {
    private let folder = tempDirectory()
    private var url: URL { folder.appending(path: "list.json") }
    private var aside: URL { folder.appending(path: "list.json.corrupt-1000") }
    private var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []).sorted() }

    private func file(every: Duration = .seconds(60), mend: @escaping ([String]) throws -> [String] = { $0 }) -> KeptFile<[String]> {
        KeptFile(url, empty: [], now: { Date(timeIntervalSince1970: 1000) }, every: every, mend: mend)
    }

    private func put(_ text: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func text(_ url: URL) -> String? { (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) } }

    /// None, read, unopened, damaged: only the first says that nothing was there.
    @Test func theFourAnswersAreToldApart() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let none = file()
        try none.change { _ in }
        #expect(none.found == .none && names.isEmpty)
        try put(#"["א"]"#)
        let read = file { $0 + ["ב"] }
        #expect(read.found == .read && read.value == ["א", "ב"])

        try doesNotOpen(url)
        let unopened = file()
        #expect(unopened.found == .unopened && unopened.value.isEmpty)
        let lines = Troubles.shared.lines
        #expect(lines.last?.kind == "listUnopened")
        try unopened.change { _ in }
        #expect(names == ["list.json"] && Troubles.shared.lines == lines, "nothing to write moves nothing, and it is told once")

        try opensAgain(url)
        let unknown = file { if $0.isEmpty { ["ג"] } else { throw CocoaError(.fileReadCorruptFile) } }
        #expect(unknown.found == .damaged && unknown.value == ["ג"] && names == ["list.json.corrupt-1000"])
    }

    @Test func aChangeIsMadeInWhatTheFileHoldsWhenItOpensLate() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try put(#"["א"]"#)
        try doesNotOpen(url)
        let file = file()
        var told: [[String]] = []
        file.opened = { [unowned file] in told.append(file.value) }
        try opensAgain(url)
        try file.change { $0.append("ב") }
        #expect(text(url) == #"["א","ב"]"# && names == ["list.json"])
        #expect(told == [["א", "ב"]], "once, and after the change")
    }

    @Test func itOpensByItself() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try put(#"["א"]"#)
        try doesNotOpen(url)
        let file = file(every: .milliseconds(10))
        var told = 0
        file.opened = { told += 1 }
        try opensAgain(url)
        try await until { told > 0 }
        #expect(file.value == ["א"] && file.found == .read)
    }

    /// Moved aside when there is something to write, and left as it is when it cannot be moved.
    @Test(arguments: [true, false]) func whatIsNotKnownIsNotWrittenOver(isDamaged: Bool) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let was = isDamaged ? "{" : #"["א"]"#
        try put(was)
        if !isDamaged { try doesNotOpen(url) }
        try Data().write(to: aside) // the name it would be moved to is taken
        let file = file()
        #expect(throws: CocoaError.self) { try file.change { $0.append("ב") } }
        #expect(file.value.isEmpty && names == ["list.json", "list.json.corrupt-1000"])

        try FileManager.default.removeItem(at: aside)
        try file.change { $0.append("ב") }
        try opensAgain(aside)
        #expect(text(url) == #"["ב"]"# && text(aside) == was && file.found == .read)
    }

    /// The value is as it was, or holds the change until the next one writes it.
    @Test func aWriteThatFailsIsTold() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try put(#"["א"]"#)
        try doesNotOpen(url)
        let file = file()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path(percentEncoded: false))
        #expect(throws: CocoaError.self) { try file.change { $0.append("ב") } }
        #expect(file.value.isEmpty)
        #expect(throws: CocoaError.self) { try file.change(keeping: true) { $0.append("ב") } }
        #expect(file.value == ["ב"] && names == ["list.json"])

        try opensAgain(folder)
        try opensAgain(url)
        try file.change { _ in }
        #expect(text(url) == #"["ב"]"# && text(aside) == #"["א"]"#, "what was changed stands, also when the file opens after it")
    }

    @Test func clearingRemovesOnlyWhatWasRead() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try file().clear()
        try put(#"["א"]"#)
        let read = file()
        try read.clear()
        #expect(read.value.isEmpty && read.found == .none && names.isEmpty)
        try put(#"["א"]"#)
        try doesNotOpen(url)
        try file().clear()
        #expect(names == ["list.json.corrupt-1000"])
    }

    @Test func aChangeMayLookAtTheListItIsIn() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = file()
        try file.change { $0.append("א") }
        try file.change { $0 += file.value }
        #expect(file.value == ["א", "א"])
    }
}
