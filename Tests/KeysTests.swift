#if canImport(UIKit)
import SwiftUI
import Testing
@testable import SederNotebook

/// The keys of a keyboard.
@MainActor
struct KeysTests {
    @Test func noTwoKeysAreTheSameAndEachHasAName() {
        let keys = AppKey.all
        #expect(Set(keys.map(\.id)).count == keys.count)
        let pressed = keys.compactMap(\.keys)
        #expect(Set(pressed).count == pressed.count)
        #expect(Set(keys.map(\.title)).count == keys.count && !keys.contains { $0.title.isEmpty })
        #expect(AppKey.tools.compactMap(\.keys?.key.character) == Array("123456789"))
    }

    @Test func eachOrderOfTheLibraryHasAKeyOfItsOwn() {
        #expect(AppKey.sorts.map(\.ask) == Library.Sort.allCases.map(KeyAsk.sort))
        #expect(AppKey.sorts.compactMap(\.keys?.key.character) == ["1", "2", "3"])
    }

    @Test func theKeysOfTheToolsDoWhatTheBarDoes() throws {
        let tools = ToolState(defaults: try #require(UserDefaults(suiteName: "keys.\(UUID().uuidString)")))
        tools.answer(.tool(1))
        #expect(tools.tool == ToolState.ownBar[1].kind)
        tools.answer(.eraser)
        #expect(tools.tool == .eraser)
        tools.answer(.lastTool)
        #expect(tools.tool == ToolState.ownBar[1].kind)
        tools.answer(.width(2))
        #expect(tools.style.width == 2)
        // The thickest, whichever of the three it is by now.
        tools.answer(.width(0))
        tools.setWidth(tools.tool.allWidths.last ?? 0)
        tools.answer(.width(0))
        #expect(tools.style.width == 1)
        tools.answer(.width(2))
        #expect(tools.style.width == 0)
        // From the last colour the next one is the first.
        let last = tools.tool.colours.count - 1
        tools.answer(.colour(last))
        tools.answer(.nextColour)
        #expect(tools.style.colour == 0)
        tools.answer(.previousColour)
        #expect(tools.style.colour == last)
        // A place with no pen saved in it, and a colour that is not there, change nothing.
        let (tool, style) = (tools.tool, tools.style)
        tools.answer(.tool(8)) // past the tools of the bar: no pen is saved
        tools.answer(.colour(99))
        #expect(tools.tool == tool && tools.style == style)
    }
}
#endif
