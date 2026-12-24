import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// The same tool more than once in the bar, each with choices of its own.
@MainActor
struct ToolSlotTests {
    private func defaults() throws -> UserDefaults { try #require(UserDefaults(suiteName: "slots.\(UUID().uuidString)")) }

    @Test func oneMoreOfAToolHasAColourAWidthAndALineOfItsOwn() throws {
        let defaults = try defaults(), notebook = UUID()
        let tools = ToolState(defaults: defaults, notebook: notebook)
        tools.chooseColour(2)
        let pen = ToolSlot(.ballPen)
        let second = try #require(tools.copy(pen))
        // It stands beside the first and starts as it is.
        #expect(tools.bar.prefix(2) == [pen, second] && tools.style(of: second) == tools.style(of: pen) && tools.hand == pen)
        #expect(!tools.tap(second))
        #expect(tools.tool == .ballPen && tools.hand == second && tools.before == .ballPen)
        tools.chooseColour(4)
        tools.chooseWidth(2)
        tools.style.line = .dashed
        #expect(tools.style(of: pen).colour == 2 && tools.style(of: pen).line == .solid && tools.style(of: pen).width != 2)
        #expect(tools.tap(second)) // in hand: its options
        // Another tool, then the pen by its kind (a key, the pencil): the one last in hand.
        tools.tap(.eraser)
        tools.tap(.ballPen)
        #expect(tools.hand == second)
        // The next launch.
        let next = ToolState(defaults: defaults, notebook: notebook)
        #expect(next.bar == tools.bar && next.hand == second && next.style == tools.style && next.style(of: pen) == tools.style(of: pen))
        #expect(second.name != pen.name)
    }

    /// An earlier build reads what is kept as it always did: the first of each kind, in the order.
    @Test func anEarlierBuildReadsTheFirstOfEachKind() throws {
        let defaults = try defaults()
        let tools = ToolState(defaults: defaults)
        let second = try #require(tools.copy(ToolSlot(.eraser)))
        tools.tap(second)
        tools.chooseWidth(0)
        let data = try #require(defaults.data(forKey: ToolState.stylesKey))
        let styles = try #require((JSONSerialization.jsonObject(with: data) as? [String: Any])?["value"] as? [String: Any])
        #expect(styles["eraser"] != nil && styles[second.rawValue] == nil)
        #expect(ToolSlot(rawValue: "eraser.1") == second && ToolKind(rawValue: "eraser.1") == nil)
        // Names that are no tool's.
        for name in ["eraser.0", "eraser.9", "eraser.", "eraser.1.1", "shapes.1", "", "pen"] { #expect(ToolSlot(rawValue: name) == nil, "\(name)") }
    }

    @Test func thereAreUpToFiveOfOneKindAndTheFirstAlwaysStays() throws {
        let defaults = try defaults()
        let tools = ToolState(defaults: defaults)
        let first = ToolSlot(.pencil)
        #expect(tools.copy(ToolSlot(.shapes)) == nil && !tools.canCopy(ToolSlot(.shapes)) && tools.canCopy(ToolSlot(.lasso)))
        for _ in 0..<ToolSlot.mostCopies { #expect(tools.canCopy(first) && tools.copy(first) != nil) }
        #expect(!tools.canCopy(first) && tools.copy(first) == nil)
        #expect(tools.kinds.filter { $0 == .pencil }.count == 1)
        // The one in hand goes: the first of its kind is in hand. The first itself never goes.
        let last = ToolSlot(.pencil, copy: 2)
        tools.tap(last)
        tools.remove(last)
        #expect(tools.hand == first && !tools.bar.contains(last) && !tools.folded.contains(last) && tools.canCopy(first))
        tools.remove(first)
        #expect(tools.bar.contains(first))
        // Out of the bar it is not gone: it waits with the hidden ones.
        let hidden = ToolSlot(.pencil, copy: 1)
        tools.setBar(tools.bar.filter { $0 != hidden })
        #expect(tools.folded.contains(hidden) && ToolState(defaults: defaults).folded.contains(hidden))
    }
}
