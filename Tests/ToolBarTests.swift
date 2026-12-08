import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// The bar of writing tools: what stands in it at each width, where it docks, how much of the
/// page it keeps clear, and what a tap on a tool does.
@MainActor
struct ToolBarTests {
    private func tools() throws -> ToolState {
        let name = "tool-bar-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return ToolState(defaults: defaults, notebook: UUID())
    }

    @Test func theBarShowsWhatFitsAndFoldsTheRestBehindMore() {
        // An iPad on its side and upright: everything stands in the bar, eight saved pens too.
        for width: CGFloat in [1180, 1012, 820] {
            let bar = ToolBarLayout(width: width, savedPens: 8)
            #expect(bar.undo && bar.pens == 8 && !bar.pensFolded, "\(width)")
        }
        // Upright with the pages beside the page: eight pens have no room, three have.
        #expect(ToolBarLayout(width: 697, savedPens: 8) == ToolBarLayout(undo: true, pens: 0, pensFolded: true))
        #expect(ToolBarLayout(width: 697, savedPens: 3) == ToolBarLayout(undo: true, pens: 3, pensFolded: false))
        // Under 600 points the saved pens are behind the key for more, however few they are.
        #expect(ToolBarLayout(width: 599, savedPens: 1) == ToolBarLayout(undo: true, pens: 0, pensFolded: true))
        #expect(ToolBarLayout(width: 590, savedPens: 8) == ToolBarLayout(undo: true, pens: 0, pensFolded: true))
        #expect(ToolBarLayout(width: 600, savedPens: 1) == ToolBarLayout(undo: true, pens: 1, pensFolded: false))
        // No saved pen: nothing to show and nothing folded.
        #expect(ToolBarLayout(width: 1180, savedPens: 0) == ToolBarLayout(undo: true, pens: 0, pensFolded: false))
        #expect(ToolBarLayout(width: 590, savedPens: 0) == ToolBarLayout(undo: true, pens: 0, pensFolded: false))
        // A sliver beside another app: the six tools and the key for more; undo and redo are behind it.
        #expect(ToolBarLayout(width: 400, savedPens: 2) == ToolBarLayout(undo: false, pens: 0, pensFolded: true))
        #expect(ToolBarLayout(width: 320, savedPens: 0) == ToolBarLayout(undo: false, pens: 0, pensFolded: false))
    }

    @Test func theBarIsNeverWiderThanThePageArea() {
        for width in stride(from: CGFloat(320), through: 1400, by: 7) {
            for pens in 0...Favourites.limit {
                let bar = ToolBarLayout(width: width, savedPens: pens)
                #expect(bar.width <= width, "\(width) wide with \(pens) pens: the bar is \(bar.width)")
                // Every key is whole: six tools and the key for more at the least.
                #expect(bar.width >= 7 * ToolBarLayout.key)
            }
        }
        // With room for it, the bar keeps its margin at both sides.
        #expect(ToolBarLayout(width: 820, savedPens: 8).width <= 820 - 2 * ToolBarLayout.margin)
        #expect(ToolBarLayout(width: 590, savedPens: 8).width <= 590 - 2 * ToolBarLayout.margin)
    }

    @Test func theBarDocksInTheHalfItIsLetGoInAndStartsAtTheBottom() throws {
        #expect(ToolBarDock.after(dragEndingAt: 100, in: 800) == .top)
        #expect(ToolBarDock.after(dragEndingAt: 399, in: 800) == .top)
        #expect(ToolBarDock.after(dragEndingAt: 400, in: 800) == .bottom)
        #expect(ToolBarDock.after(dragEndingAt: 900, in: 800) == .bottom) // flicked past the edge
        #expect(ToolBarDock.after(dragEndingAt: -50, in: 800) == .top)
        // Where it was left is kept under one key, by these names.
        #expect(ToolBarDock.key == "tools.dock")
        #expect(ToolBarDock.allCases.map(\.rawValue) == ["bottom", "top"])
        #expect(ToolBarDock.top.other == .bottom && ToolBarDock.bottom.other == .top)
    }

    /// The page can always be scrolled clear of the bar: the canvas leaves room for the bar,
    /// its margin and a margin between the bar and the page, at the side the bar is docked.
    @Test func theCanvasKeepsRoomForTheBarAtTheSideItIsDockedAt() {
        let room = ToolBarLayout.key + 2 * ToolBarLayout.margin
        #expect(room == 68)
        #expect(ToolBarLayout.room(dock: .bottom, shown: true, safeBottom: 0) == (top: 0, bottom: room))
        // The canvas runs under the home indicator; the bar stands above it.
        #expect(ToolBarLayout.room(dock: .bottom, shown: true, safeBottom: 20) == (top: 0, bottom: room + 20))
        #expect(ToolBarLayout.room(dock: .top, shown: true, safeBottom: 20) == (top: room, bottom: 0))
        // Only the page, or Apple's tray: no bar, no room kept.
        #expect(ToolBarLayout.room(dock: .bottom, shown: false, safeBottom: 20) == (top: 0, bottom: 0))
        #expect(ToolBarLayout.room(dock: .top, shown: false, safeBottom: 0) == (top: 0, bottom: 0))
    }

    @Test func aTapOnAToolTakesItAndATapOnTheToolInHandOpensItsOptions() throws {
        let tools = try tools()
        var open = ToolBarOpen()
        // Another tool: it comes to hand, and nothing opens.
        for kind in ToolKind.allCases where kind != tools.tool {
            open.tap(kind, in: tools)
            #expect(tools.tool == kind && open.options == nil, "\(kind)")
        }
        // The tool in hand: its options open; the lasso has none.
        for kind in ToolKind.allCases {
            open.tap(kind, in: tools)
            open.tap(kind, in: tools)
            #expect(open.options == (kind == .lasso ? nil : kind), "\(kind)")
            // Once more: they close.
            open.tap(kind, in: tools)
            #expect(open.options == nil && tools.tool == kind, "\(kind)")
        }
        // Options open, and another tool is tapped: it comes to hand and they close.
        open.tap(.ballPen, in: tools)
        open.tap(.ballPen, in: tools)
        #expect(open.options == .ballPen)
        open.tap(.highlighter, in: tools)
        #expect(tools.tool == .highlighter && open.options == nil)
        // A saved pen is taken: whatever was open closes.
        open.tap(.highlighter, in: tools)
        #expect(open.options == .highlighter)
        open.more = true
        open.close()
        #expect(open == ToolBarOpen())
        // The pencil asks for the options of the tool in hand; the lasso has none to show.
        open.showOptions(in: tools)
        #expect(open.options == .highlighter)
        tools.tap(.lasso)
        open.showOptions(in: tools)
        #expect(open.options == nil)
    }

    @Test func eachToolsPanelHoldsItsOwnChoices() {
        #expect(ToolKind.ballPen.options == [.width, .colour, .line, .smoothing, .save])
        #expect(ToolKind.fountainPen.options == ToolKind.ballPen.options)
        #expect(ToolKind.pencil.options == [.width, .colour])
        #expect(ToolKind.highlighter.options == [.width, .colour, .opacity, .alwaysStraight])
        #expect(ToolKind.eraser.options == [.eraserMode, .width, .backToPen])
        #expect(ToolKind.lasso.options.isEmpty)
        for kind in ToolKind.allCases {
            #expect(kind.hasOptions == !kind.options.isEmpty) // a panel opens only where there is something in it
            #expect(kind.options.contains(.colour) == !kind.colours.isEmpty)
            #expect(kind.options.contains(.width) == !kind.widths.isEmpty)
        }
    }

    @Test func aPenIsSavedOnceAndAtEightSavingIsOff() throws {
        let tools = try tools()
        #expect(tools.saving == .open)
        #expect(tools.savePen())
        #expect(tools.saving == .saved && tools.savedPens.count == 1)
        // Another colour is another pen.
        for colour in 1..<Favourites.limit {
            tools.chooseColour(colour)
            #expect(tools.saving == .open)
            tools.savePen()
        }
        #expect(tools.savedPens.count == Favourites.limit && tools.saving == .saved)
        tools.chooseWidth(2)
        #expect(tools.saving == .full && !tools.savePen() && tools.savedPens.count == Favourites.limit)
        // One is removed: there is room again.
        tools.forget(tools.savedPens[0])
        #expect(tools.saving == .open)
        // The eraser and the lasso are no pens.
        tools.tap(.eraser)
        #expect(tools.saving == .full && tools.pen == nil)
    }

    @Test func theTimeToHoldIsSaidInSeconds() {
        #expect(Words.seconds(0.6) == "0.6 שניות")
        #expect(Words.seconds(0.3) == "0.3 שניות")
        #expect(Words.seconds(1) == "שנייה")
    }

    @Test func everyToolHasAShortNameWithNoMarkAtItsEnd() {
        let names = ToolKind.allCases.map(\.name)
        #expect(names == ["עט כדורי", "עט נובע", "עיפרון", "מרקר", "מחק", "לאסו"])
        let labels = names + LineStyle.allCases.map(\.name) + Smoothing.allCases.map(\.name) + EraserMode.allCases.map(\.name)
            + ToolBarDock.allCases.map(\.moveName) + [ToolWords.width, ToolWords.colour, ToolWords.line, ToolWords.smoothing, ToolWords.opacity,
                                                      ToolWords.alwaysStraight, ToolWords.backToPen, ToolWords.savePen, ToolWords.penSaved,
                                                      ToolWords.pensFull, ToolWords.savedPens, ToolWords.remove, ToolWords.ruler, ToolWords.settings,
                                                      ToolWords.more, ToolWords.undo, ToolWords.redo, ToolWords.otherColour, ToolWords.size, ToolWords.eraserMode, ToolWords.savedPen]
        for label in labels {
            #expect(!label.isEmpty && label.count <= 24, "\(label)")
            #expect(!label.hasSuffix(".") && !label.contains("!"), "\(label)")
        }
        #expect(Set(labels).count == labels.count) // no two controls share a name
    }
}
