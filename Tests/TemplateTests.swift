import CoreGraphics
import Foundation
import PDFKit
import Testing
@testable import SederNotebook

/// The student's own templates, and a background copied from page to page.
@MainActor
struct TemplateTests {
    let dir = tempDirectory()
    var store: NotebookStore { NotebookStore(directory: dir, now: { Date(timeIntervalSince1970: 1_800_000_000) }) }

    /// A PDF whose pages are of `size` points.
    private func pdf(_ size: CGSize, pages: Int = 1, words: String = "א") throws -> PDFDocument {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        let consumer = try #require(CGDataConsumer(data: data))
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        for i in 0..<pages {
            context.beginPDFPage(nil)
            context.fill(CGRect(x: 10, y: 10, width: 20 + i * 10 + words.count, height: 20))
            context.endPDFPage()
        }
        context.closePDF()
        return try #require(PDFDocument(data: data as Data))
    }

    private func style(_ own: OwnTemplate) -> PageStyle {
        var style = PageStyle()
        style.choose(.own(own))
        return style
    }

    @Test func aTemplateKeepsOnlyTheFirstPageAndIsThereNextTime() throws {
        let made = try store.templates.add(pdf(CGSize(width: 400, height: 400), pages: 3), title: "  דף מעבדה ")
        #expect(made.title == "דף מעבדה")
        let shelf = store.templates
        #expect(shelf.own.map(\.id) == [made.id])
        #expect(PDFDocument(url: shelf.file(made.id))?.pageCount == 1)

        try shelf.rename(made.id, to: "מעבדה")
        #expect(store.templates.own.first?.title == "מעבדה")
        #expect(shelf.search("מעבדה").map(\.title).contains("מעבדה"))
        try shelf.remove(made.id)
        #expect(store.templates.own.isEmpty)
    }

    @Test func aListThatCannotBeReadLosesNoTemplate() throws {
        let made = try store.templates.add(pdf(CGSize(width: 400, height: 600)), title: "דוח")
        let list = dir.appending(path: "templates/templates.json")
        try Data("{".utf8).write(to: list)
        #expect(store.templates.own.map(\.id) == [made.id])
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.appending(path: "templates").path(percentEncoded: false))
        #expect(names.contains { $0.hasPrefix("templates.json.corrupt-") })
        // The folder is no lost notebook.
        #expect(store.notebooks.isEmpty)
    }

    /// The store asks for the list again by itself.
    @Test func aListThatDoesNotOpenIsLeftAsItIsAndComesBack() async throws {
        let made = try store.templates.add(pdf(CGSize(width: 400, height: 600)), title: "דוח", color: .white)
        let list = dir.appending(path: "templates/templates.json"), held = try Data(contentsOf: list)
        try doesNotOpen(list)
        let store = NotebookStore(directory: dir, retryEvery: .milliseconds(20)), shelf = store.templates
        #expect(shelf.own.map(\.id) == [made.id] && shelf.own.first?.title != "דוח")
        #expect(throws: ListNotOpened.self) { try shelf.rename(made.id, to: "אחר") }
        #expect(throws: ListNotOpened.self) { try shelf.remove(made.id) }
        try opensAgain(list)
        try await until { shelf.own.first?.title == "דוח" }
        #expect(try Data(contentsOf: list) == held)
        #expect(FileManager.default.fileExists(atPath: shelf.file(made.id).path(percentEncoded: false)))
    }

    @Test func aPageKeepsItsTemplateAfterTheTemplateIsDeleted() throws {
        let store = store
        let made = try store.templates.add(pdf(CGSize(width: 400, height: 400)), title: "ריבוע")
        let id = store.create(title: "כימיה", style: style(made)).id
        try store.templates.remove(made.id)

        let page = try #require(NotebookStore(directory: dir).notebook(id)?.pages.first)
        #expect(page.isOwn && page.size == CGSize(width: 768, height: 768))
        let shown = try #require(page.background)
        #expect(shown.slideRect == CGRect(x: 0, y: 0, width: 768, height: 768))
        #expect(PDFDocument(url: store.sourceURL(notebook: id, source: shown.source))?.pageCount == 1)
        // The next page is one more of it, and a new notebook is not begun with what is gone.
        let next = try #require(store.addPage(to: id))
        #expect(store.notebook(id)?.pages.first { $0.id == next }?.background == shown)
        #expect(Library.lastPaper(store.notebooks, shelf: store.templates) == PageStyle())
        // An earlier build shows the page as it shows any page of a file.
        #expect(try Build020.read(dir).notebooks.first?.pages.first?.background != nil)
    }

    @Test func aPageThatIsThereShowsATemplateWholeAndKeepsItsSize() throws {
        let store = store
        let made = try store.templates.add(pdf(CGSize(width: 800, height: 400)), title: "רוחב")
        let id = store.create(title: "גאומטריה").id
        let before = try #require(store.notebook(id)).pages
        store.restyle(nil, in: id, oneFamily: true) { $0.choose(.own(made)) }
        var page = try #require(store.notebook(id)?.pages.first)
        #expect(page.size == before[0].size)
        #expect(page.background?.slideRect == CGRect(x: 0, y: (page.size.height - 384) / 2, width: 768, height: 384))
        // Another paper takes its place, and one step brings all of it back.
        store.restyle(nil, in: id, oneFamily: true) { $0.choose(.grid) }
        page = try #require(store.notebook(id)?.pages.first)
        #expect(page.background == nil && page.form == nil && page.paper == .grid)
        store.offerPaperBack(to: before, in: id)
        store.undoTrash()
        #expect(store.notebook(id)?.pages.first?.style == before[0].style)
    }

    @Test func aPageOfAFileNeverLosesItToATemplate() throws {
        let store = store
        let made = try store.templates.add(pdf(CGSize(width: 400, height: 400)), title: "ריבוע")
        let id = store.create(title: "הרצאה").id
        var notebook = try #require(store.notebook(id))
        let slide = PageBackground(source: "slides.pdf", pageIndex: 4, slideRect: CGRect(x: 0, y: 0, width: 768, height: 432))
        notebook.pages[0].background = slide
        store.update(notebook)
        store.restyle(nil, in: id, oneFamily: true) { $0.choose(.own(made)) }
        #expect(store.notebook(id)?.pages.first?.background == slide)
        #expect(store.notebook(id)?.pages.first?.isOwn == false)
    }

    @Test func aTemplateThatCannotBeReadChangesNothing() throws {
        let store = store
        let id = store.create(title: "אלגברה").id
        let before = store.notebook(id)
        store.restyle(nil, in: id, oneFamily: true) { ($0.paper, $0.form) = (.blank, Page.own + "gone") }
        #expect(store.notebook(id) == before)
        #expect(store.lastError != nil)
    }

    @Test func markedAndLastUsedAreKept() throws {
        let name = "templates-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let shelf = TemplateShelf(directory: dir, defaults: defaults)
        shelf.star(true, "grid")
        shelf.star(true, "staves")
        shelf.star(false, "grid")
        for one in PaperForm.allCases.prefix(10) { shelf.used(one.rawValue) }
        shelf.used("lined")
        let again = TemplateShelf(directory: dir, defaults: defaults)
        #expect(again.stars == ["staves"])
        #expect(again.recent.count == TemplateShelf.kept && again.recent.first == "lined")
        #expect(again.template("staves") == .form(.staves) && again.template("lined") == .paper(.lined) && again.template("spiral") == nil)
    }

    // MARK: A background alone

    @Test func aBackgroundGoesToAPageOfAnotherNotebookAndBack() throws {
        let store = store
        let made = try store.templates.add(pdf(CGSize(width: 400, height: 800)), title: "ארוך")
        let from = store.create(title: "מקור", style: style(made)).id
        let to = store.create(title: "יעד", style: PageStyle(paper: .grid)).id
        let page = try #require(store.notebook(to)?.pages.first)
        store.copyLook(of: try #require(store.notebook(from)?.pages.first?.id), in: from)
        store.pasteLook(on: [page.id], in: to)

        let pasted = try #require(store.notebook(to)?.pages.first)
        let shown = try #require(pasted.background)
        #expect(pasted.size == page.size)
        #expect(shown.slideRect.maxY <= page.size.height && shown.slideRect.width < 768)
        #expect(PDFDocument(url: store.sourceURL(notebook: to, source: shown.source)) != nil)
        store.undoTrash()
        #expect(store.notebook(to)?.pages.first?.style == page.style)
        #expect(store.notebook(to)?.pages.first?.background == nil)
    }

    @Test func aLightBackgroundOnADarkNotebookStaysDark() throws {
        let store = store
        let from = store.create(title: "בהיר", style: PageStyle(paper: .dotted, color: .cream)).id
        let to = store.create(title: "כהה", style: PageStyle(color: .dark)).id
        store.copyLook(of: try #require(store.notebook(from)?.pages.first?.id), in: from)
        store.pasteLook(on: try #require(store.notebook(to)).pages.map(\.id), in: to)
        let page = try #require(store.notebook(to)?.pages.first)
        #expect(page.paper == .dotted && page.paperColor == .dark)
    }
}
