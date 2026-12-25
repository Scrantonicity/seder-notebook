import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// A function that is typed: what it is worth, and what is said when it cannot be read.
struct GraphExpressionTests {
    @Test(arguments: [
        ("x^2", 3.0, 9.0), ("2x + 1", 3, 7), ("-x^2", 3, -9), ("2^-1", 0, 0.5), ("2^3^2", 0, 512), ("y = 2(x+1)(x-1)", 3, 16), ("f(x) = x/2x", 4, 8),
        ("|x-5|", 3, 2), ("2|x|", -3, 6), ("√(x)", 16, 4), ("x²−1", 3, 8), ("3·x÷2", 4, 6), ("x^(1/3)", -8, -2), ("sin x + 1", 0, 1), ("e^0 + pi - π", 7, 1),
        ("log(100)", 0, 2), ("log(8, 2)", 0, 3), ("ln(e^x)", 3, 3), ("max(x, 2)", 1, 2), ("mod(-1, 3)", 0, 2), ("sin^2(x) + cos^2(x)", 0.7, 1), ("\\sqrt{x}", 9, 3), ("xsin(0)", 4, 0),
    ])
    func isWorth(_ source: String, _ x: Double, _ value: Double) throws {
        #expect(abs(try GraphExpression(source).value(x: x) - value) < 1e-9)
    }

    @Test func letterThatIsNoVariableHasItsOwnValue() throws {
        let line = try GraphExpression("ax + b")
        #expect(line.parameters == ["a", "b"])
        #expect(line.value(x: 2, ["a": 3, "b": 4]) == 10)
        #expect(line.value(x: 2) == 3, "one that was not set is 1")
    }

    @Test func hasNoValueWhereTheFunctionHasNone() throws {
        #expect(try GraphExpression("sqrt(x)").value(x: -1).isNaN)
        #expect(try GraphExpression("ln(x)").value(x: 0).isNaN)
        #expect(!(try GraphExpression("1/x").value(x: 0).isFinite))
    }

    @Test(arguments: [
        ("", GraphExpression.Problem.nothing), ("(x+1", .missingBracket), ("sin(x", .missingBracket), ("x)", .spareBracket), ("|x", .missingBracket),
        ("2y", .unknownVariable("y")), ("speed", .unknownVariable("speed")), ("foo(x)", .unknownFunction("foo")), ("f(x)", .unknownFunction("f")),
        ("sin(x, 2)", .count(.sin, given: 2)), ("max(x)", .count(.max, given: 1)), ("sqrt()", .count(.sqrt, given: 0)),
        ("x+", .missingAfter("+")), ("2*/x", .missingAfter("*")), ("x#2", .unreadable("#")), ("1.2.3", .unreadable("1.2.3")),
    ])
    func saysWhatIsWrong(_ source: String, _ problem: GraphExpression.Problem) {
        #expect(throws: problem) { try GraphExpression(source) }
        #expect(!problem.words.isEmpty)
    }

    @Test func twoValuesInBracketsAreAPoint() throws {
        guard case .point(let x, let y) = try GraphBody.read("(2, -3/2)") else { Issue.record("no point"); return }
        #expect(x.value() == 2 && y.value() == -1.5)
        guard case .curve = try GraphBody.read("(x+1)(x-1)") else { Issue.record("no function"); return }
    }
}

/// What is drawn: from where to where, in how many lines, and what is said beside them.
struct GraphPlotTests {
    private func plot(_ sources: String..., change: (inout GraphBody) -> Void = { _ in }) -> GraphPlot {
        var graph = GraphBody()
        graph.functions = sources.map { .init(source: $0, colour: GraphBody.colours[0]) }
        change(&graph)
        return GraphPlot(graph, width: 500)
    }

    @Test func takesTheWidthAndTheHeightThatTheFunctionAsksFor() {
        let square = plot("x^2")
        #expect(square.x.from == -10 && square.x.to == 10)
        #expect(square.y.from < 0 && square.y.from > -10 && square.y.to > 100 && square.y.to < 110)
        let wave = plot("sin(x)")
        #expect(abs(wave.x.to - 2 * .pi) < 1e-9 && wave.y.to > 1 && wave.y.to < 1.3)
        let hyperbola = plot("1/x")
        #expect(hyperbola.y.to < 5, "a function that runs off does not press the rest of it flat")
        #expect(plot("3").y.contains(3) && plot("3").y.length > 1)
        #expect(plot("x", "(20, 50)").x.contains(20) && plot("x", "(20, 50)").y.contains(50))
    }

    @Test func aFunctionThatJumpsIsNotDrawnAcrossTheJump() {
        #expect(plot("x^2").series[0].lines.count == 1)
        #expect(plot("100x^3").series[0].lines.count == 1, "steep is no jump")
        #expect(plot("arctan(200x)").series[0].lines.count == 1)
        #expect(plot("1/x").series[0].lines.count == 2)
        #expect(plot("tan(x)").series[0].lines.count == 5)
        #expect(plot("floor(x)") { $0.x = GraphBody.Span(-0.5, 2.5) }.series[0].lines.count == 4)
    }

    @Test func aFunctionBeginsWhereItsValuesBegin() throws {
        let root = try #require(plot("sqrt(x - 0.123)").series[0].lines.first?.first)
        #expect(abs(root.x - 0.123) < 1e-6 && abs(root.y) < 1e-3)
        #expect(plot("sqrt(-1-x^2)").series[0].lines.isEmpty, "nothing to draw is no trouble")
    }

    @Test func noNumberIsEndless() {
        for source in ["1/x", "e^(x^3)", "tan(x)", "ln(x)", "1/0", "x^1000"] {
            for line in plot(source).series[0].lines { #expect(line.allSatisfy { $0.x.isFinite && $0.y.isFinite }, "\(source)") }
        }
    }

    @Test func marksTheHighestAndTheLowest() {
        #expect(plot("x^2") { $0.special = true }.special == [.zero])
        #expect(plot("x^2").special.isEmpty)
        let wave = plot("sin(x)") { $0.special = true }.special
        #expect(wave.count == 4 && abs(wave[0].x + 1.5 * .pi) < 1e-5 && abs(wave[0].y - 1) < 1e-9)
        #expect(plot("tan(x)") { $0.special = true }.special.isEmpty, "a place it runs off from is no highest one")
        #expect(plot("x^3") { $0.special = true }.special.isEmpty)
        #expect(plot("|x - 1|") { $0.special = true }.special == [CGPoint(x: 1, y: 0)])
    }

    @Test func marksWhereTwoMeet() {
        #expect(plot("x^2", "x + 2") { $0.special = true }.special == [CGPoint(x: -1, y: 1), CGPoint(x: 2, y: 4)])
        #expect(plot("x^2", "2x - 1") { $0.special = true }.special == [CGPoint(x: 1, y: 1)], "where they only touch")
        #expect(plot("x", "x") { $0.special = true }.special.isEmpty)
    }

    @Test func saysRoundNumbersAndPartsOfPi() throws {
        #expect(plot("x").ticksX.map(\.words) == ["-10", "-5", "0", "5", "10"])
        #expect(plot("sin(x)").ticksX.map(\.words) == ["-2π", "-3π/2", "-π", "-π/2", "0", "π/2", "π", "3π/2", "2π"])
        #expect(!plot("sin(x)") { $0.piSteps = false }.ticksX.contains { $0.words.contains("π") })
        #expect(GraphPlot.ticks(try #require(GraphBody.Span(0, 1)), pi: false).map(\.words) == ["0", "0.2", "0.4", "0.6", "0.8", "1"])
        #expect(GraphBody.said(1234567) == "1.2346E6")
    }

    @Test func readsTheEndsOfAnAxisAsTheyAreTyped() throws {
        #expect(abs(try #require(GraphBody.end("2pi")) - 2 * .pi) < 1e-12)
        #expect(GraphBody.end("-5") == -5 && GraphBody.end("") == nil && GraphBody.end("a") == nil && GraphBody.end("1/0") == nil)
        #expect(GraphBody.Span(3, 3) == nil && GraphBody.Span(5, 2) == nil)
    }

    @Test func isKeptWithThePageAndReadAsLettersByABuildThatDoesNotKnowIt() throws {
        var graph = GraphBody("x^2", "(1, 2)", "y = a*x")
        (graph.x, graph.special, graph.parameters) = (GraphBody.Span(-1, 4), true, ["a": 2.5])
        let text = TextBody(.graph(graph)), data = try JSONEncoder().encode(text)
        #expect(try JSONDecoder().decode(TextBody.self, from: data) == text)
        #expect(text.string == "y = x^2\n(1, 2)\ny = a*x")
        let before = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(before["string"] as? String == text.string)

        // A span another build wrote wrongly is as if it were not there.
        let bent = try JSONDecoder().decode(GraphBody.self, from: Data(#"{"functions":[{"source":"x","colour":[0,0,0,1]}],"x":{"from":3,"to":1}}"#.utf8))
        #expect(bent.x == nil && bent.grid && bent.axes && !bent.special)
    }
}

#if canImport(UIKit)
import UIKit

/// The graph on the page: its lines are where the numbers say.
struct GraphDrawingTests {
    @Test func aLineOfAFunctionIsWhereItsNumbersAre() throws {
        var graph = GraphBody("x")
        (graph.x, graph.y) = (GraphBody.Span(0, 10), GraphBody.Span(0, 10))
        let layout = GraphLayout(graph, size: CGSize(width: 200, height: 100))
        #expect(layout.point(CGPoint(x: 0, y: 0)) == CGPoint(x: 0, y: 100))
        #expect(layout.point(CGPoint(x: 10, y: 10)) == CGPoint(x: 200, y: 0))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 100), format: format).image { layout.draw(at: .zero, dark: false, in: $0.cgContext) }
        let data = try #require(image.cgImage?.dataProvider?.data as Data?), row = try #require(image.cgImage?.bytesPerRow)
        func isDark(_ x: Int, _ y: Int) -> Bool { data[y * row + x * 4 + 1] < 170 }
        #expect(isDark(100, 50) && isDark(50, 75))
        #expect(!isDark(110, 80))
    }

    @Test func aGraphIsAsHighAsItIsMade() {
        let text = TextBody(.graph(GraphBody("x")))
        #expect(text.height(in: 300, now: 180) == 180 && text.staysEmpty)
        #expect(ElementGeometry.grips(of: PageElement(frame: .zero, kind: .text(text))).contains(.edge(x: 1, y: 1)))
    }
}
#endif
