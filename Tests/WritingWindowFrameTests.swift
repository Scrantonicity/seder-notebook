import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

/// Where the writing window stands on the page, and where it goes from there.
@MainActor
struct WritingWindowFrameTests {
    private typealias Sheet = WritingWindowFrame.Sheet
    private let strip = CGSize(width: 800, height: 240) // 5 times: 160 by 48 of the page

    private func sheet(_ y: CGFloat = 0, spacing: CGFloat? = 32, right: CGFloat = 24) -> Sheet {
        Sheet(id: UUID(), frame: CGRect(x: 0, y: y, width: 768, height: 1086), firstLine: 96, spacing: spacing, right: right, left: 24)
    }

    private func window(_ sheets: [Sheet], visible: CGRect = .zero, leftward: Bool = true) throws -> WritingWindowFrame {
        try #require(WritingWindowFrame(sheets: sheets, on: sheets[0].id, visible: visible, strip: strip, leftward: leftward, zone: 0.125))
    }

    @Test func itOpensAtTheStartOfTheFirstLineInView() throws {
        let page = sheet()
        #expect(try window([page]).rect == CGRect(x: 768 - 24 - 160, y: 60, width: 160, height: 48))
        #expect(try window([page], leftward: false).rect.minX == 24)
        // Scrolled down: the first whole line in view, still on a printed line.
        let lower = try window([page], visible: CGRect(x: 0, y: 500, width: 768, height: 400))
        #expect(lower.rect.minY == 508)
        #expect((lower.rect.minY + 36 - 96).truncatingRemainder(dividingBy: 32) == 0)
        #expect(WritingWindowFrame(sheets: [page], on: UUID(), visible: .zero, strip: strip) == nil)
        #expect(WritingWindowFrame(sheets: [page], on: page.id, visible: .zero, strip: .zero) == nil)
    }

    @Test func theZoneIsWhereTheLineGoesOn() throws {
        var it = try window([sheet()])
        #expect(it.zoneRect == CGRect(x: 584, y: 60, width: 20, height: 48))
        it.leftward = false
        #expect(it.zoneRect == CGRect(x: 744 - 20, y: 60, width: 20, height: 48))
        it.zone = 3
        #expect(it.zone == WritingWindowFrame.zoneRange.upperBound)
        it.zone = .nan
        #expect(it.zone == WritingWindowFrame.zoneShare)
    }

    @Test func hebrewMovesOnToTheLeft() throws {
        var it = try window([sheet()])
        let zone = it.zoneRect
        it.advance()
        #expect(abs(it.rect.minX - (584 - 140)) < 0.001)
        #expect(abs(it.rect.maxX - zone.maxX) < 0.001) // what was written in the zone is at the start now
        #expect(it.rect.minY == 60)
        it.back()
        #expect(abs(it.rect.minX - 584) < 0.001)
    }

    @Test func aFormulaMovesOnToTheRight() throws {
        var it = try window([sheet()], leftward: false)
        let zone = it.zoneRect
        it.advance()
        #expect(it.rect.minX == zone.minX)
        it.back()
        #expect(it.rect.minX == 24)
    }

    @Test func atThePagesEdgeItStopsAndThenStartsANewLine() throws {
        var it = try window([sheet()])
        var steps = 0
        while !it.atLineEnd, steps < 20 { it.advance(); steps += 1 }
        #expect(it.rect.minX == 0) // the edge itself can be written on
        #expect(steps == 5)
        it.advance()
        #expect(it.rect == CGRect(x: 584, y: 92, width: 160, height: 48))

        var english = try window([sheet()], leftward: false)
        while !english.atLineEnd { english.advance() }
        #expect(english.rect.maxX == 768)
        english.advance()
        #expect(english.rect.origin == CGPoint(x: 24, y: 92))
    }

    @Test func backNeverLeavesThePage() throws {
        var it = try window([sheet()])
        for _ in 0..<3 { it.back() }
        #expect(it.rect.maxX == 768)
    }

    @Test func aNewLineIsAPrintedOneOrTheWindowsHeight() throws {
        var lined = try window([sheet()])
        lined.advance()
        lined.newLine()
        #expect(lined.rect.origin == CGPoint(x: 584, y: 92))

        var plain = try window([sheet(spacing: nil)])
        plain.newLine()
        #expect(plain.rect.origin == CGPoint(x: 584, y: 108))

        // A printed margin at the right (a column for headings): Hebrew starts left of it.
        var column = try window([sheet(right: 200)])
        column.newLine()
        #expect(column.rect.maxX == 568)
    }

    @Test func belowTheLastLineIsTheNextPage() throws {
        let sheets = [sheet(), sheet(1110)]
        var it = try window(sheets, visible: CGRect(x: 0, y: 1000, width: 768, height: 80))
        #expect(it.rect.minY == 1020)
        it.newLine()
        #expect(it.page == sheets[1].id)
        #expect(it.rect.origin == CGPoint(x: 584, y: 1170))

        // The notebook's last page: it stays on the page.
        var last = try window([sheets[0]], visible: CGRect(x: 0, y: 1000, width: 768, height: 80))
        for _ in 0..<4 { last.newLine() }
        #expect(last.page == sheets[0].id)
        #expect(last.rect.maxY == 1086)
    }

    @Test func aTapPutsItsMiddleThere() throws {
        let sheets = [sheet(), sheet(1110)]
        var it = try window(sheets)
        it.move(to: CGPoint(x: 300, y: 400))
        #expect(it.rect == CGRect(x: 220, y: 376, width: 160, height: 48))
        it.newLine() // from where the student put it
        #expect(it.rect.minY == 408)
        it.move(to: CGPoint(x: 5, y: 1200))
        #expect(it.page == sheets[1].id)
        #expect(it.rect.minX == 0)
        it.move(to: CGPoint(x: 900, y: 1108)) // between the pages: the nearer one
        #expect(it.page == sheets[1].id)
        #expect(it.rect.origin == CGPoint(x: 608, y: 1110))
    }

    @Test func itsSizeChangesFromTheLinesStart() throws {
        var it = try window([sheet()])
        it.resize(zoom: 4)
        #expect(it.rect == CGRect(x: 544, y: 60, width: 200, height: 60))
        it.resize(zoom: 0.1) // never wider than the page
        #expect(abs(it.rect.width - 768) < 0.001)
        it.resize(zoom: 500)
        #expect(it.zoom == WritingWindowFrame.largestZoom)
        it.resize(zoom: .nan)
        #expect(it.zoom == WritingWindowFrame.largestZoom)

        var english = try window([sheet()], leftward: false)
        english.resize(zoom: 4)
        #expect(english.rect.minX == 24)
    }

    @Test func aTallerStripShowsMoreAtTheSameSize() throws {
        var it = try window([sheet()])
        it.fit(strip: CGSize(width: 800, height: 300))
        #expect(it.zoom == 5)
        #expect(it.rect == CGRect(x: 584, y: 60, width: 160, height: 60))
        it.fit(strip: CGSize(width: 590, height: 300)) // the iPad was turned
        #expect(it.rect.maxX == 744)
        it.fit(strip: .zero)
        #expect(it.strip == CGSize(width: 590, height: 300))
    }

    @Test func itStaysOnItsPageWhenPagesChange() throws {
        let sheets = [sheet(), sheet(1110)]
        var it = try window(sheets)
        it.move(to: CGPoint(x: 300, y: 400))
        var moved = sheets[0]
        moved.frame.origin.y = 1110
        let stays = it.follow([sheet(), moved]) // on its own line: the macro cannot call what changes it
        #expect(stays && it.rect == CGRect(x: 220, y: 1486, width: 160, height: 48))
        let gone = it.follow([sheets[1]])
        #expect(!gone && it.page == sheets[0].id)
    }
}
