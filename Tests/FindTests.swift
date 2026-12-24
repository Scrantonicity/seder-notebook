#if canImport(UIKit)
import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import SederNotebook

/// The search in the pages: what is found, where it is, and what is kept between two searches.
struct FindTests {
    /// A PDF with these lines on its pages, one page for each list.
    @MainActor private func pdf(_ pages: [[String]], in folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "slides-\(UUID().uuidString).pdf")
        try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 960, height: 540)).writePDF(to: url) { context in
            for lines in pages {
                context.beginPage()
                for (i, line) in lines.enumerated() {
                    (line as NSString).draw(at: CGPoint(x: 100, y: 60 + CGFloat(i) * 60),
                                            withAttributes: [.font: UIFont.systemFont(ofSize: 30)])
                }
            }
        }
        return url
    }

    @MainActor private func notebook(_ pages: [[String]], margin: Margin = .none) async throws -> (NotebookStore, Notebook, Finder) {
        let root = tempDirectory()
        let store = NotebookStore(directory: root)
        let job = try store.importPDF(at: try pdf(pages, in: root.appending(path: "in")),
                                      options: ImportOptions(title: "מצגת", margin: margin, blankAfterEach: false))
        await job.task?.value
        let notebook = try #require(store.notebook(job.notebookID))
        return (store, notebook, Finder(cache: root.appending(path: "find", directoryHint: .isDirectory)))
    }

    // MARK: The words

    @Test func aWordIsFoundWhereItIsWritten() {
        func found(_ word: String, in text: String) -> [String] {
            FoldedText(text).ranges(of: FoldedText(word)).map {
                (text as NSString).substring(with: (text as NSString).rangeOfComposedCharacterSequences(for: $0))
            }
        }
        #expect(found("שלום", in: "אמר שָׁלוֹם והלך") == ["שָׁלוֹם"])
        #expect(found("מחיר", in: "המחיר והמחירים") == ["מחיר", "מחיר"]) // a part of a word
        #expect(found("ים", in: "ימים") == ["ימ", "ים"]) // a final letter is its letter
        #expect(found("Demand", in: "the DEMAND curve") == ["DEMAND"])
        #expect(found("היצע וביקוש", in: "היצע\nוביקוש") == ["היצע\nוביקוש"]) // over the end of a line
        #expect(found("תשפד", in: "שנת תשפ\"ד") == ["תשפ\"ד"])
        #expect(found("aa", in: "aaaa") == ["aa", "aa"]) // none over another
        #expect(found("", in: "אבג").isEmpty)
        #expect(found("...", in: "a...b").isEmpty)
    }

    @Test func theSearchGoesOnFromThePageOnScreen() {
        let pages = (0..<4).map { _ in UUID() }
        let hits = [0, 0, 2].map { FindHit(page: pages[$0], piece: .slide, range: NSRange(location: 0, length: 1)) }
        #expect(FindSession.first(in: hits, from: pages[1], order: pages) == 2)
        #expect(FindSession.first(in: hits, from: pages[3], order: pages) == 0) // around, at the beginning
        #expect(FindSession.first(in: hits, from: pages[0], order: pages) == 0)
        #expect(FindSession.first(in: hits, from: nil, order: pages) == 0)
    }

    // MARK: The pages

    @MainActor @Test func aWordOfASlideAndATypedWordAreFoundInTheOrderOfThePages() async throws {
        let (store, notebook, finder) = try await notebook([["demand and supply"], ["nothing"], ["a new demand", "demand"]])
        let typed = PageElement(frame: CGRect(x: 40, y: 300, width: 300, height: 60), kind: .text(TextBody(string: "my demand")))
        store.save([typed], notebook: notebook.id, page: notebook.pages[1].id)
        let place = FindNotebook(try #require(store.notebook(notebook.id)), in: store.folder(notebook.id))
        let hits = await finder.hits("demand", in: place)
        #expect(hits.map(\.page) == [0, 1, 2, 2].map { notebook.pages[$0].id })
        #expect(hits.map(\.piece) == [.slide, .text(typed.id), .slide, .slide])
        #expect(await finder.notebooks(with: "supply", in: [place]) == [notebook.id])
        #expect(await finder.notebooks(with: "elsewhere", in: [place]).isEmpty)

        // A page in the trash is not searched, and one put back is.
        store.trashPages([notebook.pages[2].id], in: notebook.id)
        let less = FindNotebook(try #require(store.notebook(notebook.id)), in: store.folder(notebook.id))
        #expect(await finder.hits("demand", in: less).count == 2)
    }

    /// Letters in a figure are found, and marked in its middle, where they stand.
    @MainActor @Test func aWordInAFigureIsFoundWhereItStands() async throws {
        let (store, notebook, finder) = try await notebook([["nothing"]])
        var body = ShapeBody(form: .rectangle), text = TextBody(string: "demand")
        text.alignment = .middle
        body.text = text
        let figure = PageElement(frame: CGRect(x: 100, y: 200, width: 300, height: 200), kind: .shape(body))
        let page = notebook.pages[0]
        store.save([figure], notebook: notebook.id, page: page.id)
        let place = FindNotebook(try #require(store.notebook(notebook.id)), in: store.folder(notebook.id))
        let hits = await finder.hits("demand", in: place)
        #expect(hits.map(\.piece) == [.text(figure.id)])
        let rect = try #require(await finder.rects(of: hits, on: page, in: place.folder).first?.first)
        #expect(abs(rect.midX - 250) < 3 && abs(rect.midY - 300) < 3 && rect.width < 200)
    }

    @MainActor @Test func theMarkLiesOnTheWord() async throws {
        let (store, notebook, finder) = try await notebook([["one two demand", "two"]], margin: .side)
        let page = notebook.pages[0]
        let place = FindNotebook(notebook, in: store.folder(notebook.id))
        let hits = await finder.hits("two", in: place)
        #expect(hits.count == 2)
        let rects = await finder.rects(of: hits, on: page, in: place.folder)
        let slide = try #require(page.background?.slideRect)
        let scale = slide.width / 960
        let first = try #require(rects.first?.first), second = try #require(rects.last?.first)
        // The first line was drawn 60 from the slide's top, 100 from its left, 30 high.
        #expect(slide.contains(first) && slide.contains(second))
        #expect(abs(first.midY - (slide.minY + 78 * scale)) < 10 * scale)
        #expect(abs(second.midY - (slide.minY + 138 * scale)) < 10 * scale)
        #expect(first.minX > slide.minX + 140 * scale) // "one" is before it
        #expect(abs(second.minX - (slide.minX + 100 * scale)) < 6 * scale)

        // Turned a quarter, the word is where the slide's own turn puts it.
        var turned = page
        turned.background?.turn = 1
        turned.background?.slideRect = CGRect(x: 0, y: 0, width: 540, height: 960)
        let there = try #require(await finder.rects(of: hits, on: turned, in: place.folder).first?.first)
        #expect(abs(there.midX - (540 - 78)) < 10) // the slide's top is at the right
        #expect(there.height > there.width)
    }

    @MainActor @Test func theTextOfAPDFIsKeptAndIsReadAgainWhenItIsGone() async throws {
        let (store, notebook, finder) = try await notebook([["demand"]])
        let place = FindNotebook(notebook, in: store.folder(notebook.id))
        await finder.prepare(place)
        let source = try #require(notebook.pages[0].background?.source)
        let cache = store.directory.appending(path: "find", directoryHint: .isDirectory)
        let file = cache.appending(path: source + ".json")
        #expect(FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
        try FileManager.default.removeItem(at: file)
        let another = Finder(cache: cache)
        #expect(await another.hits("demand", in: place).count == 1)
        #expect(FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
    }

    /// Three hundred pages of text: the first search, with the PDF read, and the ones after it.
    @MainActor @Test func aWordInThreeHundredPagesIsFoundAtOnce() async throws {
        let line = "the price at which the quantity demanded equals the quantity supplied"
        let (store, notebook, finder) = try await notebook((0..<300).map { page in
            // The needle is one word of the last page.
            (0..<8).map { "\(page == 299 && $0 == 0 ? line.replacingOccurrences(of: "price", with: "needle") : line) \(page) \($0)" }
        })
        let place = FindNotebook(notebook, in: store.folder(notebook.id))
        let clock = ContinuousClock()
        let reading = await clock.measure { await finder.prepare(place) }
        var hits: [FindHit] = []
        let rare = await clock.measure { hits = await finder.hits("needle", in: place) }
        let common = await clock.measure { hits += await finder.hits("quantity", in: place) }
        print("find: 300 pages read in \(reading), a rare word in \(rare), a word 4800 times in \(common)")
        #expect(hits.count == 1 + 300 * 16)
        #expect(rare < .milliseconds(100) * pace)
        #expect(common < .milliseconds(300) * pace)
    }
}
#endif
