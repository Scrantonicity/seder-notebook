import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// The true length of a line and the true area of a figure: what they come to, how they are
/// said, and what a notebook of another build makes of them.
struct MeasureTests {
    /// A hundred points are two metres.
    private let scale = Measure(points: 100, are: 2, .metre)!

    private func line(_ a: CGPoint, _ b: CGPoint, _ measure: Measure?) -> PageElement {
        let laid = ShapeBody(form: .line).laid(from: a, to: b)
        var shape = laid.body
        shape.measure = measure
        return PageElement(frame: laid.frame, kind: .shape(shape))
    }

    private func figure(_ form: ShapeBody.Form, _ size: CGSize, _ measure: Measure?) -> PageElement {
        var body = ShapeBody(form: form)
        body.measure = measure
        return PageElement(frame: CGRect(origin: CGPoint(x: 50, y: 60), size: size), kind: .shape(body))
    }

    @Test func aLineTellsItsLengthInAnyUnit() throws {
        let long = line(CGPoint(x: 10, y: 10), CGPoint(x: 160, y: 210), scale) // 250 points
        #expect(long.shape?.number(in: long.frame) == "5")
        #expect(long.letters?.string == "5 מ׳")
        for (unit, number) in [(MeasureUnit.millimetre, "5000"), (.centimetre, "500"), (.kilometre, "0.005"), (.inch, "196.85"), (.foot, "16.4"), (.yard, "5.47"), (.mile, "0.003")] {
            var other = scale
            other.unit = unit
            let told = line(CGPoint(x: 10, y: 10), CGPoint(x: 160, y: 210), other)
            #expect(told.shape?.number(in: told.frame) == number, "\(unit)")
        }
    }

    @Test func aFigureTellsItsArea() throws {
        let box = figure(.rectangle, CGSize(width: 100, height: 150), scale)
        #expect(box.letters?.string == "6 מ״ר")
        let round = figure(.ellipse, CGSize(width: 100, height: 100), scale)
        #expect(round.shape?.number(in: round.frame) == "3.14")
        let half = figure(.triangle, CGSize(width: 100, height: 100), scale)
        #expect(half.shape?.number(in: half.frame) == "2")
        var inches = scale
        inches.unit = .foot
        let feet = figure(.rectangle, CGSize(width: 100, height: 150), inches)
        #expect(feet.letters?.string == "64.58 רגל רבועה")
    }

    /// The number is the measurement's own: nothing is typed in it, and a plain figure has none.
    @Test func onlyAMeasurementHasANumber() {
        let plain = figure(.rectangle, CGSize(width: 100, height: 100), nil), box = figure(.rectangle, CGSize(width: 100, height: 100), scale)
        #expect(plain.letters?.string ?? "" == "" && plain.takesLetters && !box.takesLetters)
    }

    @Test func aScaleIsMoreThanNothing() {
        #expect(Measure(points: 0, are: 2, .metre) == nil)
        #expect(Measure(points: 100, are: 0, .metre) == nil)
        #expect(Measure(points: 100, are: -1, .metre) == nil)
        #expect(Measure(points: 100, are: .infinity, .metre) == nil)
        #expect(MeasureUnit.read("2,5") == 2.5 && MeasureUnit.read(" 3 ") == 3 && MeasureUnit.read("") == nil && MeasureUnit.read("1.2.3") == nil && MeasureUnit.read("nan") == nil)
    }

    /// Made smaller with the page it lies on, a line is still as long as it truly is.
    @Test func madeSmallerItTellsTheSame() throws {
        let long = line(CGPoint(x: 10, y: 10), CGPoint(x: 160, y: 210), scale), small = long.smaller(by: 0.5, CGAffineTransform(scaleX: 0.5, y: 0.5))
        #expect(small.letters?.string == long.letters?.string)
    }

    @Test func itIsReadBackAndFromOtherBuilds() throws {
        let box = figure(.rectangle, CGSize(width: 100, height: 150), scale)
        let data = try PageElements.encode([box])
        #expect(PageElements.decode(data) == [box])
        let words = try #require(String(data: data, encoding: .utf8))
        #expect(words.contains("\"unit\" : \"m\"") && words.contains("\"metres\" : 0.02"))
        // A unit of a later build is told in metres; a scale that is none leaves a plain figure.
        let later = try #require(PageElements.decode(Data(words.replacingOccurrences(of: "\"unit\" : \"m\"", with: "\"unit\" : \"parsec\"").utf8))?.first)
        #expect(later.letters?.string == "6 מ״ר")
        let broken = try #require(PageElements.decode(Data(words.replacingOccurrences(of: "\"metres\" : 0.02", with: "\"metres\" : 0").utf8))?.first)
        #expect(broken.shape != nil && broken.shape?.measure == nil)
    }

    @MainActor
    @Test func theShapesToolMeasuresUntilItIsTappedOrAnotherIs() throws {
        let name = "measure-\(UUID().uuidString)"
        let tools = ToolState(defaults: try #require(UserDefaults(suiteName: name)), notebook: UUID())
        tools.tap(.highlighter)
        tools.measure(.scale)
        #expect(tools.tool == .shapes && tools.measuring == .scale)
        tools.measure(.length)
        tools.stopMeasuring()
        #expect(tools.tool == .highlighter && tools.measuring == nil)
        tools.measure(.area)
        #expect(!tools.tap(.shapes) && tools.measuring == nil && tools.tool == .shapes) // figures again, with no panel over them
        tools.measure(.area)
        tools.tap(.eraser)
        #expect(tools.measuring == nil && tools.tool == .eraser)
        // What the shapes tool was set to stays as it was.
        var style = tools.style(of: .shapes)
        style.figure = .star
        #expect(Measuring.length.style(over: style).figure == .line && Measuring.area.style(over: style).fill?.last == Measure.ground)
    }
}

#if canImport(UIKit)
import PencilKit
import UIKit

/// Measuring under a hand on the real canvas.
@MainActor
struct MeasuringTests {
    let store = NotebookStore(directory: tempDirectory())
    let notebook: UUID
    let pages: [UUID]
    let tools: ToolState
    let manager = UndoManager()
    let view: NotebookCanvasView
    let canvas: PKCanvasView
    let handle = CanvasHandle()

    init() throws {
        let made = store.create(title: "פיזיקה 1")
        store.addPage(to: made.id)
        (notebook, pages) = (made.id, try #require(store.notebook(made.id)).livePages.map(\.id))
        let defaults = try #require(UserDefaults(suiteName: "measuring-\(UUID().uuidString)"))
        tools = ToolState(defaults: defaults, notebook: notebook)
        view = NotebookCanvasView(store: store, notebookID: notebook, settings: defaults)
        canvas = try #require(view.subviews.compactMap { $0 as? PKCanvasView }.first)
        view.history = { [manager] _ in manager }
        (view.handle, view.tools) = (handle, tools)
        view.frame = CGRect(x: 0, y: 0, width: 1180, height: 750)
        view.layoutIfNeeded()
        manager.groupsByEvent = false
    }

    private func turn() async throws { try await Task.sleep(for: .milliseconds(30)) }

    private func step(_ change: () -> Void) {
        manager.beginUndoGrouping()
        change()
        manager.endUndoGrouping()
    }

    private func onPage(_ index: Int = 0) -> [PageElement] { store.elements(notebook: notebook, page: pages[index]) }

    private func drag(_ from: CGPoint, _ to: CGPoint) {
        let places = [from, to].map { canvas.convert(view.things.onScreen($0, of: pages[0]), from: view.things) }
        view.drawing.start([places[0]])
        view.drawing.go(on: [places[1]])
        view.drawing.end(at: [places[1]])
    }

    /// A line of 200 points is said to be four metres.
    private func setScale(_ length: Double = 4) async throws {
        handle.measures.begin(.scale, with: tools)
        try await turn()
        drag(CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 100))
        #expect(abs((handle.measures.known ?? 0) - 200) < 1.5)
        step { #expect(handle.measures.know(length, .metre, with: tools)) }
        try await turn()
    }

    @Test func aKnownLineSetsTheScaleAndLeavesNothingOnThePage() async throws {
        handle.measures.begin(with: tools)
        #expect(tools.measuring == .scale) // no scale yet: that comes first
        try await setScale()
        #expect(onPage().isEmpty && handle.measures.known == nil && tools.measuring == .length)
        let scale = try #require(store.notebook(notebook)?.scale)
        #expect(abs(scale.metres - 0.02) < 0.0003 && scale.unit == .metre)
    }

    @Test func aLineTellsItsLengthAndABoxItsArea() async throws {
        try await setScale()
        step { drag(CGPoint(x: 100, y: 200), CGPoint(x: 400, y: 200)) }
        let line = try #require(onPage().first)
        let long = try #require(Double(line.shape?.number(in: line.frame) ?? ""))
        #expect(abs(long - 6) < 0.15 && line.shape?.isLine == true)
        view.things.letGo()
        handle.measures.begin(.area, with: tools)
        try await turn()
        step { drag(CGPoint(x: 100, y: 300), CGPoint(x: 200, y: 500)) }
        let box = try #require(onPage().last), area = try #require(Double(box.shape?.number(in: box.frame) ?? ""))
        #expect(abs(area - 8) < 0.4 && box.shape?.fill?.last == Measure.ground)
        // Longer, it says so.
        var longer = box
        longer.frame.size.height *= 2
        #expect(abs((Double(longer.shape?.number(in: longer.frame) ?? "") ?? 0) - 2 * area) < 0.1)
    }

    @Test func aNewScaleTellsAllOfThemAnewInOneStep() async throws {
        try await setScale()
        step { drag(CGPoint(x: 100, y: 200), CGPoint(x: 400, y: 200)) }
        let first = try #require(onPage().first)
        store.save([PageElement(id: UUID(), frame: first.frame, kind: first.kind)], notebook: notebook, page: pages[1])
        view.things.letGo()
        try await setScale(8)
        for page in 0...1 {
            let line = try #require(onPage(page).first), long = Double(line.shape?.number(in: line.frame) ?? "") ?? 0
            #expect(abs(long - 12) < 0.3, "page \(page)")
        }
        manager.undo()
        for page in 0...1 { #expect(onPage(page).first?.shape?.measure == first.shape?.measure) }
        #expect(abs((store.notebook(notebook)?.scale?.metres ?? 0) - 0.02) < 0.0003)
    }

    @Test func eachHasAUnitOfItsOwnAndTheyHideTogether() async throws {
        try await setScale()
        step { drag(CGPoint(x: 100, y: 200), CGPoint(x: 400, y: 200)) }
        let line = try #require(onPage().first)
        view.things.choose(line, on: pages[0])
        step { handle.measures.tell(in: .centimetre) }
        #expect(onPage().first?.shape?.measure?.unit == .centimetre)
        view.things.pasteboard = .withUniqueName()
        handle.measures.copy()
        #expect(abs((Double(view.things.pasteboard.string ?? "") ?? 0) - 600) < 15)
        handle.measures.hide(true)
        #expect(handle.measures.hidden && onPage().allSatisfy(\.isHidden))
        handle.measures.begin(.area, with: tools) // measuring goes on: all are seen again
        #expect(!handle.measures.hidden && !onPage().contains(where: \.isHidden))
    }

    @Test func aSlipSetsNothing() async throws {
        handle.measures.begin(.scale, with: tools)
        try await turn()
        drag(CGPoint(x: 100, y: 100), CGPoint(x: 101, y: 100))
        #expect(handle.measures.known == nil && onPage().isEmpty)
        #expect(!handle.measures.know(3, .metre, with: tools) && store.notebook(notebook)?.scale == nil)
    }
}
#endif
