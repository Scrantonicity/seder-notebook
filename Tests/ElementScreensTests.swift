#if canImport(UIKit)
import PencilKit
import SwiftUI
import Testing
import UIKit
@testable import SederNotebook

/// The bars over a page, at the widths an iPad gives them: every key is there, large enough, and
/// inside the page. With `SEDER_LOOKS` set each is left as a picture to be looked at.
@MainActor
struct ElementScreensTests {
    static let widths: [CGFloat] = [590, 820, 1180]

    /// `view` as it is on a screen, without one: the window it is in is never shown.
    private func host(_ view: some View, _ size: CGSize, dark: Bool = false, large: Bool = false) async throws -> UIView {
        let controller = UIHostingController(rootView: view
            .environment(\.layoutDirection, .rightToLeft)
            .environment(\.locale, Locale(identifier: "he"))
            .dynamicTypeSize(large ? .accessibility2 : .large))
        controller.overrideUserInterfaceStyle = dark ? .dark : .light
        if large { controller.traitOverrides.preferredContentSizeCategory = .accessibilityLarge }
        controller.view.frame = CGRect(origin: .zero, size: size)
        controller.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(60))
        controller.view.layoutIfNeeded()
        holder.controllers.append(controller)
        return controller.view
    }
    private final class Holder { var controllers: [UIViewController] = [] }
    private let holder = Holder()

    private func look(_ view: UIView, _ name: String) {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        leave(UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { view.layer.render(in: $0.cgContext) }, as: name)
    }

    @Test func theBarsAtEachWidth() async throws {
        let objects = PageObjects()
        var body = TextBody(string: "ממוצע", size: 22)
        body.rightToLeft = true
        objects.chosen = PageElement(frame: CGRect(x: 0, y: 0, width: 100, height: 40), kind: .text(body))
        objects.doing = .typing
        objects.caret = PageObjects.Caret(bold: true, underlined: false, list: .bullets)
        for width in Self.widths {
            for (dark, large) in [(false, false), (true, false), (false, true)] {
                let name = "\(Int(width))\(dark ? "-dark" : "")\(large ? "-large" : "")"
                let ground = Color.desk
                look(try await host(VStack(spacing: 20) {
                    TextBar(objects: objects)
                    TextBar(objects: objects, choosingColour: true)
                    ModeBar(objects: objects)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).background(ground), CGSize(width: width, height: 280), dark: dark, large: large), "bars-" + name)
            }
        }
    }

    /// Every key of the bar is on the screen of the smallest iPad held upright, with none to scroll to.
    @Test func theKeysOfTheTextBarFitAnIPadHeldUpright() {
        let objects = PageObjects(), text = TextBody(string: "ממוצע", size: 22)
        let bar = TextBar(objects: objects), much = CGSize(width: 10_000, height: 200)
        let short = UIHostingController(rootView: bar.keys(text, short: true)).sizeThatFits(in: much).width
        #expect(short <= 744 - 2 * TextBar.margin)
        // And lying down there is room for all of them.
        #expect(UIHostingController(rootView: bar.keys(text)).sizeThatFits(in: much).width <= 1024 - 2 * TextBar.margin)
    }

    @Test func theKeysOfAChosenThing() async throws {
        let objects = PageObjects()
        objects.doing = .chosen
        objects.rises = true
        let text = PageElement(frame: CGRect(x: 0, y: 0, width: 100, height: 40), kind: .text(TextBody(string: "ממוצע")))
        let picture = PageElement(frame: CGRect(x: 0, y: 0, width: 100, height: 40), kind: .picture(PictureBody(file: "a.png")))
        var locked = picture
        locked.locked = true
        for (name, element, doing) in [("text", text, PageObjects.Doing.chosen), ("picture", picture, .chosen), ("locked", locked, .chosen), ("crop", picture, .cropping)] {
            objects.chosen = element
            objects.doing = doing
            let keys = ElementAction.keys(for: element, cropping: doing == .cropping)
            for (room, dark, large) in [(CGFloat(800), false, false), (430, false, false), (800, true, false), (800, false, true)] {
                let traits = UITraitCollection(preferredContentSizeCategory: large ? .accessibilityLarge : .large)
                let size = ElementBar.size(keys, room: room, traits: traits)
                #expect(size.width <= room && size.height >= Size.control)
                look(try await host(ElementBar(objects: objects), size, dark: dark, large: large), "keys-\(name)-\(Int(room))\(dark ? "-dark" : "")\(large ? "-large" : "")")
            }
        }
    }

    /// The sample page of figures: its lines lie where they hold, and it is drawn with its strips
    /// covering and open.
    @Test func theSamplePageOfFigures() throws {
        let store = NotebookStore(directory: tempDirectory())
        let notebook = try #require(Launch.seedFigures(store))
        #expect(Launch.seedFigures(store) == notebook) // once
        let page = try #require(store.notebook(notebook)?.livePages.first)
        let source = store.elements(notebook: notebook, page: page.id)
        #expect(source.count == 11)
        #expect(PageElements.followed(source) == source)
        for screen in ["figures-chosen", "figures-line", "figures-tape"] { #expect(Launch.thing(screen, among: source) != nil) }
        for open in [false, true] {
            leave(PageImage.image(page, ink: store.drawing(notebook: notebook, page: page.id), source: nil, elements: PageElements.opened(source, open),
                                  media: store.mediaFolder(notebook), width: 768, scale: 1.5), as: open ? "figures-open" : "figures-page")
        }
    }

    /// The bar's order in the settings, with a tool hidden.
    @Test func theOrderOfTheBar() async throws {
        let defaults = try #require(UserDefaults(suiteName: "order.\(UUID().uuidString)"))
        let tools = ToolState(defaults: defaults)
        tools.setBar(ToolState.ownBar.filter { $0.kind != .pencil })
        #expect(tools.folded.contains(ToolSlot(.pencil)))
        for (dark, large) in [(false, false), (true, false), (false, true)] {
            look(try await host(ToolOrderSheet(tools: tools), CGSize(width: 480, height: 820), dark: dark, large: large), "order\(dark ? "-dark" : "")\(large ? "-large" : "")")
        }
    }

    /// The whole notebook, with each thing of the sample page as the screenshots show it.
    @Test func theNotebookWithThingsOnItsPage() async throws {
        let store = NotebookStore(directory: tempDirectory())
        let notebook = try #require(Launch.seedThings(store))
        let page = try #require(store.notebook(notebook)?.livePages.first)
        #expect(Launch.seedThings(store) == notebook) // once
        let source = store.elements(notebook: notebook, page: page.id)
        #expect(source.count == 4)
        leave(PageImage.image(page, ink: store.drawing(notebook: notebook, page: page.id), source: nil, elements: source,
                              media: store.mediaFolder(notebook), width: 768, scale: 1.5), as: "things-page")

        for (width, height) in [(CGFloat(1180), CGFloat(750)), (820, 1100), (590, 750)] {
            for screen in ["things-picture", "things-note", "things-crop", "things-text"] {
                let handle = CanvasHandle()
                let canvas = NotebookCanvasView(store: store, notebookID: notebook, settings: .init())
                canvas.handle = handle
                canvas.frame = CGRect(x: 0, y: 0, width: width, height: height)
                canvas.layoutIfNeeded()
                let element = try #require(Launch.thing(screen, among: source))
                canvas.things.choose(element, on: page.id)
                if screen == "things-text" { canvas.things.perform(.edit) }
                if screen == "things-crop" { canvas.things.perform(.crop) }
                canvas.layoutIfNeeded()
                try await Task.sleep(for: .milliseconds(400)) // the page's picture is made
                canvas.layoutIfNeeded()
                look(canvas, "\(screen)-\(Int(width))")
                let bars = canvas.things.subviews.filter { $0.bounds.height > 40 && $0.bounds.width > 40 }
                #expect(!bars.isEmpty)
                canvas.things.letGo()
            }
        }
    }

    /// Every kind of typed text and every block, drawn as the page, the page strip and the PDF draw it.
    @Test func thePagesOfTypedTextAreDrawn() throws {
        let store = NotebookStore(directory: tempDirectory())
        let id = try #require(Launch.seedWords(store)), pages = try #require(store.notebook(id)).livePages
        for (number, page) in pages.enumerated() {
            for color in [PaperColor.white, .dark] {
                var page = page
                page.paperColor = color
                let things = store.elements(notebook: id, page: page.id)
                #expect(things.isEmpty == (number == 2))
                let image = PageImage.image(page, ink: store.drawing(notebook: id, page: page.id), source: nil, elements: things, width: page.size.width, scale: 1.5)
                leave(image, as: "words-page-\(number + 1)-\(color)")
                guard color == .white else { continue }
                let pixels = try Pixels(image)
                for thing in things { #expect(pixels.marks(in: thing.frame.insetBy(dx: 4, dy: 4)) > 0, "page \(number + 1)") }
            }
        }
    }

    @Test func theScreensThatMakeABlockAtEachWidth() async throws {
        for width in Self.widths {
            for (dark, large) in [(false, false), (true, false), (false, true)] {
                let name = "\(Int(width))\(dark ? "-dark" : "")\(large ? "-large" : "")", size = CGSize(width: min(width, 720), height: 900)
                look(try await host(TableSheet { _, _, _ in }, size, dark: dark, large: large), "sheet-table-" + name)
                look(try await host(FormulaSheet(latex: "\\frac{a}{b} + \\foo") { _ in }, size, dark: dark, large: large), "sheet-formula-" + name)
                look(try await host(GraphSheet(graph: GraphBody("a sin(x)", "x^2 / 4"), isNew: false) { _ in }, size, dark: dark, large: large), "sheet-graph-" + name)
            }
        }
    }
}
#endif
