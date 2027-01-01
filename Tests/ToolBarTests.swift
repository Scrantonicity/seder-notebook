import CoreGraphics
import Foundation
import Testing
#if canImport(UIKit)
import SwiftUI
#endif
@testable import SederNotebook

/// The box of writing tools: what stands in it at each width, where it docks, how much of the
/// page it keeps clear, and what a tap on a tool does.
@MainActor
struct ToolBarTests {
    private func tools() throws -> ToolState {
        let name = "tool-bar-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return ToolState(defaults: defaults, notebook: UUID())
    }

    /// The box over a page area `width` wide, with the three keys that put something on the page.
    private func box(_ width: CGFloat, _ dock: ToolBarDock = .top, height: CGFloat = 1000, tools: Int = ToolState.ownBar.count, adding: Int = 3) -> ToolBarLayout {
        ToolBarLayout(dock: dock.standing(in: width), size: CGSize(width: width, height: height), tools: tools, adding: adding)
    }

    @Test func theBoxShowsWhatFitsBesideTheKeysAtTheTop() {
        // An iPad either way up: all six tools, the keys that put something on the page, a tool from
        // the second page and the key that plays.
        for width: CGFloat in [1366, 1180, 820] {
            #expect(box(width).tools == 6 && box(width).adds == 3 && box(width).colours == 5, "\(width)")
            #expect(box(width, tools: 7, adding: 4).tools == 7 && box(width, tools: 7, adding: 4).adds == 4, "\(width)")
        }
        #expect(box(820).length == 433)
        // The notebook's name has room beside the box when the iPad lies on its side.
        #expect(ToolBarLayout.named(in: 1180, beside: box(1180, tools: 7, adding: 4).length) && !ToolBarLayout.named(in: 820, beside: box(820).length))
        #expect(ToolBarLayout.named(in: 820, beside: 0) && !ToolBarLayout.named(in: 320, beside: 0))
        // Half the screen: fewer tools, and the rest behind the arrow. The pen, the highlighter and
        // the eraser stay, and a recording that can be played changes nothing: its key waits there too.
        #expect(box(590) == box(590, adding: 4) && box(590).tools == 3 && box(590).adds == 3 && box(590).colours == 3)
        #expect(ToolState.ownBar.prefix(3).map(\.kind) == [.ballPen, .highlighter, .eraser])
        // A sliver: the box stands at the foot of the page, as wide as it.
        #expect(ToolBarDock.top.standing(in: 479) == .bottom && ToolBarDock.top.standing(in: 480) == .top)
        #expect(ToolBarDock.left.standing(in: 320) == .left)
        #expect(box(440).tools == 5 && box(440).adds == 3)
        #expect(box(320).tools == 5 && box(320).adds == 0)
    }

    @Test func theBoxIsNeverLongerThanItsRoom() {
        for dock in ToolBarDock.allCases {
            for width in stride(from: CGFloat(320), through: 1400, by: 7) {
                for (tools, adding) in [(1, 2), (6, 3), (7, 4), (12, 4)] {
                    let at = dock.standing(in: width), bar = box(width, dock, height: width, tools: tools, adding: adding)
                    let room = at.isSide ? width - ToolBarLayout.top - ToolBarLayout.margin : at == .bottom ? width - 2 * ToolBarLayout.margin
                        : width - 4 * ToolBarLayout.edge - ToolBarLayout.height - ToolBarLayout.capsule(4)
                    #expect(bar.length <= room, "\(dock) \(width) \(tools) \(adding)")
                    #expect(bar.tools >= 1 && bar.tools <= tools && bar.upright == at.isSide)
                }
            }
        }
    }

    /// The row of choices of the tool in hand: five colours and a key to the rest, and the three
    /// widths; for the eraser what it takes and its sizes; for the lasso how it goes around.
    @Test func theQuickStripHoldsTheFirstColoursAndTheWidthsOfTheToolInHand() throws {
        for kind in [ToolKind.ballPen, .fountainPen, .pencil, .highlighter] {
            #expect(kind.hasStrip && kind.defaultStyle.quickColours(of: kind) == min(5, kind.colours.count) && kind.defaultStyle.quickColours(of: kind, most: 3) == 3)
        }
        #expect(ToolKind.eraser.hasStrip && ToolKind.eraser.defaultStyle.quickColours(of: .eraser) == 0)
        #expect(ToolKind.lasso.hasStrip && !ToolKind.hand.hasStrip && ToolKind.lasso.defaultStyle.quickColours(of: .lasso) == 0)
        // The key to the rest wears the ring when the colour in hand is none of those in the row.
        let tools = try tools()
        #expect(!tools.style.usesOtherColour(of: .ballPen))
        tools.chooseColour(2)
        #expect(!tools.style.usesOtherColour(of: .ballPen))
        tools.chooseColour(3)
        #expect(tools.style.usesOtherColour(of: .ballPen, most: 3) && !tools.style.usesOtherColour(of: .ballPen))
        tools.chooseColour(0)
        tools.setColour([0.2, 0.4, 0.6, 1]) // in the place of the first
        #expect(!tools.style.usesOtherColour(of: .ballPen))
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

    /// Nothing is out of reach: what has no room on the first page of the box is on the next.
    @Test func theArrowTurnsTheBoxToTheRest() throws {
        let tools = try tools(), adding: [BarItem] = [.text, .insert, .record]
        let own = ToolState.ownBar.map(BarItem.tool), more: [BarItem] = [.window, .ruler, .arrange]
        #expect(box(820).pages(of: tools, adding: adding) == [own + adding, tools.folded.map(BarItem.tool) + more])
        for width: CGFloat in [320, 440, 590, 820, 1180] {
            let pages = box(width).pages(of: tools, adding: adding)
            #expect(Set(pages.joined()) == Set(ToolKind.allCases.map { BarItem.tool(ToolSlot($0)) } + adding + more), "\(width)")
            #expect(pages.allSatisfy { $0.count <= pages[0].count && !$0.isEmpty }, "\(width)")
            #expect(pages.joined().count == ToolKind.allCases.count + 6, "\(width)") // and none stands twice
        }
        var open = ToolBarOpen()
        open.showOptions(in: tools)
        open.turn(of: 2)
        #expect(open == ToolBarOpen(page: 1))
        // A tool of the second page comes to hand, and the box is back at the first, with it at the end of it.
        open.tap(ToolSlot(.laser), in: tools)
        #expect(open.page == 0 && tools.tool == .laser)
        #expect(box(820, tools: tools.shown().count).pages(of: tools, adding: adding)[0].last == .tool(ToolSlot(.laser)))
        open.turn(of: 2)
        open.turn(of: 2)
        #expect(open.page == 0)
    }

    /// The page can always be scrolled clear of what floats: the canvas leaves room for the keys at the
    /// top, and at the bottom for the box when it is docked there.
    @Test func theCanvasKeepsRoomForWhatFloatsOverIt() {
        #expect(ToolBarLayout.top == 64)
        #expect(ToolBarLayout.room(bars: true, dock: .top, safe: (0, 20)) == (top: 64, bottom: 0))
        #expect(ToolBarLayout.room(bars: true, dock: .right, safe: (24, 20)) == (top: 88, bottom: 0))
        // The canvas runs under the home indicator; the box stands above it.
        #expect(ToolBarLayout.room(bars: true, dock: .bottom, safe: (24, 20)) == (top: 88, bottom: 84))
        // Only the page: no room. Apple's tray: the keys at the top, and no box.
        #expect(ToolBarLayout.room(bars: false, dock: nil, safe: (24, 20)) == (top: 0, bottom: 0))
        #expect(ToolBarLayout.room(bars: true, dock: nil, safe: (0, 0)) == (top: 64, bottom: 0))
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
        open.panel = .all
        open.close()
        #expect(open == ToolBarOpen())
        // The pencil asks for the options of the tool in hand; the hand has none to show.
        open.showOptions(in: tools)
        #expect(open.options?.kind == .highlighter)
        tools.tap(.hand)
        open.showOptions(in: tools)
        #expect(open.options == nil)
    }

    /// The widths are in both: a key for each in the row, and the slider in the panel.
    @Test func whatHasAKeyInTheRowIsNotInThePanelAgain() {
        #expect(ToolKind.ballPen.panel == [.width, .line, .smoothing, .save])
        #expect(ToolKind.pencil.panel == [.width, .smoothing])
        #expect(ToolKind.eraser.panel == [.width, .onlyMarker, .backToPen])
        #expect(ToolKind.shapes.panel == [.sides, .route, .heads, .width, .colour, .line])
        for kind in ToolKind.allCases { #expect(Set(kind.panel.map { "\($0)" }).isDisjoint(with: kind.inRow.map { "\($0)" })) }
    }

    /// One tap takes each of the three widths, and its key is the chosen one. The slider changes the
    /// width of that key, also to one between the others or past them, and no other key looks chosen.
    @Test func eachWidthHasAKeyInTheRowAndTheSliderChangesTheChosenOne() throws {
        let tools = try tools()
        for kind in ToolKind.allCases where !kind.widths.isEmpty {
            tools.tap(kind)
            #expect(tools.style.widthKeys(of: kind) == [0, 1, 2] && kind.panel.contains(.width), "\(kind)")
            for key in [2, 0, 1] {
                tools.chooseWidth(key)
                #expect(tools.style.chosenWidth == key && tools.style.width(of: kind) == kind.widths[key], "\(kind)")
            }
            let dots = tools.style.widthDots(of: kind, most: 16) // each is told from the next, and has room
            #expect(dots[0] >= 3 && dots[1] >= dots[0] + 2 && dots[2] >= dots[1] + 2 && dots[2] <= 16.001, "\(kind): \(dots)")
        }
        tools.tap(.ballPen) // 1, 3 and 5, the middle one chosen
        tools.setWidth(4)
        #expect(tools.style.widths(of: .ballPen) == [1, 4, 5] && tools.style.chosenWidth == 1 && tools.style.widthKeys(of: .ballPen) == [0, 1, 2])
        // Past the thickest it stands after it, and is still the one in hand.
        tools.setWidth(8)
        #expect(tools.style.width(of: .ballPen) == 8 && tools.style.chosenWidth == 1 && tools.style.widthKeys(of: .ballPen) == [0, 2, 1])

        // A saved pen keeps a width of its own: no key is chosen until one is tapped.
        tools.take(FavouritePen(inkType: "com.apple.ink.pen", colour: ToolKind.penColours[0], width: 2.7))
        #expect(tools.style.chosenWidth == nil && abs(tools.style.width(of: .ballPen) - 2.7) < 0.01)
        tools.chooseWidth(0)
        #expect(tools.style.chosenWidth == 0 && tools.style.width(of: .ballPen) == 1)
        #expect(!ToolKind.eraser.defaultStyle.hasWidth(.eraser) && tools.style.hasWidth(.ballPen)) // whole strokes: no size
    }

    #if canImport(UIKit)
    /// The row stands in its box without scrolling: on the full width, half a screen wide, and at a side.
    @Test(arguments: [ToolKind.ballPen, .fountainPen, .pencil, .highlighter, .eraser, .lasso, .tape, .laser, .shapes]) func theRowOfAToolFitsItsBox(_ kind: ToolKind) throws {
        let tools = try tools()
        if tools.tool != kind { tools.tap(kind) }
        for (bar, upright) in [(box(820), false), (box(590), false), (box(1180, .right), true), (box(590), true)] {
            for text in [DynamicTypeSize.large, .accessibility5] {
                // What fits is as long as the keys are; what does not takes all it is given, and scrolls.
                let row = ToolStrip(tools: tools, canvas: CanvasHandle(), open: .constant(ToolBarOpen()), upright: upright, colours: bar.colours)
                    .environment(\.dynamicTypeSize, text)
                let host = UIHostingController(rootView: row.fixedSize())
                let size = host.sizeThatFits(in: CGSize(width: 5000, height: 5000)), long = upright ? size.height : size.width
                // The eraser and the lasso leave their words out where those have no room.
                print("MEASURE row of the \(kind), \(upright ? "upright" : "lying"), \(text): \(long) of \(bar.length)")
                if ![.eraser, .lasso].contains(kind) || upright { #expect(long <= bar.length, "\(kind), \(upright), \(text)") }
            }
        }
    }
    #endif

    /// Where all the figures stood in the row, its keys to the fill and the colour were pushed out of sight.
    @Test func theChosenFigureIsAlwaysInTheRow() {
        #expect(Figure.quick(5, with: .arrow) == [.line, .arrow, .rectangle, .ellipse, .triangle])
        #expect(Figure.quick(5, with: .star) == [.line, .arrow, .rectangle, .ellipse, .star])
        for figure in Figure.allCases { #expect(Figure.quick(3, with: figure).contains(figure) && Figure.quick(3, with: figure).count == 3) }
    }

    @Test func eachToolsPanelHoldsItsOwnChoices() {
        #expect(ToolKind.ballPen.options == [.width, .colour, .line, .smoothing, .save])
        #expect(ToolKind.fountainPen.options == ToolKind.ballPen.options)
        #expect(ToolKind.pencil.options == [.width, .colour, .smoothing])
        #expect(ToolKind.highlighter.options == [.width, .colour, .opacity, .line, .smoothing, .alwaysStraight, .followsText])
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
        #expect(names == ["עט כדורי", "עט נובע", "עט קליגרפיה", "עיפרון", "מרקר", "מחק", "לאסו", "צורות", "סרט כיסוי", "לייזר", "יד"])
        let labels = names + LineStyle.allCases.map(\.name) + Smoothing.allCases.map(\.name) + EraserMode.allCases.map(\.name)
            + ToolBarDock.allCases.map(\.moveName) + [ToolWords.width, ToolWords.colour, ToolWords.line, ToolWords.smoothing, ToolWords.opacity,
                                                      ToolWords.alwaysStraight, ToolWords.backToPen, ToolWords.savePen, ToolWords.penSaved,
                                                      ToolWords.pensFull, ToolWords.savedPens, ToolWords.remove, ToolWords.ruler, ToolWords.settings,
                                                      ToolWords.more, ToolWords.undo, ToolWords.redo, ToolWords.otherColour, ToolWords.size, ToolWords.eraserMode, ToolWords.savedPen,
                                                      ToolWords.figure, ToolWords.sides, ToolWords.route, ToolWords.start, ToolWords.end, ToolWords.swap, ToolWords.fill,
                                                      ToolWords.noFill, ToolWords.outlined, ToolWords.pattern, ToolWords.trail, ToolWords.dot, ToolWords.coverAll,
                                                      ToolWords.openAll, ToolWords.otherWidths, ToolWords.addColour, ToolWords.editColour, ToolWords.ownColours, ToolWords.arrange,
                                                      ToolWords.readyColours, ToolWords.myColours, ToolWords.newColour] + PenLine.allCases.prefix(2).map(\.name)
        for label in labels {
            #expect(!label.isEmpty && label.count <= 24, "\(label)")
            #expect(!label.hasSuffix(".") && !label.contains("!"), "\(label)")
        }
        #expect(Set(labels).count == labels.count) // no two controls share a name
    }
}
