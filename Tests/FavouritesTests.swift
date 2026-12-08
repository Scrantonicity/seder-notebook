import Foundation
import PencilKit
import Testing
@testable import SederNotebook
#if canImport(UIKit)
import UIKit
#endif

/// The pens the student saved: they are there after a relaunch, the row holds eight, and a
/// saved pen comes back as the pen it was.
@MainActor
struct FavouritesTests {
    /// Settings of this test's own, as an iPad that never ran the app has them.
    let defaults: UserDefaults = {
        let name = "favourites-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }()

    private func pen(_ i: Int) -> FavouritePen {
        FavouritePen(inkType: "com.apple.ink.pen", colour: [CGFloat(i) / 10, 0.2, 0.3, 1], width: CGFloat(2 + i))
    }

    @Test func aSavedPenIsThereTheNextTime() {
        #expect(Favourites.load(from: defaults).isEmpty)
        let marker = FavouritePen(inkType: "com.apple.ink.marker", colour: [1, 0.8, 0.1, 0.5], width: 14.5)
        #expect(Favourites.add(pen(1), in: defaults))
        #expect(Favourites.add(marker, in: defaults))
        #expect(Favourites.load(from: defaults) == [pen(1), marker])
        #expect(defaults.data(forKey: "tools.favourites") != nil) // under the one key

        // The same pen again is not a second pen.
        #expect(Favourites.add(pen(1), in: defaults))
        #expect(Favourites.load(from: defaults) == [pen(1), marker])
        Favourites.remove(pen(1), in: defaults)
        Favourites.remove(pen(7), in: defaults) // not in the row: nothing happens
        #expect(Favourites.load(from: defaults) == [marker])
    }

    @Test func theNinthPenIsRefusedAndTheRowIsUnchanged() {
        for i in 1...8 { #expect(Favourites.add(pen(i), in: defaults)) }
        let row = Favourites.load(from: defaults)
        #expect(row == (1...8).map(pen))

        #expect(!Favourites.add(pen(9), in: defaults))
        #expect(Favourites.load(from: defaults) == row)
        #expect(Favourites.add(pen(3), in: defaults)) // one that is in the row is still there
        #expect(Favourites.load(from: defaults) == row)

        // With one removed there is room again, at the end.
        Favourites.remove(pen(2), in: defaults)
        #expect(Favourites.add(pen(9), in: defaults))
        #expect(Favourites.load(from: defaults) == [1, 3, 4, 5, 6, 7, 8, 9].map(pen))
        // A longer row handed in whole is cut at eight.
        Favourites.save((1...12).map(pen), to: defaults)
        #expect(Favourites.load(from: defaults) == (1...8).map(pen))
    }

    @Test func whatIsNotARowOfPensIsAnEmptyRow() {
        defaults.set(Data("not pens".utf8), forKey: Favourites.key)
        #expect(Favourites.load(from: defaults).isEmpty)
        defaults.set("text", forKey: Favourites.key)
        #expect(Favourites.load(from: defaults).isEmpty)
        #expect(Favourites.add(pen(1), in: defaults))
        #expect(Favourites.load(from: defaults) == [pen(1)])
    }

    #if canImport(UIKit)
    @Test func aPenComesBackAsThePenItWas() throws {
        _ = macTestHostHasBundleID
        let colour = UIColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1)
        for type in [PKInkingTool.InkType.pen, .pencil, .marker, .monoline, .fountainPen, .watercolor, .crayon] {
            let width = (type.validWidthRange.lowerBound + type.validWidthRange.upperBound) / 2
            let tool = PKInkingTool(type, color: colour, width: width)
            let saved = try #require(FavouritePen(tool: tool))
            #expect(saved.inkType == type.rawValue)
            #expect(saved.width == tool.width)

            #expect(Favourites.add(saved, in: defaults))
            let back = try #require(Favourites.load(from: defaults).last).tool()
            #expect(back.inkType == type)
            #expect(back.width == tool.width)
            #expect(FavouritePen(tool: back) == saved)
        }
    }

    @Test func onlyAPenCanBeSaved() {
        _ = macTestHostHasBundleID
        #expect(FavouritePen(tool: PKEraserTool(.vector)) == nil)
        #expect(FavouritePen(tool: PKEraserTool(.bitmap)) == nil)
        #expect(FavouritePen(tool: PKLassoTool()) == nil)
        #expect(FavouritePen(tool: PKInkingTool(.pen, color: .black, width: 3)) != nil)
    }

    @Test func aColourIsTheSameOnDarkAndOnLightPaper() throws {
        _ = macTestHostHasBundleID
        func components(_ pen: FavouritePen) -> [CGFloat] { pen.colour.map { ($0 * 1000).rounded() / 1000 } }
        for colour in [UIColor(red: 0.9, green: 0.1, blue: 0.3, alpha: 1), .black, UIColor(white: 1, alpha: 0.5),
                       UIColor(displayP3Red: 1, green: 0, blue: 0, alpha: 1)] {
            var saved: [FavouritePen] = []
            for style in [UIUserInterfaceStyle.light, .dark] {
                UITraitCollection(userInterfaceStyle: style).performAsCurrent {
                    if let pen = FavouritePen(tool: PKInkingTool(.pen, color: colour, width: 4)) { saved.append(pen) }
                }
            }
            // Saved while the screen is dark or light, it is one pen.
            #expect(saved.count == 2)
            #expect(saved.first == saved.last)
            // And it comes back in the colour it had, on either: PencilKit turns it on dark paper, not this.
            for style in [UIUserInterfaceStyle.light, .dark] {
                var back: FavouritePen?
                UITraitCollection(userInterfaceStyle: style).performAsCurrent { back = saved.first.flatMap { FavouritePen(tool: $0.tool()) } }
                #expect(try components(#require(back)) == components(try #require(saved.first)))
            }
            var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            colour.getRed(&r, green: &g, blue: &b, alpha: &a)
            #expect(try components(#require(saved.first)) == [r, g, b, a].map { ($0 * 1000).rounded() / 1000 })
        }
    }

    @Test func aPenThisIPadDoesNotKnowIsStillAPen() {
        _ = macTestHostHasBundleID
        let later = FavouritePen(inkType: "com.apple.ink.not-yet", colour: [0, 0, 1], width: 5000)
        #expect(later.tool().inkType == .pen)
        #expect(later.tool().width == PKInkingTool.InkType.pen.validWidthRange.upperBound)
        #expect(FavouritePen(inkType: "com.apple.ink.pen", colour: [], width: -3).tool().width == PKInkingTool.InkType.pen.validWidthRange.lowerBound)
    }
    #endif
}
