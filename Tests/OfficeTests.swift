#if canImport(UIKit)
import Foundation
import PDFKit
import Testing
import UIKit
import WebKit
@testable import SederNotebook

/// Files of an office suite come in as pages, made on the device. One at a time, since a test
/// looks at what the others would leave behind.
@Suite(.serialized) final class OfficeTests {
    private static let files = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Files")
    private let temporary = FileManager.default.temporaryDirectory.appending(path: "OfficeTests-\(UUID().uuidString)")

    init() throws {
        OfficeFile.patience = .seconds(240) // these tests are of what is read, not of how fast the machine is
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: temporary) }

    /// The pages as pictures, beside the pictures of the screens, for a person to look at.
    private func keepPictures(of document: PDFDocument, as name: String) throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "screenshots")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for index in 0..<min(document.pageCount, 4) {
            let page = try #require(document.page(at: index)), size = page.bounds(for: .cropBox).size
            let picture = page.thumbnail(of: CGSize(width: 900, height: 900 * size.height / size.width), for: .cropBox)
            try picture.pngData()?.write(to: folder.appending(path: "pages-\(name)-\(index + 1).png"))
        }
    }

    private func made() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path(percentEncoded: false)).filter { $0.hasPrefix("office-") })
    }

    private func isUpright(_ page: PDFPage?) throws -> Bool {
        let size = try #require(page).bounds(for: .cropBox).size
        return abs(size.height / size.width - 842 / 595) < 0.01
    }

    @Test(arguments: [("lecture.docx", "מסמך Word", ["היצע וביקוש", "price", "סוף המסמך"], 1),
                      ("old.doc", "מסמך Word", ["תרגיל בית", "submit"], 1),
                      ("notes.rtf", "מסמך RTF", ["תרגיל בית", "submit"], 1),
                      ("grades.xlsx", "גיליון Excel", ["ציון", "קורס 40"], 1)]) // of a file with several sheets the system reads the first, and its row says so
    func aDocumentBecomesPages(_ name: String, kind: String, words: [String], atLeast: Int) async throws {
        let file = try await PickedFile.open(Self.files.appending(path: name))
        defer { file.release() }
        try keepPictures(of: file.document, as: name)
        let text = file.document.string ?? ""
        for word in words { #expect(text.contains(word), "\(text.prefix(600))") }
        #expect(file.document.pageCount >= atLeast && file.document.pageCount <= atLeast + 2, "\(file.document.pageCount) pages")
        #expect(try isUpright(file.document.page(at: 0)))
        #expect(file.details.hasPrefix(kind))
        #expect(!file.isPicture && !file.isLocked)
    }

    @Test func aPresentationIsAPageForEachSlideInItsShape() async throws {
        let file = try await PickedFile.open(Self.files.appending(path: "slides.pptx"))
        try keepPictures(of: file.document, as: "slides.pptx")
        #expect(file.document.pageCount == 3)
        for index in 0..<file.document.pageCount {
            let size = try #require(file.document.page(at: index)).bounds(for: .cropBox).size
            #expect(abs(size.width / size.height - 16.0 / 9) < 0.02, "\(size)")
        }
        #expect(file.document.page(at: 1)?.string?.contains("price") == true, "\(file.document.string ?? "")")
        #expect(file.document.page(at: 2)?.string?.contains("price") == false)
        #expect(file.name == "slides")
        file.release()
        #expect(!FileManager.default.fileExists(atPath: file.pdf.path(percentEncoded: false)))
    }

    /// How the system lays out a file of several sheets: said in the run's log, so that the others can be read too.
    @Test func theSheetsOfAFileAsTheSystemReadsThem() async throws {
        let setup = WKWebViewConfiguration()
        setup.defaultWebpagePreferences.allowsContentJavaScript = false
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 595, height: 842), configuration: setup)
        let url = Self.files.appending(path: "grades.xlsx")
        web.loadFileURL(url, allowingReadAccessTo: url)
        try await until { !web.isLoading && web.url != nil }
        let parts = "Array.from(document.querySelectorAll('a, iframe, frame, style, [id], [class]')).slice(0, 40).map(e => e.outerHTML.slice(0, 160).replace(/\\s+/g, ' ')).join('\\n')"
        let read = try await web.evaluateJavaScript(parts, in: nil, contentWorld: .defaultClient) as? String ?? ""
        for line in read.split(separator: "\n") { print("MEASURE sheets: \(line)") }
        #expect(!read.isEmpty)
    }

    /// Text under the name of a document, a document cut short, and one closed with a password,
    /// which is wrapped in the form of the old files.
    @Test func aBrokenFileIsCountedAndLeavesNothing() async throws {
        let whole = try Data(contentsOf: Self.files.appending(path: "lecture.docx"))
        let broken = ["א.docx": Data("not a document".utf8), "ב.docx": whole.prefix(600), "ג.docx": Data([0xD0, 0xCF, 0x11, 0xE0, 1, 2]), "ד.rtf": Data()]
        let before = try made()
        let copies = try broken.map { name, data in
            let url = temporary.appending(path: name)
            try data.write(to: url)
            return url
        }
        let picked = await PickedFiles.open(copies, ours: true)
        #expect(picked.files.isEmpty && picked.unread == broken.count, "\(picked.files.map { ($0.name, $0.document.string ?? "") })")
        #expect(picked.reasons.count == 1 && picked.reasons[0].hasPrefix("4 קבצים: הקובץ לא נפתח. "), "\(picked.reasons)")
        for copy in copies { #expect(!FileManager.default.fileExists(atPath: copy.path(percentEncoded: false))) }
        #expect(try made().subtracting(before).isEmpty)
    }

    /// One that takes too long says so, and an old file under a new ending is not said to be locked.
    @Test func aSlowFileAndAnOldOneUnderANewEndingSayWhatTheyAre() async throws {
        let before = try made()
        let renamed = temporary.appending(path: "ישן.docx")
        try FileManager.default.copyItem(at: Self.files.appending(path: "old.doc"), to: renamed)
        await #expect(throws: ImportError.unreadable) { try await PickedFile.open(renamed) }
        OfficeFile.patience = .zero
        defer { OfficeFile.patience = .seconds(240) }
        await #expect(throws: ImportError.tooSlow) { try await PickedFile.open(Self.files.appending(path: "lecture.docx")) }
        // One in the old form may be waiting for its password, which is what the student is told of.
        await #expect(throws: ImportError.unreadable) { try await PickedFile.open(Self.files.appending(path: "old.doc")) }
        #expect(try made().subtracting(before).isEmpty)
    }

    /// A reading that stalls is begun again, once, and the file comes in.
    @Test(arguments: ["lecture.docx", "slides.pptx"]) func aReadingThatStallsIsBegunAgain(_ name: String) async throws {
        let before = try made(), usual = OfficeFile.firstTry
        OfficeFile.firstTry = .zero // over before any file is read
        defer { OfficeFile.firstTry = usual }
        let file = try await PickedFile.open(Self.files.appending(path: name))
        #expect(file.document.pageCount > 0)
        file.release()
        #expect(try made().subtracting(before).isEmpty)
    }

    /// Of a file with more pages than are taken, the first come in, and its row says so.
    @Test func aFileOfTooManyPagesSaysThatOnlyTheFirstCameIn() async throws {
        let long = temporary.appending(path: "ארוך.rtf"), slides = Self.files.appending(path: "slides.pptx")
        // Ordinary lines, far more than two pages hold however the system lays them out.
        try Data(("{\\rtf1\\ansi " + String(repeating: "a\\par ", count: 1_000) + "}").utf8).write(to: long)
        let whole = OfficeFile.mostPages
        defer { OfficeFile.mostPages = whole }
        for url in [long, slides] {
            OfficeFile.mostPages = whole
            let all = try await PickedFile.open(url)
            #expect(all.document.pageCount > 2 && !all.details.contains("הראשונים"), "\(all.details)")
            all.release()
            OfficeFile.mostPages = 2
            let cut = try await PickedFile.open(url)
            #expect(cut.document.pageCount == 2 && cut.details.contains(" · 2 העמודים הראשונים · "), "\(cut.details)")
            cut.release()
        }
        #expect(whole == 2_000)
    }
}
#endif
