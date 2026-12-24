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

    // MARK: What was said

    @MainActor @Test func aWordThatWasSaidIsFoundAtItsMoment() async throws {
        let store = NotebookStore(directory: tempDirectory())
        let id = store.create(title: "הרצאה").id, folder = store.folder(id)
        let audio = folder.appending(path: "audio", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: audio, withIntermediateDirectories: true)
        let sound = UUID()
        var book = RecordingBook()
        // Its first ten seconds were cut off.
        let recording = RecordingBook.Recording(title: "ההרצאה", made: .now, clips: [.init(sound: sound, from: 10, to: 60)])
        book.recordings.append(recording)
        try JSONEncoder().encode(book).write(to: audio.appending(path: "recordings.json"))
        let kept = audio.appending(path: "\(sound.uuidString).words.json")
        var words = SoundWords(language: "he-IL", upTo: 60)
        words.lines = [.init(from: 1, to: 5, text: "ביקוש שנחתך"), .init(from: 12, to: 16, text: "עקומת הביקוש"), .init(from: 20, to: 24, text: "יורדת משמאל לימין")]
        try JSONEncoder().encode(words).write(to: kept)

        let finder = Finder(cache: store.directory.appending(path: "find", directoryHint: .isDirectory))
        let notebook = try #require(store.notebook(id))
        let place = FindNotebook(notebook, in: folder)
        let hits = await finder.hits("ביקוש", in: place)
        #expect(hits.map(\.page) == [recording.id])
        #expect(hits.map(\.piece) == [.spoken(2)])
        // Over the end of a line: at the line it begins in.
        #expect(await finder.hits("הביקוש יורדת", in: place).map(\.piece) == [.spoken(2)])
        #expect(await finder.hits("לימין", in: place).map(\.piece) == [.spoken(10)])
        #expect(await finder.notebooks(with: "ביקוש", in: [place]) == [id])
        // Nothing to open while another one is made.
        #expect(await finder.hits("ביקוש", in: FindNotebook(notebook, in: folder, heard: false)).isEmpty)

        // A word that the student corrected is found as it is now.
        words.lines[1].text = "עקומת ההיצע"
        try JSONEncoder().encode(words).write(to: kept)
        try FileManager.default.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: kept.path(percentEncoded: false))
        #expect(await finder.hits("ביקוש", in: place).isEmpty)
        #expect(await finder.hits("היצע", in: place).count == 1)
    }

    // MARK: What was written by hand

    @MainActor @Test func writingIsReadOnceUntilThePageChanges() async throws {
        let store = NotebookStore(directory: tempDirectory())
        let id = store.create(title: "הרצאה").id, page = try #require(store.notebook(id)?.pages.first?.id), folder = store.folder(id)
        store.save(testInk(at: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 140)), notebook: id, page: page)
        let cache = store.directory.appending(path: "find", directoryHint: .isDirectory)
        let hand: PictureWords.Reader = { _ in PictureWords(words: [.init(string: "elasticity", frame: CGRect(x: 0, y: 0, width: 1, height: 1))]) }
        let finder = Finder(cache: cache, hand: hand)
        func now() throws -> FindNotebook { FindNotebook(try #require(store.notebook(id)), in: folder) }
        var place = try now()

        // Not under a pen that writes.
        #expect(await finder.readInk(in: place, may: { false }) == false)
        #expect(await finder.hits("elastic", in: place).isEmpty)
        #expect(await finder.readInk(in: place, may: { true }))
        #expect(await finder.readInk(in: place, may: { true }) == false)
        let hits = await finder.hits("elastic", in: place)
        #expect(hits.map(\.piece) == [.ink])
        // The mark is where the ink is.
        let live = try #require(store.notebook(id)?.pages.first)
        let mark = try #require(await finder.rects(of: hits, on: live, in: folder).first?.first)
        #expect(mark.contains(CGRect(x: 100, y: 100, width: 200, height: 40)))
        #expect(mark.width < 300)

        // The next time the app opens nothing is read again, until something is written.
        let next = Finder(cache: cache, hand: hand)
        #expect(await next.readInk(in: place, may: { true }) == false)
        #expect(await next.hits("elastic", in: place).count == 1)
        store.save(testInk(at: CGPoint(x: 100, y: 300)), notebook: id, page: page)
        place = try now()
        #expect(await next.hits("elastic", in: place).count == 1) // the words wait for the new reading
        #expect(await next.readInk(in: place, may: { true }))
    }

    @MainActor @Test func aSearchIsNarrowedToOneKindOfPlace() async throws {
        let (store, notebook, finder) = try await notebook([["demand"], ["demand"]])
        let last = notebook.pages[1].id
        store.save([PageElement(frame: CGRect(x: 10, y: 10, width: 200, height: 40), kind: .text(TextBody(string: "demand", size: 16)))], notebook: notebook.id, page: last)
        let place = FindNotebook(try #require(store.notebook(notebook.id)), in: store.folder(notebook.id))
        let find = FindSession(query: "demand", finder: finder)
        find.open()
        await find.search(in: place, from: nil, order: notebook.pages.map(\.id))
        #expect(find.kinds == [.slides, .typed])
        #expect(find.hits.count == 3)
        let jumps = find.jumps
        find.narrow(to: .typed)
        #expect(find.hits.map(\.page) == [last])
        #expect(find.kinds == [.slides, .typed]) // the way back is there
        #expect(find.jumps == jumps + 1)
        // The same place stays when all of them are back, and nobody is moved.
        find.narrow(to: nil)
        #expect(find.hits.count == 3)
        #expect(find.current?.page == last)
        #expect(find.jumps == jumps + 1)
        // A kind that a new word is not in hides nothing.
        find.narrow(to: .typed)
        find.query = "dem"
        store.save([], notebook: notebook.id, page: last)
        await find.search(in: FindNotebook(try #require(store.notebook(notebook.id)), in: store.folder(notebook.id)), from: nil, order: notebook.pages.map(\.id))
        #expect(find.kind == nil)
        #expect(find.hits.count == 2)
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
