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
        typealias Bar = ToolBarLayout
        // An iPad on its side: one row. Undo and redo, the eight tools, the quick strip of the tool
        // in hand, as many saved pens as there is room for with the key that saves one, and the last key.
        #expect(Bar(width: 1180, savedPens: 8) == Bar(undo: true, strip: .inRow, pens: 3, saves: true, pensFolded: true))
        #expect(Bar(width: 1180, savedPens: 3) == Bar(undo: true, strip: .inRow, pens: 3, saves: true, pensFolded: false))
        #expect(Bar(width: 1180, savedPens: 0) == Bar(undo: true, strip: .inRow, pens: 0, saves: true, pensFolded: false))
        #expect(Bar(width: 1366, savedPens: 8) == Bar(undo: true, strip: .inRow, pens: 8, saves: true, pensFolded: false))
        // With the pages beside the page there is room for the key that saves one, and the pens are behind the last key.
        #expect(Bar(width: 1012, savedPens: 8) == Bar(undo: true, strip: .inRow, pens: 0, saves: true, pensFolded: true))
        // Where the quick strip does not fit it is a row of its own, and the saved pens have the bar's room.
        #expect(Bar(width: 900, savedPens: 8) == Bar(undo: true, strip: .row, pens: 6, saves: true, pensFolded: true))
        #expect(Bar(width: 899, savedPens: 0) == Bar(undo: true, strip: .row, pens: 0, saves: true, pensFolded: false))
        #expect(Bar(width: 820, savedPens: 8) == Bar(undo: true, strip: .row, pens: 5, saves: true, pensFolded: true))
        #expect(Bar(width: 820, savedPens: 5) == Bar(undo: true, strip: .row, pens: 5, saves: true, pensFolded: false))
        #expect(Bar(width: 697, savedPens: 8) == Bar(undo: true, strip: .row, pens: 2, saves: true, pensFolded: true))
        #expect(Bar(width: 650, savedPens: 1) == Bar(undo: true, strip: .row, pens: 1, saves: true, pensFolded: false))
        // Under 600 the saved pens are behind the last key, however few they are.
        #expect(Bar(width: 599, savedPens: 1) == Bar(undo: true, strip: .row, pens: 0, saves: false, pensFolded: true))
        #expect(Bar(width: 590, savedPens: 8) == Bar(undo: true, strip: .row, pens: 0, saves: false, pensFolded: true))
        #expect(Bar(width: 590, savedPens: 0) == Bar(undo: true, strip: .row, pens: 0, saves: false, pensFolded: false))
        #expect(Bar(width: 542, savedPens: 0).undo)
        // A sliver beside another app: the tools and the last key, undo and redo behind it;
        // the strip keeps its colours, and the widths are in the tool's panel.
        #expect(Bar(width: 541, savedPens: 2) == Bar(undo: false, strip: .row, pens: 0, saves: false, pensFolded: true))
        #expect(Bar(width: 440, savedPens: 0) == Bar(undo: false, strip: .short, pens: 0, saves: false, pensFolded: false))
        #expect(Bar(width: 320, savedPens: 0) == Bar(undo: false, strip: .short, pens: 0, saves: false, pensFolded: false, padding: 4, tools: 5))
        // With fewer tools in it the bar has the room it had for the strip and the pens.
        #expect(Bar(width: 900, savedPens: 8, tools: 6) == Bar(undo: true, strip: .inRow, pens: 0, saves: false, pensFolded: true, tools: 6))
        // Ten tools where eight fit: the others are behind the last key.
        #expect(Bar(width: 440, savedPens: 0, tools: 10).tools == 8)
    }

    @Test func theBarIsNeverWiderThanThePageArea() {
        for width in stride(from: CGFloat(320), through: 1400, by: 7) {
            for (pens, tools) in (0...Favourites.limit).flatMap({ pens in [1, 6, 8, 10].map { (pens, $0) } }) {
                let bar = ToolBarLayout(width: width, savedPens: pens, tools: tools, away: pens % 3)
                #expect(bar.width <= width, "\(width) wide with \(pens) pens: the bar is \(bar.width)")
                // Every key is whole: five tools of those asked for and the last key at the least.
                #expect(bar.width >= CGFloat(min(tools, 5) + 1) * ToolBarLayout.key && bar.tools <= tools)
                #expect(bar.stripWidth <= width && bar.pens <= pens)
                // Whatever is not in the bar is behind the last key: no saved pen is out of reach.
                #expect(bar.pensFolded == (bar.pens < pens))
                #expect(bar.width <= width - 2 * ToolBarLayout.margin, "\(width), \(pens), \(tools)")
            }
        }
        // The bar is one key of 64 points high; the strip as a row of its own adds its height.
        #expect(ToolBarLayout(width: 1180, savedPens: 0).height(strip: true) == 64)
        #expect(ToolBarLayout(width: 820, savedPens: 0).height(strip: true) == 120)
        #expect(ToolBarLayout(width: 820, savedPens: 0).height(strip: false) == 64)
        // The widths, as they add up.
        #expect(ToolBarLayout(width: 1180, savedPens: 0).width == 985)
        #expect(ToolBarLayout(width: 590, savedPens: 0).width == 518)
        #expect(ToolBarLayout(width: 590, savedPens: 0).stripWidth == 421)
        #expect(ToolBarLayout(width: 320, savedPens: 0).width == 272)
    }

    /// The quick strip of the tool in hand: five colours and a key to the rest, and the three
    /// widths; for the eraser what it takes and its sizes; for the lasso nothing.
    @Test func theQuickStripHoldsTheFirstColoursAndTheWidthsOfTheToolInHand() throws {
        for kind in [ToolKind.ballPen, .fountainPen, .pencil, .highlighter] {
            #expect(kind.hasStrip && kind.defaultStyle.quickColours(of: kind) == 5)
        }
        #expect(ToolKind.eraser.hasStrip && ToolKind.eraser.defaultStyle.quickColours(of: .eraser) == 0)
        #expect(!ToolKind.lasso.hasStrip && !ToolKind.hand.hasStrip && ToolKind.lasso.defaultStyle.quickColours(of: .lasso) == 0)
        #expect(ToolBarLayout.stripColours == 5)
        // The key to the rest wears the ring when the colour in hand is none of the five.
        let tools = try tools()
        #expect(!tools.style.usesOtherColour(of: .ballPen))
        tools.chooseColour(4)
        #expect(!tools.style.usesOtherColour(of: .ballPen))
        tools.chooseColour(5)
        #expect(tools.style.usesOtherColour(of: .ballPen))
        tools.chooseColour(0)
        tools.setColour([0.2, 0.4, 0.6, 1])
        #expect(tools.style.usesOtherColour(of: .ballPen))
    }

    /// The pencil's double tap takes another tool while a panel is open: the options of the
    /// tool before it close, and a panel that is no tool's stays.
    @Test func theOptionsCloseWhenAnotherToolComesToHand() throws {
        let tools = try tools()
        var open = ToolBarOpen()
        open.showOptions(in: tools)
        #expect(open.options?.kind == .ballPen)
        open.toolChanged(to: ToolSlot(.ballPen))
        #expect(open.options?.kind == .ballPen)
        open.toolChanged(to: ToolSlot(.eraser))
        #expect(open == ToolBarOpen())
        // A tap on the bar opens the options of the tool it has just taken: they stay.
        tools.tap(.highlighter)
        open.showOptions(in: tools)
        open.toolChanged(to: ToolSlot(.highlighter))
        #expect(open.options?.kind == .highlighter)
    }

    @Test func theBarDocksAtTheSideItIsLetGoNearestTo() throws {
        let page = CGSize(width: 1180, height: 800)
        #expect(ToolBarDock.bottom.after(CGSize(width: 0, height: -600), in: page) == .top)
        #expect(ToolBarDock.bottom.after(CGSize(width: 0, height: -300), in: page) == .bottom)
        #expect(ToolBarDock.top.after(CGSize(width: 0, height: 2000), in: page) == .bottom) // flicked past the edge
        // To the right and the left of the screen, whatever way the words run.
        #expect(ToolBarDock.bottom.after(CGSize(width: 500, height: -200), in: page) == .right)
        #expect(ToolBarDock.bottom.after(CGSize(width: -500, height: -200), in: page) == .left)
        #expect(ToolBarDock.right.after(CGSize(width: -1000, height: 40), in: page) == .left)
        #expect(ToolBarDock.left.after(CGSize(width: 480, height: 330), in: page) == .bottom)
        // Let go where it stood it stays.
        for dock in ToolBarDock.allCases { #expect(dock.after(.zero, in: page) == dock) }
        // Where it was left is kept under one key, by these names.
        #expect(ToolBarDock.key == "tools.dock")
        #expect(ToolBarDock.allCases.map(\.rawValue) == ["bottom", "top", "right", "left"])
        #expect(Set(ToolBarDock.allCases.map(\.moveName)).count == 4)
    }

    /// Upright at a side it is never longer than the page area is high, and what does not fit is
    /// behind its arrow.
    @Test func atASideTheBarStandsUprightAndFits() {
        for height in stride(from: CGFloat(320), through: 1300, by: 13) {
            for (tools, away) in [(1, 0), (8, 2), (12, 0), (3, 7)] {
                let bar = ToolBarLayout(dock: .right, size: CGSize(width: 1180, height: height), savedPens: 3, tools: tools, away: away)
                #expect(bar.upright && bar.length <= height - 2 * ToolBarLayout.margin, "\(height), \(tools), \(away)")
                #expect(bar.tools >= 1 && bar.tools <= tools && bar.turns == (away > 0 || bar.tools < tools))
                // The saved pens are behind the last key.
                #expect(bar.pens == 0 && !bar.saves && bar.pensFolded)
            }
        }
        // An iPad on its side: all eight tools, undo and redo, the arrow; the strip in a column beside it.
        let side = ToolBarLayout(dock: .left, size: CGSize(width: 1180, height: 750), savedPens: 0, tools: 8, away: 2)
        #expect(side == ToolBarLayout(undo: true, strip: .row, pens: 0, saves: false, pensFolded: false, tools: 8, turns: true, upright: true))
        // Its width is the same with every tool, so the page beside it does not move.
        #expect(side.height(strip: true) == 120 && side.height(strip: false) == 120)
        // On a narrow page the choices are in the tool's panel, and the page has the room.
        let narrow = ToolBarLayout(dock: .left, size: CGSize(width: 590, height: 750), savedPens: 0, tools: 8, away: 2)
        #expect(narrow.strip == .away && narrow.height(strip: true) == 64)
        #expect(ToolBarLayout.room(dock: .right, height: 120, safeBottom: 20) == (top: 0, bottom: 0))
    }

    @Test func theArrowTurnsTheBarToTheToolsThatDoNotStandInIt() throws {
        let tools = try tools()
        #expect(tools.pages(most: 8) == [ToolState.ownBar, slots(.laser, .hand)])
        #expect(tools.pages(most: 3) == [slots(.ballPen, .fountainPen, .pencil), slots(.highlighter, .eraser, .lasso),
                                         slots(.shapes, .tape, .laser), slots(.hand)])
        var open = ToolBarOpen()
        open.showOptions(in: tools)
        open.turn(of: 2)
        #expect(open == ToolBarOpen(page: 1))
        // A tool of the second page comes to hand, and the bar is back at the first, with it in it.
        open.tap(ToolSlot(.laser), in: tools)
        #expect(open.page == 0 && tools.tool == .laser && tools.pages(most: 8)[0].last == ToolSlot(.laser))
        open.turn(of: 2)
        open.turn(of: 2)
        #expect(open.page == 0)
        // There is an arrow where there is something behind it, and room for it.
        #expect(ToolBarLayout(width: 1180, savedPens: 0, tools: 8, away: 2).turns)
        #expect(!ToolBarLayout(width: 1180, savedPens: 0, tools: 8, away: 0).turns)
        #expect(!ToolBarLayout(width: 320, savedPens: 0, tools: 8, away: 2).turns)
    }

    /// The page can always be scrolled clear of the bar: the canvas leaves room for the bar,
    /// its margin and a margin between the bar and the page, at the side the bar is docked.
    @Test func theCanvasKeepsRoomForTheBarAtTheSideItIsDockedAt() {
        let room = ToolBarLayout.height + 2 * ToolBarLayout.margin
        #expect(room == 88)
        #expect(ToolBarLayout.room(dock: .bottom, height: 64, safeBottom: 0) == (top: 0, bottom: room))
        // The canvas runs under the home indicator; the bar stands above it.
        #expect(ToolBarLayout.room(dock: .bottom, height: 64, safeBottom: 20) == (top: 0, bottom: room + 20))
        #expect(ToolBarLayout.room(dock: .top, height: 64, safeBottom: 20) == (top: room, bottom: 0))
        // With the quick strip as a row of its own the bar is higher, and so is the room.
        #expect(ToolBarLayout.room(dock: .bottom, height: 120, safeBottom: 0) == (top: 0, bottom: 144))
        #expect(ToolBarLayout.room(dock: .top, height: 120, safeBottom: 0) == (top: 144, bottom: 0))
        // Only the page, or Apple's tray: no bar, no room kept.
        #expect(ToolBarLayout.room(dock: nil, height: 64, safeBottom: 20) == (top: 0, bottom: 0))
    }

    @Test func aTapOnAToolTakesItAndATapOnTheToolInHandOpensItsOptions() throws {
        let tools = try tools()
        var open = ToolBarOpen()
        // Another tool: it comes to hand, and nothing opens.
        for kind in ToolKind.allCases where kind != tools.tool {
            open.tap(ToolSlot(kind), in: tools)
            #expect(tools.tool == kind && open.options == nil, "\(kind)")
        }
        // The tool in hand: its options open; the hand has none.
        for kind in ToolKind.allCases {
            open.tap(ToolSlot(kind), in: tools)
            open.tap(ToolSlot(kind), in: tools)
            #expect(open.options?.kind == (kind == .hand ? nil : kind), "\(kind)")
            // Once more: they close.
            open.tap(ToolSlot(kind), in: tools)
            #expect(open.options == nil && tools.tool == kind, "\(kind)")
        }
        // Options open, and another tool is tapped: it comes to hand and they close.
        open.tap(ToolSlot(.ballPen), in: tools)
        open.tap(ToolSlot(.ballPen), in: tools)
        #expect(open.options?.kind == .ballPen)
        open.tap(ToolSlot(.highlighter), in: tools)
        #expect(tools.tool == .highlighter && open.options == nil)
        // A saved pen is taken: whatever was open closes.
        open.tap(ToolSlot(.highlighter), in: tools)
        #expect(open.options?.kind == .highlighter)
        open.more = true
        open.close()
        #expect(open == ToolBarOpen())
        // The pencil asks for the options of the tool in hand; the hand has none to show.
        open.showOptions(in: tools)
        #expect(open.options?.kind == .highlighter)
        tools.tap(.hand)
        open.showOptions(in: tools)
        #expect(open.options == nil)
    }

    @Test func eachToolsPanelHoldsItsOwnChoices() {
        #expect(ToolKind.ballPen.options == [.width, .colour, .line, .smoothing, .save])
        #expect(ToolKind.fountainPen.options == ToolKind.ballPen.options)
        #expect(ToolKind.pencil.options == [.width, .colour])
        #expect(ToolKind.highlighter.options == [.width, .colour, .opacity, .line, .alwaysStraight, .followsText])
        #expect(ToolKind.eraser.options == [.eraserMode, .width, .onlyMarker, .backToPen])
        #expect(ToolKind.lasso.options == [.loop] && ToolKind.hand.options.isEmpty)
        // A choice that has nothing to choose for the figure in hand is not shown.
        var shapes = ToolKind.shapes.defaultStyle
        func shown(_ figure: Figure) -> [ToolOption] {
            shapes.figure = figure
            return ToolKind.shapes.options.filter(shapes.shows)
        }
        #expect(shown(.line) == [.figure, .width, .colour, .line])
        #expect(shown(.arrow) == [.figure, .heads, .width, .colour, .line])
        #expect(shown(.connector) == [.figure, .route, .heads, .width, .colour, .line])
        #expect(shown(.star) == [.figure, .width, .colour, .line, .fill])
        #expect(shown(.polygon) == [.figure, .sides, .width, .colour, .line, .fill])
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
        #expect(names == ["עט כדורי", "עט נובע", "עיפרון", "מרקר", "מחק", "לאסו", "צורות", "סרט כיסוי", "לייזר", "יד"])
        let labels = names + LineStyle.allCases.map(\.name) + Smoothing.allCases.map(\.name) + EraserMode.allCases.map(\.name)
            + ToolBarDock.allCases.map(\.moveName) + [ToolWords.width, ToolWords.colour, ToolWords.line, ToolWords.smoothing, ToolWords.opacity,
                                                      ToolWords.alwaysStraight, ToolWords.backToPen, ToolWords.savePen, ToolWords.penSaved,
                                                      ToolWords.pensFull, ToolWords.savedPens, ToolWords.remove, ToolWords.ruler, ToolWords.settings,
                                                      ToolWords.more, ToolWords.undo, ToolWords.redo, ToolWords.otherColour, ToolWords.size, ToolWords.eraserMode, ToolWords.savedPen,
                                                      ToolWords.figure, ToolWords.sides, ToolWords.route, ToolWords.start, ToolWords.end, ToolWords.swap, ToolWords.fill,
                                                      ToolWords.noFill, ToolWords.outlined, ToolWords.pattern, ToolWords.trail, ToolWords.dot, ToolWords.coverAll,
                                                      ToolWords.openAll, ToolWords.addColour, ToolWords.editColour, ToolWords.ownColours, ToolWords.arrange]
        for label in labels {
            #expect(!label.isEmpty && label.count <= 24, "\(label)")
            #expect(!label.hasSuffix(".") && !label.contains("!"), "\(label)")
        }
        #expect(Set(labels).count == labels.count) // no two controls share a name
    }
}
