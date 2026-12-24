import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// The size, the direction and the line spacing of a page, and what a new notebook begins with.
@MainActor
struct PageStyleTests {
    let store = NotebookStore(directory: tempDirectory(), now: { Date(timeIntervalSince1970: 1_800_000_000) })

    @Test(arguments: [(PaperSize.a4, false, 1086), (.a4, true, 543), (.letter, false, 994), (.letter, true, 593),
                      (.legal, false, 1265), (.legal, true, 466), (.tabloid, false, 1187), (.tabloid, true, 497),
                      (.wide, false, 1365), (.wide, true, 432)])
    func everySheetIsAsWideAsTheCanvasAndIsKnownByItsHeight(sheet: PaperSize, sideways: Bool, height: Int) throws {
        let size = sheet.points(sideways: sideways)
        #expect(size == CGSize(width: 768, height: height))
        let found = try #require(PaperSize.of(size))
        #expect(found.sheet == sheet && found.sideways == sideways)
    }

    @Test func theLinesAreAsFarApartAsARulerMeasuresOnTheSheet() {
        // From close to far, as the slider goes; the paper's own distance is one of the steps.
        let a4 = PaperSize.a4.points(sideways: false)
        for own: CGFloat in [32, 24] {
            let steps = LineSpacing.allCases.map { $0.points(own: own, on: a4) }
            #expect(steps == steps.sorted())
            #expect(steps.count == 11)
        }
        // Twenty-one centimetres of an upright A4, and twice eleven inches of a turned Letter.
        #expect(abs(LineSpacing.mm10.points(own: 32, on: a4) * 21 - 768) < 0.01)
        #expect(abs(LineSpacing.halfInch.points(own: 32, on: PaperSize.letter.points(sideways: true)) * 22 - 768) < 0.01)
        #expect(LineSpacing.regular.points(own: 32, on: PaperSize.tabloid.points(sideways: true)) == 32)
    }

    @Test func aNewPageIsLikeTheOneBeforeItAndAfterASlideItIsA4() throws {
        let style = PageStyle(paper: .grid, color: .cream, spacing: .mm15, size: .letter, sideways: true)
        let id = store.create(title: "סטטיסטיקה א", style: style).id
        let second = try #require(store.addPage(to: id))
        var pages = try #require(store.notebook(id)).pages
        #expect(pages.map(PageStyle.init(of:)) == [style, style])

        let asked = try #require(store.addPage(to: id, after: second, size: (.wide, true)))
        pages = try #require(store.notebook(id)).pages
        #expect(pages.last?.id == asked)
        #expect(pages.last?.size == CGSize(width: 768, height: 432))
        #expect(pages.last?.lineSpacing == .mm15)

        var slides = try #require(store.notebook(id))
        slides.pages[2].background = PageBackground(source: "ab12.pdf", pageIndex: 0,
                                                    slideRect: CGRect(x: 0, y: 0, width: 768, height: 432))
        store.update(slides)
        let after = try #require(store.addPage(to: id))
        #expect(store.notebook(id)?.pages.first { $0.id == after }?.size == PageGeometry.size)
    }

    @Test func aPageSavedBeforeThereWasSpacingIsRegular() throws {
        let page = Page(id: UUID(), paper: .lined, paperColor: .white)
        let old = try JSONEncoder().encode(page)
        #expect(!String(decoding: old, as: UTF8.self).contains("spacing"))
        #expect(try JSONDecoder().decode(Page.self, from: old).lineSpacing == .regular)
    }

    @Test func thePaperOfAPageIsChangedAndItsSpacingStaysUnlessChosen() throws {
        let id = store.create(title: "מאקרו", style: PageStyle(spacing: .mm5)).id
        store.setPaper(.dotted, color: .white, pages: nil, in: id)
        #expect(store.notebook(id)?.pages[0].lineSpacing == .mm5)
        let revision = try #require(store.notebook(id)?.pages[0].revision)
        store.setPaper(.dotted, color: .white, spacing: .mm15, pages: nil, in: id)
        #expect(store.notebook(id)?.pages[0].lineSpacing == .mm15)
        #expect(store.notebook(id)?.pages[0].revision == revision + 1) // its picture is made again
    }

    // MARK: A new notebook

    @Test func theNameOfANewNotebookIsMadeAsChosen() {
        let time = Date(timeIntervalSince1970: 1_800_000_000)
        let day = time.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "he")))
        var fresh = NewNotebook()
        #expect(fresh.title(at: time) == "מחברת \(day)")
        fresh.date = .before
        fresh.word = " הרצאה "
        #expect(fresh.title(at: time) == "\(day) הרצאה")
        fresh.date = .none
        #expect(fresh.title(at: time) == "הרצאה")
        fresh.time = true
        #expect(fresh.title(at: time).hasPrefix("הרצאה "))
        #expect(fresh.title(at: time).contains(":"))
        // Nothing chosen at all still gives a name.
        #expect(NewNotebook(word: "", date: .none).title(at: time) == "מחברת")
    }

    @Test func whatWasChosenForANewNotebookIsKept() throws {
        let name = "new-notebook-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(NewNotebook.saved(in: defaults) == NewNotebook())
        var fresh = NewNotebook()
        fresh.word = "הרצאה"
        fresh.page = PageStyle(paper: .grid, color: .dark, spacing: .mm5, size: .wide, sideways: true)
        fresh.save(in: defaults)
        #expect(NewNotebook.saved(in: defaults) == fresh)
        // What cannot be read is as if nothing was chosen.
        defaults.set(Data("x".utf8), forKey: "new.notebook")
        #expect(NewNotebook.saved(in: defaults) == NewNotebook())
    }
}
