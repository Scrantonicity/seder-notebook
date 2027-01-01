import Foundation
import PencilKit
import Testing
@testable import SederNotebook
#if canImport(UIKit)
import UIKit
#endif

/// The writing tools: what is in hand, what each tool is set to, and that all of it is there
/// the next time, for the notebook it was left in.
@MainActor
struct ToolStateTests {
    /// Settings of this test's own, as an iPad that never ran the app has them.
    let defaults: UserDefaults = {
        _ = macTestHostHasBundleID
        let name = "tools-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }()

    /// What is kept under a key, as the JSON it is.
    private func kept(_ key: String) throws -> [String: Any] {
        let data = try #require(defaults.data(forKey: key))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func keep(_ value: Any, version: Int = 1, under key: String) throws {
        defaults.set(try JSONSerialization.data(withJSONObject: ["version": version, "value": value]), forKey: key)
    }

    // MARK: As it starts

    @Test func theToolsStartAsAStudentExpectsThem() {
        let tools = ToolState(defaults: defaults)
        #expect(tools.tool == .ballPen && tools.before == .ballPen)
        #expect(ToolKind.allCases == [.ballPen, .fountainPen, .calligraphy, .pencil, .highlighter, .eraser, .lasso, .shapes, .tape, .laser, .hand])

        // Three widths for everything that draws or erases, thin to thick, each one the tool can have.
        for kind in ToolKind.allCases where kind != .lasso && kind != .hand {
            #expect(kind.widths.count == 3 && kind.widths == kind.widths.sorted(), "\(kind)")
            #expect(kind.widths.allSatisfy { kind.widthRange.contains($0) }, "\(kind): \(kind.widths) in \(kind.widthRange)")
            // And more of them one after the other, the three among them.
            #expect((kind == .eraser || kind.allWidths.count >= 6) && kind.allWidths == kind.allWidths.sorted() && Set(kind.widths).isSubset(of: kind.allWidths), "\(kind)")
            #expect(kind.allWidths.allSatisfy { kind.widthRange.contains($0) }, "\(kind)")
        }
        // Eight colours for the pens, the pencil and the highlighter, and sixteen ready for any row.
        #expect(ToolKind.ballPen.colours.count == 8 && ToolKind.fountainPen.colours.count == 8 && ToolKind.pencil.colours.count == 8)
        #expect(ToolKind.highlighter.colours.count == 8 && ToolKind.readyColours.count == 16 && ToolKind.ballPen.allWidths.count >= 10)
        #expect(ToolKind.eraser.colours.isEmpty && ToolKind.lasso.colours.isEmpty && ToolKind.lasso.widths.isEmpty)

        // A black pen of middle width, steadied a little.
        for pen in [ToolKind.ballPen, .fountainPen] {
            let style = tools.style(of: pen)
            #expect(style.ink(of: pen) == [0, 0, 0, 1] && style.width == 1 && style.width(of: pen) == pen.widths[1])
            #expect(style.smoothing == .low && style.line == .solid && style.opacity == 1)
        }
        // A thin graphite pencil.
        let pencil = tools.style(of: .pencil)
        #expect(pencil.ink(of: .pencil) == ToolKind.penColours[4] && pencil.width(of: .pencil) == ToolKind.pencil.widths[0])
        #expect(pencil.smoothing == .low)
        // A yellow highlighter that follows the hand.
        let highlighter = tools.style(of: .highlighter)
        #expect(highlighter.ink(of: .highlighter) == ToolKind.highlighterColours[0] && highlighter.width == 1)
        #expect(!highlighter.alwaysStraight && highlighter.smoothing == .low)
        // Each tool that can be steadied is, a little; what cannot be is not.
        for kind in ToolKind.allCases { #expect(kind.defaultStyle.smoothing == (kind.options.contains(.smoothing) ? .low : .off), "\(kind)") }
        // An eraser of middle size that takes whole strokes and then gives the pen back.
        let eraser = tools.style(of: .eraser)
        #expect(eraser.eraser == .whole && eraser.width == 1 && eraser.backToPen)
        // Holding the pencil still straightens, after six tenths of a second.
        #expect(tools.snapsOnHold && tools.dwell == 0.6 && tools.hold == 0.6)
        #expect(tools.ownColours.isEmpty && tools.savedPens.isEmpty)
        // Nothing is written until the student changes something.
        for key in [ToolState.stylesKey, ToolState.notebooksKey, ToolState.ownColoursKey, ToolState.holdKey, Favourites.key] {
            #expect(defaults.object(forKey: key) == nil, "\(key)")
        }
    }

    @Test func everyToolWritesWithAnInkOfTheOldestSystemTheAppRunsOn() {
        // Pen, pencil and marker are as old as PencilKit; the fountain pen came with iPadOS 17. The nib is newer, and is
        // shown only where there is one.
        #expect(ToolKind.allCases.filter { $0 != .calligraphy }.map { $0.inkType?.rawValue } == ["com.apple.ink.pen", "com.apple.ink.fountainpen", "com.apple.ink.pencil", "com.apple.ink.marker"] + Array(repeating: nil, count: 6))
        for kind in ToolKind.allCases {
            #expect(kind.inkType.map { ToolKind(inkType: $0.rawValue) } ?? kind == kind)
        }
        #expect(ToolKind(inkType: "com.apple.ink.monoline") == .ballPen)
        #expect(ToolKind(inkType: "com.apple.ink.not-yet") == .ballPen)
    }

    // MARK: Taps

    @Test func aTapTakesAToolAndASecondTapOpensItsOptions() {
        let tools = ToolState(defaults: defaults)
        #expect(tools.tap(.ballPen)) // in hand from the start
        #expect(!tools.tap(.highlighter))
        #expect(tools.tool == .highlighter && tools.before == .ballPen)
        #expect(tools.tap(.highlighter))
        #expect(tools.tool == .highlighter && tools.before == .ballPen) // a second tap changes nothing
        #expect(!tools.tap(.lasso))
        #expect(tools.tap(.lasso))
        #expect(tools.tool == .lasso && tools.before == .highlighter)
    }

    @Test func oneSteadyingForAllThePensLeavesThoseWithTheirOwnUnlessAsked() {
        let tools = ToolState(defaults: defaults)
        #expect(tools.steadying == .low && !tools.hasOwnSteadying)
        tools.setSteadying(.off, resets: false)
        #expect(tools.style(of: .ballPen).smoothing == .off && tools.style(of: .pencil).smoothing == .off)
        #expect(!tools.hasOwnSteadying)
        tools.style.smoothing = .high // the ball pen is in hand
        #expect(tools.hasOwnSteadying)
        tools.setSteadying(.medium, resets: false)
        #expect(tools.style(of: .ballPen).smoothing == .high && tools.style(of: .highlighter).smoothing == .medium)
        tools.setSteadying(.medium, resets: true)
        #expect(tools.style(of: .ballPen).smoothing == .medium)
        // As it was left, at the next launch; what is not a pen has none.
        let again = ToolState(defaults: defaults)
        #expect(again.steadying == .medium && again.style(of: .pencil).smoothing == .medium && again.style(of: .shapes).smoothing == .off)
    }

    /// A little steadying is where a student starts. One who wrote before it was has what was kept
    /// then: a pen that is not steadied may be the student's choice, and nothing kept tells that it is not.
    @Test func aSteadyingThatWasKeptStaysAndOneThatNeverWasIsLow() throws {
        try keep(["ballPen": ["smoothing": "off"], "fountainPen": ["smoothing": "high"], "pencil": ["width": 1]], under: ToolState.stylesKey)
        let before = ToolState(defaults: defaults)
        #expect(before.style(of: .ballPen).smoothing == .off && before.style(of: .fountainPen).smoothing == .high)
        #expect(before.style(of: .pencil).smoothing == .low) // kept by a build that had no steadying
        #expect(before.steadying == .off) // what all of them had then
        before.chooseColour(3)
        #expect(ToolState(defaults: defaults).style(of: .ballPen).smoothing == .off && ToolState(defaults: defaults).steadying == .off)

        // A student who starts now, and chooses another colour: the pens are as they came.
        for key in [ToolState.stylesKey, ToolState.copiesKey, ToolState.steadyingKey] { defaults.removeObject(forKey: key) }
        ToolState(defaults: defaults).chooseColour(3)
        let new = ToolState(defaults: defaults)
        #expect(new.style.colour == 3 && new.style.smoothing == .low && new.steadying == .low && !new.hasOwnSteadying)
        // Turned off in one pen, it stays off.
        new.style.smoothing = .off
        #expect(ToolState(defaults: defaults).style.smoothing == .off && ToolState(defaults: defaults).style(of: .pencil).smoothing == .low)
    }

    /// The slider goes from stop to stop: where the knob stands is the width it gives, each number of
    /// the pen that a student remembers is there, and each stop is a thicker line than the one before.
    @Test func theSliderGoesFromStopToStop() {
        for kind in ToolKind.allCases where !kind.widths.isEmpty {
            let all = kind.allWidths
            #expect(kind.width(at: 0) == all.first && kind.width(at: 1) == all.last && kind.width(at: 7) == all.last, "\(kind)")
            for width in all { #expect(kind.width(at: kind.sliding(width)) == width, "\(kind) \(width)") }
            let some = stride(from: 0.0, through: 1, by: 0.01).map(kind.width(at:))
            #expect(some == some.sorted() && Set(some) == Set(all), "\(kind)")
            for (thin, thick) in zip(all, all.dropFirst()) {
                #expect(kind.stop(after: thin, up: true) == thick && kind.stop(after: thick, up: false) == thin, "\(kind)")
            }
            #expect(kind.stop(after: all[all.count - 1], up: true) == all.last && kind.stop(after: all[0], up: false) == all.first, "\(kind)")
        }
        #expect(Set([0.3, 0.5, 1, 2, 3, 4, 5, 6]).isSubset(of: ToolKind.ballPen.allWidths))
        // A width from an earlier build stands between two stops, and goes to the next one.
        #expect(ToolKind.ballPen.stop(after: 2.7, up: true) == 3 && ToolKind.ballPen.stop(after: 2.7, up: false) == 2)
        #expect(ToolKind.ballPen.sliding(0.1) == 0 && ToolKind.ballPen.sliding(900) == 1)
    }

    @Test func aWidthAndAColourAreChosenForTheToolInHandAlone() {
        let tools = ToolState(defaults: defaults)
        tools.chooseWidth(2)
        tools.chooseColour(5)
        #expect(tools.style.width == 2 && tools.style.width(of: .ballPen) == ToolKind.ballPen.widths[2])
        #expect(tools.style.ink(of: .ballPen) == ToolKind.penColours[5])
        #expect(tools.style(of: .fountainPen) == ToolKind.fountainPen.defaultStyle)
        // What the tool does not have is not chosen.
        tools.chooseWidth(3)
        tools.chooseWidth(-1)
        tools.chooseColour(8)
        #expect(tools.style.width == 2 && tools.style.colour == 5)

        // The slider sets the chosen one of the three, within what the ink allows, and it stays so.
        tools.setWidth(3.3)
        #expect(tools.style.width(of: .ballPen) == 3.3 && tools.style.width == 2 && tools.style.widths(of: .ballPen) == [1, 3, 3.3])
        tools.setWidth(500)
        #expect(tools.style.width(of: .ballPen) == ToolKind.ballPen.widthRange.upperBound)
        tools.setWidth(.nan)
        #expect(tools.style.width(of: .ballPen) == ToolKind.ballPen.widthRange.upperBound)
        tools.chooseWidth(0)
        #expect(tools.style.width(of: .ballPen) == ToolKind.ballPen.widths[0])
        tools.chooseWidth(2)
        #expect(tools.style.width(of: .ballPen) == ToolKind.ballPen.widthRange.upperBound)
        #expect(ToolState(defaults: defaults).style(of: .ballPen) == tools.style)

        // The highlighter has its own row and its own choices.
        tools.tap(.highlighter)
        tools.chooseColour(5)
        tools.chooseColour(8) // it has eight
        #expect(tools.style.ink(of: .highlighter) == ToolKind.highlighterColours[5])
        tools.style.opacity = 0.5
        tools.style.alwaysStraight = true
        #expect(tools.style.ink(of: .highlighter)[3] == 0.5 && tools.style(of: .highlighter).alwaysStraight)
        tools.style.opacity = 0 // ink nobody can see is not offered
        #expect(tools.style.opacity == 0.1)
        #expect(tools.style(of: .ballPen).opacity == 1 && tools.style(of: .ballPen).colour == 5)

        // The eraser's sizes are its widths; the lasso has neither.
        tools.tap(.eraser)
        tools.chooseWidth(2)
        tools.style.eraser = .part
        #expect(tools.style.width(of: .eraser) == ToolKind.eraser.widths[2] && tools.style(of: .eraser).eraser == .part)
        tools.setColour([1, 0, 0])
        #expect(tools.style.customColour == nil && tools.style.row == nil)
        tools.tap(.lasso)
        tools.chooseWidth(0)
        tools.setWidth(4)
        tools.chooseColour(0)
        #expect(tools.style == ToolKind.lasso.defaultStyle)
    }

    @Test func aColourTakesThePlaceOfTheChosenOneInTheRow() {
        let tools = ToolState(defaults: defaults)
        tools.chooseColour(2)
        tools.setColour([0.2, 0.4, 0.6])
        #expect(tools.style.ink(of: .ballPen) == [0.2, 0.4, 0.6, 1]) // without an alpha it is solid
        #expect(tools.style.colour == 2 && tools.style.colours(of: .ballPen).count == 8 && tools.style.colours(of: .ballPen)[1] == ToolKind.penColours[1])
        // One that stands in the row already is chosen there, and what is not a colour is not taken.
        tools.setColour(ToolKind.penColours[4])
        #expect(tools.style.colour == 4)
        tools.setColour([1, 0])
        tools.setColour([1, .nan, 0])
        #expect(tools.style.colour == 4 && tools.style.colours(of: .ballPen)[4] == ToolKind.penColours[4])
        // The other tools' rows are their own, and a row goes back to how it came.
        #expect(tools.style(of: .pencil).row == nil)
        tools.resetColours()
        #expect(tools.style.colours(of: .ballPen) == ToolKind.penColours)
        // One more in the row, up to eight: a ready one that is not in it.
        tools.addColour()
        #expect(tools.style.row == nil)
        tools.removeColour(0)
        tools.addColour()
        #expect(tools.style.colour == 7 && ToolKind.readyColours.contains(tools.style.ink(of: .ballPen)))
    }

    @Test func theColoursTheStudentMadeAreEveryToolsUpToFortyEight() {
        let tools = ToolState(defaults: defaults)
        func colour(_ i: Int) -> [CGFloat] { [CGFloat(i) / 100, 0.25, 0.75, 1] }
        for i in 1...48 { tools.keepColour(colour(i)) }
        #expect(tools.ownColours == (1...48).map(colour))
        tools.keepColour(colour(5)) // it is there
        tools.keepColour([1, 0])
        #expect(tools.ownColours.count == 48)
        tools.keepColour(colour(49)) // the first makes room
        #expect(tools.ownColours == (2...49).map(colour))
        tools.keepColour(colour(60), at: 0)
        tools.forgetColour(at: 1)
        tools.forgetColour(at: 99)
        #expect(tools.ownColours == [colour(60)] + (4...49).map(colour))
        let kept = ToolState(defaults: defaults).ownColours
        #expect(kept.count == 47 && zip(kept, tools.ownColours).allSatisfy { zip($0, $1).allSatisfy { abs($0 - $1) < 0.0001 } })
    }

    /// The row of the pens' colours stood in another order until version 2. What was blue stays blue.
    @Test func theColourInHandIsTheSameAfterTheRowChangedItsOrder() throws {
        let (notebook, mine) = (UUID(), UUID())
        try keep(["ballPen": ["colour": 2], "pencil": ["colour": 1], "highlighter": ["colour": 2],
                  "fountainPen": ["colour": 2, "row": [[1, 0, 0, 1], [0, 1, 0, 1], [0, 0, 1, 1]]]], version: 1, under: ToolState.stylesKey)
        try keep([notebook.uuidString: ["tool": "ballPen", "before": "pencil", "width": 1, "colour": 3],
                  mine.uuidString: ["tool": "fountainPen", "before": "pencil", "width": 1, "colour": 1]], version: 1, under: ToolState.notebooksKey)
        let (blue, red, graphite) = (ToolKind.penColours[1], ToolKind.penColours[2], ToolKind.penColours[4])
        let tools = ToolState(defaults: defaults)
        #expect(tools.style(of: .ballPen).ink(of: .ballPen) == blue && tools.style(of: .pencil).ink(of: .pencil) == graphite)
        #expect(tools.style(of: .highlighter).colour == 2 && tools.style(of: .fountainPen).ink(of: .fountainPen) == [0, 0, 1, 1])
        #expect(ToolState(defaults: defaults, notebook: notebook).style.ink(of: .ballPen) == red)
        #expect(ToolState(defaults: defaults, notebook: mine).style.ink(of: .fountainPen) == [0, 1, 0, 1])
        // Once: read again, nothing moves.
        #expect(ToolState(defaults: defaults).style(of: .ballPen).ink(of: .ballPen) == blue)
        #expect(ToolState(defaults: defaults, notebook: notebook).style.ink(of: .ballPen) == red)
    }

    /// A line of one width from end to end is another ink, and only the ball pen's.
    @Test func aPenCanDrawOneWidthAllAlong() {
        let tools = ToolState(defaults: defaults)
        #expect(tools.style.penLine == .pressed && tools.style.ink(for: .ballPen) == .pen)
        tools.style.penLine = .even
        #expect(tools.style.line == .solid && tools.style.ink(for: .ballPen) == .monoline && tools.style.ink(for: .fountainPen) == .fountainPen)
        #expect(tools.savePen())
        let saved = tools.savedPens[0]
        tools.style.penLine = .dashed
        #expect(tools.style.line == .dashed && tools.style.ink(for: .ballPen) == .pen)
        tools.style.penLine = .pressed
        tools.take(saved)
        #expect(tools.style.penLine == .even && tools.pen == saved)
    }

    // MARK: The eraser and the pencil's double tap

    @Test func liftingAfterErasingGivesThePenBackUnlessTheEraserIsToStay() {
        let tools = ToolState(defaults: defaults)
        #expect(tools.liftedAfterErasing() == nil) // lifting a pen is not lifting an eraser
        tools.tap(.pencil)
        tools.tap(.eraser)
        #expect(tools.liftedAfterErasing() == .pencil && tools.returns == 1)
        #expect(tools.tool == .pencil && tools.before == .eraser)
        tools.tap(.eraser)
        tools.style.backToPen = false
        #expect(tools.liftedAfterErasing() == nil && tools.returns == 1) // the switch is off
        #expect(tools.tool == .eraser)
        tools.tap(.pencil)
        #expect(tools.liftedAfterErasing() == nil)
        #expect(tools.tool == .pencil)
    }

    /// "Back to my pen" gives a pen, also when the eraser was taken after the lasso.
    @Test func afterErasingALassoIsNotThePenThatComesBack() {
        let tools = ToolState(defaults: defaults)
        tools.tap(.lasso)
        tools.tap(.eraser)
        #expect(tools.liftedAfterErasing() == .ballPen)
        #expect(tools.tool == .ballPen)
    }

    // MARK: Held by a view

    /// SwiftUI makes a view's first value each time it makes the view. While the tools of that
    /// notebook are held they are given again; else they are read as they were left.
    @Test func whileAViewHoldsTheToolsTheyAreNotReadAgain() {
        let notebook = UUID()
        var held: ToolState? = ToolState.held(defaults: defaults, notebook: notebook)
        #expect(ToolState.held(defaults: defaults, notebook: notebook) === held)
        held?.tap(.highlighter)
        #expect(ToolState.held(defaults: defaults, notebook: notebook).tool == .highlighter)
        #expect(ToolState.held(defaults: defaults, notebook: UUID()) !== held) // another notebook's are its own
        held = nil
        #expect(ToolState.held(defaults: defaults, notebook: notebook).tool == .highlighter)
    }

    #if canImport(UIKit)
    // MARK: Dark paper

    /// The colour the ink of the tool in hand has on the page, as PencilKit draws it.
    private func drawnInk(_ tools: ToolState) throws -> [CGFloat] {
        let ink = try #require(ToolState.canvasTool(tools.tool, tools.style) as? PKInkingTool)
        let colour = tools.darkPaper ? PKInkingTool.convertColor(ink.color, from: .light, to: .dark) : ink.color
        var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        colour.getRed(&red, green: &green, blue: &blue, alpha: nil)
        return [red, green, blue]
    }

    private func near(_ one: [CGFloat], _ other: [CGFloat], by gap: CGFloat = 0.03) -> Bool {
        zip(one, other).allSatisfy { abs($0 - $1) <= gap }
    }

    @Test func aColourPickedOnDarkPaperIsTheColourThatIsDrawn() throws {
        let tools = ToolState(defaults: defaults)
        for dark in [false, true] {
            tools.darkPaper = dark
            for picked: [CGFloat] in [[1, 1, 1, 1], [1, 1, 0.7, 1], [0.2, 0.4, 0.9, 1], [0.9, 0.2, 0.2, 1]] {
                tools.setColour(tools.kept(picked))
                let drawn = try drawnInk(tools)
                #expect(near(drawn, picked), "dark \(dark): \(picked) is drawn \(drawn)")
                // And its swatch among the student's own colours is that colour.
                tools.keepColour(tools.kept(picked))
                #expect(tools.ownColours.contains { near(tools.shown($0), picked) })
            }
        }
    }

    @Test func aSwatchShowsTheColourTheInkWillHaveOnThePaper() throws {
        let tools = ToolState(defaults: defaults)
        let black = ToolKind.ballPen.colours[0]
        #expect(tools.shown(black) == black && tools.kept(black) == black) // light paper: as it is
        tools.darkPaper = true
        #expect(near(tools.shown(black), [1, 1, 1])) // black ink reads as white there
        #expect(tools.shown([0, 0, 0, 0.4]).count == 4 && tools.shown([0, 0, 0, 0.4]).last == 0.4)
        for kind in [ToolKind.ballPen, .fountainPen, .pencil, .highlighter] {
            for index in kind.colours.indices {
                tools.tap(kind)
                tools.chooseColour(index)
                let drawn = try drawnInk(tools)
                #expect(near(drawn, tools.shown(kind.colours[index])), "\(kind) \(index)")
            }
        }
    }
    #endif

    @Test func aDoubleTapSwitchesToTheEraserOrToTheLastTool() {
        let tools = ToolState(defaults: defaults)
        tools.tap(.highlighter)
        #expect(tools.doubleTapForEraser() == .eraser)
        #expect(tools.tool == .eraser && tools.before == .highlighter)
        #expect(tools.doubleTapForEraser() == .highlighter)
        #expect(tools.doubleTapForEraser() == .eraser)

        tools.tap(.ballPen)
        #expect(tools.doubleTapForLastTool() == .eraser)
        #expect(tools.doubleTapForLastTool() == .ballPen)
        #expect(tools.before == .eraser)
        // With nothing before it, the tool in hand stays.
        let fresh = ToolState(defaults: defaults)
        #expect(fresh.doubleTapForLastTool() == .ballPen)
    }

    // MARK: The next time

    @Test func theChoicesAreThereTheNextTimeUnderOneKeyEach() throws {
        let tools = ToolState(defaults: defaults)
        tools.chooseWidth(2)
        tools.style.line = .dashed
        tools.style.smoothing = .high
        tools.tap(.eraser)
        tools.style.eraser = .part
        tools.style.backToPen = false
        tools.tap(.fountainPen)
        tools.setColour([0.1, 0.2, 0.3, 1])
        tools.keepColour([0.1, 0.2, 0.3, 1])
        tools.snapsOnHold = false
        tools.setDwell(0.45)

        let again = ToolState(defaults: defaults)
        #expect(again.styles == tools.styles)
        #expect(again.style(of: .ballPen).line == .dashed && again.style(of: .ballPen).smoothing == .high && again.style(of: .ballPen).width == 2)
        #expect(again.style(of: .eraser).eraser == .part && !again.style(of: .eraser).backToPen)
        #expect(again.style(of: .fountainPen).ink(of: .fountainPen) == [0.1, 0.2, 0.3, 1])
        #expect(again.ownColours == [[0.1, 0.2, 0.3, 1]])
        #expect(!again.snapsOnHold && again.dwell == 0.45 && again.hold == nil)
        // Outside a notebook nothing says which tool was in hand.
        #expect(again.tool == .ballPen)

        // Each concern under its own key, each with the version of its shape.
        for key in [ToolState.stylesKey, ToolState.ownColoursKey, ToolState.holdKey] {
            #expect(try kept(key)["version"] as? Int == ToolState.version, "\(key)")
            #expect(try kept(key)["value"] != nil, "\(key)")
        }
        #expect(defaults.object(forKey: ToolState.notebooksKey) == nil)
        #expect(Set((try kept(ToolState.stylesKey)["value"] as? [String: Any] ?? [:]).keys) == Set(ToolKind.allCases.map(\.rawValue)))
    }

    @Test func theTimeToHoldStaysWithinItsLimits() {
        let tools = ToolState(defaults: defaults)
        tools.setDwell(0.1)
        #expect(tools.dwell == 0.3)
        tools.setDwell(5)
        #expect(tools.dwell == 1 && tools.hold == 1)
        tools.setDwell(.nan)
        #expect(tools.dwell == 0.6)
        tools.snapsOnHold = false
        #expect(tools.hold == nil && ToolState(defaults: defaults).hold == nil)
        tools.snapsOnHold = true
        #expect(ToolState(defaults: defaults).hold == 0.6)
    }

    @Test func eachNotebookRemembersTheToolThatWasInHandInIt() throws {
        let (statistics, algebra) = (UUID(), UUID())
        let first = ToolState(defaults: defaults, notebook: statistics)
        first.tap(.fountainPen)
        first.chooseColour(2) // red
        first.chooseWidth(0)

        // Another notebook starts with the ball pen; what was set for a tool is set everywhere.
        let second = ToolState(defaults: defaults, notebook: algebra)
        #expect(second.tool == .ballPen && second.before == .ballPen)
        #expect(second.style(of: .fountainPen).colour == 2)
        second.tap(.fountainPen)
        second.chooseColour(3) // green, here
        second.chooseWidth(2)
        second.tap(.highlighter)
        second.tap(.eraser)

        // Back in the first: its tool, in its colour and width, though the pen was green since.
        let back = ToolState(defaults: defaults, notebook: statistics)
        #expect(back.tool == .fountainPen && back.before == .ballPen)
        #expect(back.style.colour == 2 && back.style.width == 0 && back.style.customWidth == nil)
        #expect(back.style.ink(of: .fountainPen) == ToolKind.penColours[2])
        let there = ToolState(defaults: defaults, notebook: algebra)
        #expect(there.tool == .eraser && there.before == .highlighter)
        // A notebook never written in, and no notebook at all, start with the ball pen.
        #expect(ToolState(defaults: defaults, notebook: UUID()).tool == .ballPen)
        #expect(ToolState(defaults: defaults).tool == .ballPen)

        let records = try #require(try kept(ToolState.notebooksKey)["value"] as? [String: Any])
        #expect(Set(records.keys) == [statistics.uuidString, algebra.uuidString])
        #expect(try kept(ToolState.notebooksKey)["version"] as? Int == ToolState.version)
    }

    // MARK: Values of another build

    @Test func aValueWithoutAChoiceThisBuildHasTakesTheToolsOwn() throws {
        // As a build before line styles, smoothing and the eraser's switch would have kept them,
        // with a choice this build does not know of.
        try keep(["ballPen": ["width": 2, "colour": 3, "opacity": 1], "highlighter": ["colour": 4, "glitter": true], "eraser": ["eraser": "part"]],
                 under: ToolState.stylesKey)
        let tools = ToolState(defaults: defaults)
        let pen = tools.style(of: .ballPen)
        #expect(pen.width == 2 && pen.colour == 2 && pen.smoothing == .low && pen.line == .solid && !pen.alwaysStraight)
        #expect(tools.style(of: .highlighter).colour == 4 && tools.style(of: .highlighter).smoothing == .low)
        #expect(tools.style(of: .eraser).eraser == .part && tools.style(of: .eraser).width == 1)
        #expect(tools.style(of: .pencil) == ToolKind.pencil.defaultStyle) // a tool it does not hold
    }

    @Test func aValueThisBuildCannotReadLosesNothingElse() throws {
        // A later build's value: a higher version, a tool and a smoothing that are not known here.
        try keep(["ballPen": ["smoothing": "extreme", "width": 2], "fountainPen": ["width": 0, "line": "dotted"], "brush": ["width": 1],
                  "pencil": ["width": 9, "colour": -4, "opacity": 7, "customWidth": -1, "customColour": [1]], "eraser": "big"],
                 version: 3, under: ToolState.stylesKey)
        try keep([[0.5, 0.5, 0.5, 1], [1], "red", [0.1, 0.2, 0.3]], under: ToolState.ownColoursKey)
        try keep(["on": "yes", "dwell": 30], under: ToolState.holdKey)
        let notebook = UUID()
        try keep([notebook.uuidString: ["tool": "brush", "before": "pencil", "colour": 99], UUID().uuidString: 7], under: ToolState.notebooksKey)

        let tools = ToolState(defaults: defaults, notebook: notebook)
        #expect(tools.style(of: .ballPen).width == 1 && tools.style(of: .ballPen).smoothing == .low) // one choice unreadable: the tool's own
        #expect(tools.style(of: .fountainPen).line == .dotted && tools.style(of: .fountainPen).width == 0)
        #expect(tools.style(of: .eraser) == ToolKind.eraser.defaultStyle)
        // What no tool has is brought back to what it has.
        let pencil = tools.style(of: .pencil)
        #expect(pencil.width == 2 && pencil.colour == 0 && pencil.opacity == 1 && pencil.customWidth == nil && pencil.customColour == nil)
        #expect(tools.ownColours.isEmpty) // a list with something that is no colour is no list
        #expect(tools.snapsOnHold && tools.dwell == 1)
        // A tool this build does not have is the ball pen, in a colour it has.
        #expect(tools.tool == .ballPen && tools.before == .pencil && tools.style.colour == 7)

        // What is not this at all is as nothing kept.
        for key in [ToolState.stylesKey, ToolState.notebooksKey, ToolState.ownColoursKey, ToolState.holdKey] {
            defaults.set(Data("not this".utf8), forKey: key)
        }
        let fresh = ToolState(defaults: defaults, notebook: notebook)
        #expect(fresh.styles == Dictionary(uniqueKeysWithValues: ToolKind.allCases.map { (ToolSlot($0), $0.defaultStyle) }))
        #expect(fresh.tool == .ballPen && fresh.ownColours.isEmpty && fresh.hold == 0.6)
        for key in [ToolState.stylesKey, ToolState.notebooksKey, ToolState.ownColoursKey, ToolState.holdKey] {
            defaults.set("text", forKey: key)
        }
        #expect(ToolState(defaults: defaults, notebook: notebook).styles == fresh.styles)
        // And the tools still work, and keep, from there.
        fresh.tap(.pencil)
        fresh.chooseWidth(2)
        #expect(ToolState(defaults: defaults, notebook: notebook).tool == .pencil)
        #expect(ToolState(defaults: defaults).style(of: .pencil).width == 2)
    }

    // MARK: Saved pens

    // MARK: The bar and the rows of colours

    @Test func theBarIsAsTheStudentArrangedIt() {
        let tools = ToolState(defaults: defaults)
        let nib = ToolKind.calligraphy.isHere ? slots(.calligraphy) : [] // iPadOS has its ink since 26
        #expect(tools.bar == ToolState.ownBar && tools.folded == slots(.fountainPen) + nib + slots(.tape, .laser, .hand) && tools.guest == nil)
        // A tool from behind the last key stands beside it from then on.
        tools.tap(.laser)
        tools.tap(.ballPen)
        #expect(tools.shown() == ToolState.ownBar + slots(.laser) && tools.away(most: 6) == slots(.fountainPen) + nib + slots(.tape, .laser, .hand))
        // Where fewer fit, the one in hand is among them.
        tools.tap(.laser)
        #expect(tools.shown(most: 5) == slots(.ballPen, .highlighter, .eraser, .pencil, .laser))
        #expect(tools.away(most: 5) == slots(.lasso, .shapes, .fountainPen) + nib + slots(.tape, .hand))
        tools.setBar(slots(.shapes, .laser, .ballPen))
        #expect(tools.shown() == slots(.shapes, .laser, .ballPen) && tools.guest == nil && tools.folded.count == 7 + nib.count)
        // Neither none nor one twice.
        tools.setBar([])
        tools.setBar(slots(.hand, .hand))
        #expect(tools.bar == slots(.shapes, .laser, .ballPen))
        let next = ToolState(defaults: defaults)
        #expect(next.bar == slots(.shapes, .laser, .ballPen) && ToolState.keptBar(in: defaults) == next.bar)
        // The tool in hand is folded away: it stays beside the last key while it is in hand.
        next.tap(.shapes)
        next.setBar(slots(.ballPen))
        #expect(next.shown() == slots(.ballPen, .shapes))
    }

    @Test func aToolsRowOfColoursIsTheStudentsUpToEight() {
        let tools = ToolState(defaults: defaults)
        tools.tap(.tape)
        for i in 0..<4 { #expect(tools.addColour([CGFloat(i) / 10, 0, 0, 1])) }
        #expect(!tools.addColour([0, 1, 1, 1]) && tools.style.colours(of: .tape).count == 8 && tools.style.colour == 7)
        tools.chooseColour(3)
        tools.changeColour(3, to: [0, 0.5, 0.5, 1])
        #expect(tools.style.ink(of: .tape) == [0, 0.5, 0.5, 1])
        // Another leaves the row: the one in hand is the same.
        tools.removeColour(0)
        #expect(tools.style.ink(of: .tape) == [0, 0.5, 0.5, 1] && tools.style.colours(of: .tape).count == 7)
        #expect(ToolState(defaults: defaults).style(of: .tape) == tools.style)
        for _ in 0..<9 { tools.removeColour(0) }
        #expect(tools.style.colours(of: .tape).count == 1)
        tools.resetColours()
        #expect(tools.style.colours(of: .tape) == ToolKind.tapeColours && tools.style.row == nil)
        // One that is there already is chosen and not added; the other tools' rows are their own.
        #expect(tools.addColour(ToolKind.tapeColours[2]) && tools.style.colour == 2 && tools.style.row == nil)
        #expect(tools.style(of: .ballPen).colours(of: .ballPen) == ToolKind.penColours)
    }

    @Test func aSavedPenComesBackToHandAsItWas() {
        let tools = ToolState(defaults: defaults)
        tools.tap(.fountainPen)
        tools.chooseColour(3)
        tools.setWidth(6.5)
        #expect(tools.style.widths(of: .fountainPen) == [2, 6.5, 8])
        tools.style.line = .dotted
        tools.style.smoothing = .medium
        let pen = FavouritePen(inkType: "com.apple.ink.fountainpen", colour: ToolKind.penColours[3], width: 6.5, line: .dotted, smoothing: .medium)
        #expect(tools.pen == pen)
        #expect(tools.savePen())
        #expect(tools.savedPens == [pen] && Favourites.load(from: defaults) == [pen])
        #expect(tools.savePen() && tools.savedPens == [pen]) // the same pen is not saved twice

        tools.tap(.highlighter)
        tools.chooseColour(2)
        tools.style.opacity = 0.5
        tools.style.smoothing = .low
        #expect(tools.savePen())
        let marker = FavouritePen(inkType: "com.apple.ink.marker", colour: [1, 0.5, 0.75, 0.5], width: 20, line: .solid, smoothing: .low)
        #expect(tools.savedPens == [pen, marker])
        // The eraser and the lasso are no pens.
        tools.tap(.eraser)
        #expect(tools.pen == nil && !tools.savePen())
        tools.tap(.lasso)
        #expect(tools.pen == nil && !tools.savePen() && tools.savedPens.count == 2)

        // The fountain pen is set to something else, and the saved one is taken.
        tools.tap(.fountainPen)
        tools.chooseColour(0)
        tools.setWidth(4)
        tools.style.line = .solid
        tools.tap(.ballPen)
        tools.take(pen)
        #expect(tools.tool == .fountainPen && tools.before == .ballPen && tools.pen == pen)
        #expect(tools.style.colour == 3 && tools.style.customColour == nil && tools.style.customWidth == 6.5)
        tools.take(marker)
        #expect(tools.tool == .highlighter && tools.pen == marker && tools.style.opacity == 0.5 && tools.style.width == 1)
        // A pen in a colour and a width of no row is that colour and that width.
        let own = FavouritePen(inkType: "com.apple.ink.pencil", colour: [0.3, 0.6, 0.9, 1], width: 5.5)
        tools.take(own)
        #expect(tools.tool == .pencil && tools.pen == own && tools.style.customColour == [0.3, 0.6, 0.9, 1])

        // They are there the next time, and one can be forgotten.
        let again = ToolState(defaults: defaults)
        #expect(again.savedPens == [pen, marker])
        again.forget(pen)
        #expect(again.savedPens == [marker] && Favourites.load(from: defaults) == [marker])
    }

    @Test func theRowOfSavedPensHoldsEight() {
        let tools = ToolState(defaults: defaults)
        for i in 1...8 {
            tools.setWidth(1 + CGFloat(i))
            #expect(tools.savePen())
        }
        tools.setWidth(12)
        #expect(!tools.savePen())
        #expect(tools.savedPens.count == 8 && tools.savedPens.map(\.width) == (1...8).map { 1 + CGFloat($0) })
    }

    @Test func aPenSavedBeforePensHadALineIsStillRead() throws {
        // The row as the build before this one wrote it: an ink, a colour, a width.
        defaults.set(Data(#"[{"inkType":"com.apple.ink.pen","colour":[0.05,0.33,0.8,1],"width":2.7},{"inkType":"com.apple.ink.monoline","colour":[1,0,0,1],"width":3,"line":"wavy","smoothing":"low"}]"#.utf8),
                     forKey: Favourites.key)
        let old = Favourites.load(from: defaults)
        #expect(old == [FavouritePen(inkType: "com.apple.ink.pen", colour: [0.05, 0.33, 0.8, 1], width: 2.7),
                        FavouritePen(inkType: "com.apple.ink.monoline", colour: [1, 0, 0, 1], width: 3, line: .solid, smoothing: .low)])
        #expect(old[0].line == .solid && old[0].smoothing == .off)

        let tools = ToolState(defaults: defaults)
        tools.tap(.pencil)
        tools.take(old[0])
        #expect(tools.tool == .ballPen && tools.style.colour == 1 && tools.style.width(of: .ballPen) == 2.7)
        #expect(tools.style.smoothing == .off) // it was saved from a pen that was not steadied
        // And a pen saved now is read back with its line and its smoothing.
        tools.style.line = .dashed
        #expect(tools.savePen())
        #expect(Favourites.load(from: defaults).last?.line == .dashed)
        #expect(Favourites.load(from: defaults).count == 3)
    }

    // MARK: The canvas' tool

    #if canImport(UIKit)
    private func components(_ colour: UIColor) -> [CGFloat] {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        colour.getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r, g, b, a].map { ($0 * 1000).rounded() / 1000 }
    }

    @Test func theCanvasDrawsWithTheToolInHand() throws {
        let tools = ToolState(defaults: defaults)
        let inks: [ToolKind: PKInkingTool.InkType] = [.ballPen: .pen, .fountainPen: .fountainPen, .pencil: .pencil, .highlighter: .marker]
        for (kind, ink) in inks {
            tools.tap(kind)
            for index in 0..<3 {
                tools.chooseWidth(index)
                tools.chooseColour(index + 1)
                let tool = try #require(tools.canvasTool as? PKInkingTool, "\(kind)")
                #expect(tool.inkType == ink)
                #expect(abs(tool.width - kind.widths[index]) < 0.001, "\(kind) width \(index): \(tool.width)")
                #expect(components(tool.color) == kind.colours[index + 1], "\(kind) colour \(index + 1)")
            }
            // A width past the ink's own is the ink's widest, and PencilKit takes it as given.
            tools.setWidth(10_000)
            let widest = try #require(tools.canvasTool as? PKInkingTool)
            #expect(widest.width == ink.validWidthRange.upperBound)
        }
        // The opacity is in the colour, and a picked colour is the colour.
        tools.tap(.highlighter)
        tools.setColour([0.2, 0.4, 0.6])
        tools.style.opacity = 0.4
        let faint = try #require(tools.canvasTool as? PKInkingTool)
        #expect(components(faint.color) == [0.2, 0.4, 0.6, 0.4])
    }

    @Test func theEraserTakesWholeStrokesOrWhatIsUnderIt() throws {
        let tools = ToolState(defaults: defaults)
        tools.tap(.eraser)
        let whole = try #require(tools.canvasTool as? PKEraserTool)
        #expect(whole.eraserType == .vector)
        tools.style.eraser = .part
        for index in 0..<3 {
            tools.chooseWidth(index)
            let eraser = try #require(tools.canvasTool as? PKEraserTool)
            #expect(eraser.eraserType == .fixedWidthBitmap)
            #expect(abs(eraser.width - ToolKind.eraser.widths[index]) < 0.001)
        }
        tools.tap(.lasso)
        #expect(tools.canvasTool is PKLassoTool)
        // Any tool with any style, without taking it in hand.
        #expect((ToolState.canvasTool(.pencil, ToolKind.pencil.defaultStyle) as? PKInkingTool)?.inkType == .pencil)
    }
    #endif
}
