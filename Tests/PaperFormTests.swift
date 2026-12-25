import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// The rulings, forms, colours and sheets beyond the first ones, as they are stored.
@MainActor
struct PaperFormTests {
    let dir = tempDirectory()
    var store: NotebookStore { NotebookStore(directory: dir, now: { Date(timeIntervalSince1970: 1_800_000_000) }) }

    @Test func anIndexWithNewPapersIsReadByTheEarlierBuildAsTheNearestOldPaper() throws {
        let store = store
        var style = PageStyle(size: .a5)
        style.choose(.cornellGrid)
        style.choose(tint: PaperTint.navy.rawValue)
        style.narrow = true
        let id = store.create(title: "פיזיקה", style: style).id

        let page = try #require(NotebookStore(directory: dir).notebook(id)?.pages.first)
        #expect(page.style == style)
        #expect(page.named == .a5)
        #expect(page.size == PageGeometry.size)

        let old = try #require(try Build020.read(dir).notebooks.first?.pages.first)
        #expect(old.paper == .cornell)
        #expect(old.paperColor == .dark)
        #expect(old.size == PageGeometry.size)
    }

    @Test func aPageOfTheFirstFivePapersIsWrittenAsItWas() throws {
        let page = PageStyle(paper: .grid, color: .cream).page()
        let written = String(decoding: try JSONEncoder().encode(page), as: UTF8.self)
        for key in ["form", "tint", "sheet", "narrow", "waiting"] { #expect(!written.contains("\"\(key)\"")) }
    }

    @Test func aNameFromALaterBuildIsKept() throws {
        let store = store
        let id = store.create(title: "מחר").id
        var notebook = try #require(store.notebook(id))
        (notebook.pages[0].form, notebook.pages[0].tint, notebook.pages[0].sheet) = ("spiral", "gold", "b5")
        store.update(notebook)
        store.addPage(to: id)
        let page = try #require(NotebookStore(directory: dir).notebook(id)?.pages.first)
        #expect(page.form == "spiral" && page.tint == "gold" && page.sheet == "b5")
        #expect(page.known == nil && page.named == nil)
    }

    @Test(arguments: [(PaperSize.a3, false), (.a5, true), (.a6, false), (.a7, true)])
    func aSheetWithTheShapeOfAnA4IsKnownByItsName(sheet: PaperSize, sideways: Bool) {
        let page = PageStyle(size: sheet, sideways: sideways).page()
        #expect(page.size == PaperSize.a4.points(sideways: sideways))
        #expect(page.style.size == sheet && page.style.sideways == sideways)
        // Seven millimetres are seven on the sheet, whatever it is.
        let width = sheet.millimetres(sideways: sideways).width
        #expect(abs(LineSpacing.mm10.points(own: 32, on: page.size, sheet: sheet) * width / 10 - 768) < 0.01)
    }

    @Test func aColourSaysHowInkIsShownOnIt() {
        #expect(PaperTint.allCases.filter { PaperTint.base(of: $0.rawValue) == .dark } == [.navy, .denim])
        #expect(PaperTint.base(of: "#101010") == .dark)
        #expect(PaperTint.base(of: "#F0E0D0") == .white)
        #expect(PaperTint.rgb(of: "#F0E0D0") == 0xF0E0D0)
        for wrong in ["", "#12", "#12345G", "gold"] { #expect(PaperTint.rgb(of: wrong) == nil) }
        #expect(PaperTint.name(red: 1, green: 0.5, blue: 0) == "#FF8000")
    }

    @Test func aPaperChangeIsTakenBackInOneStep() throws {
        let store = store
        let id = store.create(title: "סטטיסטיקה", style: PageStyle(paper: .grid, color: .yellow, spacing: .mm5)).id
        let second = try #require(store.addPage(to: id))
        let before = try #require(store.notebook(id)).pages
        store.restyle([second], in: id, oneFamily: true) { $0.choose(.staves) }
        store.restyle([second], in: id, oneFamily: true) { $0.choose(tint: "navy") }
        var pages = try #require(store.notebook(id)).pages
        // The page not chosen keeps its ruling and takes the dark colour, so its ink is seen.
        #expect(pages.map(\.form) == [nil, "staves"])
        #expect(pages.map(\.tint) == ["navy", "navy"])
        #expect(pages.map(\.paperColor) == [.dark, .dark])

        store.offerPaperBack(to: before, in: id)
        #expect(store.lastTrashed?.message == "הנייר הוחלף")
        store.undoTrash()
        pages = try #require(store.notebook(id)).pages
        #expect(pages.map(\.style) == before.map(\.style))
        #expect(zip(pages, before).allSatisfy { $0.revision > $1.revision }) // their pictures are made again
        store.offerPaperBack(to: pages, in: id)
        #expect(store.lastTrashed == nil)
    }

    @Test func aCoverAndADiarysPageKeepWhatTheyAre() throws {
        var cover = PageStyle(form: "cover.plain", tint: "green").page()
        cover.wear(PageStyle(paper: .grid, color: .dark))
        #expect(cover.form == "cover.plain" && cover.tint == "green" && cover.paperColor == .dark)
        var day = PageStyle(form: "diary.day.2027-01-01").page()
        day.wear(PageStyle(paper: .grid, color: .cream))
        #expect(day.isDiary && day.paperColor == .cream)
        // A new page after one of them is a plain page.
        #expect(PageStyle(of: cover).form == nil && PageStyle(of: cover).tint == nil && PageStyle(of: day).form == nil)
    }

    @Test func everyFormHasANameOfItsOwn() {
        #expect(Set(PaperForm.allCases.map(\.title)).count == PaperForm.allCases.count)
    }
}

#if canImport(UIKit)
import PDFKit
import PencilKit
import UIKit

/// The same as they are drawn.
@MainActor
struct PaperDrawTests {
    private func picture(_ page: Page) throws -> Data {
        try #require(PageImage.image(page, ink: PKDrawing(), source: nil, width: 384, scale: 1).pngData())
    }

    @Test func everyFormIsDrawnAndNoTwoAreTheSame() throws {
        var seen: [Data: PaperForm] = [try picture(PageStyle(paper: .blank).page()): .college]
        for form in PaperForm.allCases {
            var style = PageStyle()
            style.choose(form)
            let data = try picture(style.page())
            #expect(seen[data] == nil, "\(form) looks as \(String(describing: seen[data]))")
            seen[data] = form
        }
    }

    @Test func aNameThisBuildDoesNotKnowShowsThePaperBesideIt() throws {
        var page = PageStyle(paper: .dotted, color: .cream).page()
        let plain = try picture(page)
        (page.form, page.tint) = ("spiral", "gold")
        #expect(try picture(page) == plain)
    }

    @Test func aTextureIsTheSameEachTimeAndFillsThePage() throws {
        for tint in PaperTint.allCases where tint.texture != nil {
            var style = PageStyle(paper: .blank)
            style.choose(tint: tint.rawValue)
            let once = try picture(style.page())
            #expect(try picture(style.page()) == once)
            style.choose(tint: String(format: "#%06X", tint.rgb))
            #expect(try picture(style.page()) != once)
        }
    }

    @Test func aNamedSheetIsPrintedInItsRealSizeAndTheOthersAsTheyWere() throws {
        let store = NotebookStore(directory: tempDirectory())
        func boxes(_ style: PageStyle, then: PaperSize? = nil) throws -> [CGSize] {
            let id = store.create(title: "דף", style: style).id
            if let then { store.addPage(to: id, size: (then, false)) }
            let made = try ExportJob([try #require(store.notebook(id))], store: store).write()
            let document = try #require(made.urls.first.flatMap(PDFDocument.init(url:)))
            return (0..<document.pageCount).compactMap { document.page(at: $0)?.bounds(for: .mediaBox).size }
        }
        #expect(try boxes(PageStyle()) == [PageGeometry.size])
        let mixed = try boxes(PageStyle(size: .a5), then: .a4)
        // 148 and 210 millimetres, in points of an inch. The page has an A4's proportions, which
        // are an A5's to within a millimetre of its height.
        #expect(abs(mixed[0].width - 419.5) < 0.2 && abs(mixed[0].height - 595.3) < 2.8)
        #expect(abs(mixed[1].width - 595.3) < 0.2)
    }

    /// The papers in one picture, to look at: SEDER_LOOK=<folder> ci/catalyst-check.sh test PaperDrawTests
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SEDER_LOOK"] != nil))
    func look() throws {
        let folder = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SEDER_LOOK"]))
        func sheet(_ name: String, _ styles: [PageStyle], across: Int, width: CGFloat) throws {
            let size = CGSize(width: width, height: width * 1086 / 768)
            let rows = (styles.count + across - 1) / across
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            let whole = CGSize(width: CGFloat(across) * (size.width + 12), height: CGFloat(rows) * (size.height + 12))
            let image = UIGraphicsImageRenderer(size: whole, format: format).image { context in
                UIColor.gray.setFill()
                context.fill(CGRect(origin: .zero, size: whole))
                for (i, style) in styles.enumerated() {
                    PageImage.image(style.page(), ink: PKDrawing(), source: nil, width: width, scale: 2)
                        .draw(at: CGPoint(x: CGFloat(i % across) * (size.width + 12), y: CGFloat(i / across) * (size.height + 12)))
                }
            }
            try image.pngData()?.write(to: folder.appending(path: "\(name).png"))
        }
        for group in PaperForm.Group.allCases {
            try sheet("forms-\(group)", group.forms.map { form in var style = PageStyle(); style.choose(form); return style }, across: 5, width: 380)
        }
        let year = Diary(year: 2027), covers = Cover.designs.enumerated().map { $1.style(Cover.colours[$0 % Cover.colours.count].name) }
        try sheet("covers", covers, across: 6, width: 220)
        func form(_ page: DiaryPage) -> PageStyle { var style = PageStyle(); style.form = page.form; return style }
        try sheet("diary", [year.page(.year, year.start), year.page(.month, Day(2027, 4, 1)), year.page(.week, Day(2027, 4, 18)), year.page(.day, Day(2027, 4, 22))].map(form),
                  across: 2, width: 620)
        try sheet("tints", PaperTint.allCases.map { tint in var style = PageStyle(); style.choose(tint: tint.rawValue); return style }, across: 7, width: 200)
        try sheet("turned", [PaperForm.week, .timetable, .habits, .mindMap].map { form in var style = PageStyle(sideways: true); style.choose(form); return style }, across: 2, width: 600)
    }
}
#endif
