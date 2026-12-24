import CoreGraphics
import Foundation
import PencilKit

/// A board: a notebook of one page that has no edge and is written on in every direction.
///
/// It is stored as any notebook is. Its page is told by its size, one that no other page has,
/// and what lies on it is kept around the place the board began at, also to the left of it and
/// above it, where the places are below zero. So a board that grows moves nothing: no stroke is
/// ever written again because of it. How far the canvas goes is the app's alone (`side`), and no
/// file knows of it.
///
/// A build that knows no boards shows the part around the beginning as a page like any other. The
/// rest it neither shows nor loses: the ink is still that page's, and goes back to its file as it was.
nonisolated enum Board {
    /// The size a board's page is stored with. Every other page is 768 wide.
    static let size = CGSize(width: PageGeometry.size.width + 1, height: PageGeometry.size.height)
    /// A file in the folder of a board's notebook that says what it is, for the day the list of
    /// the notebooks is lost and is made again from the folders.
    static let marker = "board"

    /// The canvas under a board: a square, the board's beginning in its middle.
    /// ponytail: some forty pages each way, which is seven screens at the smallest zoom. The points
    /// of a stroke are single floats, 0.004 apart at the rim; a wider square needs a middle that moves.
    static let side: CGFloat = 65_536
    static let middle = CGPoint(x: side / 2, y: side / 2)
    /// What the screen of a new board is around: the middle of the part an earlier build shows.
    static let start = CGPoint(x: PageGeometry.size.width / 2, y: PageGeometry.size.height / 2)

    /// The zoom at which a board is as large as it is: a page's width is that of an A4 sheet, and an
    /// iPad has 132 points to the inch.
    /// ponytail: the iPad mini has 163, so there it is a fifth smaller; ask for the device if that is missed.
    static let full: CGFloat = 132 * 210 / 25.4 / PageGeometry.size.width
    /// The zooms of the menu, as parts of `full`: the first and the last are as far as a pinch goes.
    static let zooms: [CGFloat] = [0.1, 0.25, 0.5, 0.75, 1, 2, 3, 4, 5]
    /// The smallest, as the canvas counts.
    static let least: CGFloat = full * 0.1

    /// The room around what is on the board, in a file made of it and on the screen that shows it all.
    static let margin: CGFloat = 32

    /// Everything that is on it, or nil when nothing is.
    static func box(ink: PKDrawing, elements: [PageElement]) -> CGRect? {
        let box = elements.reduce(ink.strokes.isEmpty ? CGRect.null : ink.bounds) { $0.union(ElementGeometry.bounds(of: $1)) }
        return box.isNull || box.isInfinite ? nil : box
    }

    /// The part of the board a file or a picture shows: everything on it, and nothing besides. A
    /// picture has the shape of `sheet`, and shows a little writing no larger than a page would.
    static func part(ink: PKDrawing, elements: [PageElement], sheet: CGSize? = nil) -> CGRect {
        guard var part = box(ink: ink, elements: elements)?.insetBy(dx: -margin, dy: -margin) else {
            return CGRect(origin: .zero, size: PageGeometry.size)
        }
        if let sheet {
            let zoom = max(1, part.width / sheet.width, part.height / sheet.height)
            let (width, height) = (sheet.width * zoom, sheet.height * zoom)
            part = CGRect(x: part.midX - width / 2, y: part.midY - height / 2, width: width, height: height)
        }
        return part.integral
    }

    // MARK: The ground on screen

    /// The zoom steps the ground's pictures are made for, in halves of `least`. Close to each
    /// other, so that no picture has many more pixels than the screen shows of it.
    static let steps = [2, 3, 4, 6, 8, 12, 16, 24, 32, 48, 64, 96, 128]

    static func step(zoom: CGFloat) -> Int { steps.first { CGFloat($0) >= zoom / least * 2 - 0.01 } ?? 128 }

    /// How many pixels a point of the board has in the pictures of a step.
    static func density(step: Int, screenScale: CGFloat) -> CGFloat { least / 2 * CGFloat(step) * screenScale }

    /// The squares that cover `visible` of the canvas, and a little around it. The closer the zoom
    /// the smaller they are, so a picture of one always takes about the same.
    static func tiles(over visible: CGRect, step: Int) -> [NotebookLayout.Slot] {
        let length = 8192 / CGFloat(step)
        let reach = visible.insetBy(dx: -length / 4, dy: -length / 4).intersection(CGRect(x: 0, y: 0, width: side, height: side))
        guard !reach.isEmpty else { return [] }
        func range(_ low: CGFloat, _ high: CGFloat) -> Range<Int> { Int((low / length).rounded(.down))..<Int((high / length).rounded(.up)) }
        let columns = range(reach.minX, reach.maxX)
        return range(reach.minY, reach.maxY).flatMap { row in
            columns.map { column in
                let place = CGPoint(x: CGFloat(column) * length, y: CGFloat(row) * length)
                return NotebookLayout.Slot(id: tile(step, column, row), frame: CGRect(origin: place, size: CGSize(width: length, height: length)))
            }
        }
    }

    /// The same name for the same square, always.
    private static func tile(_ step: Int, _ column: Int, _ row: Int) -> UUID {
        func byte(_ number: Int, _ place: Int) -> UInt8 { UInt8(truncatingIfNeeded: number >> (8 * place)) }
        return UUID(uuid: (0xB0, UInt8(step), byte(column, 2), byte(column, 1), byte(column, 0), byte(row, 2), byte(row, 1), byte(row, 0), 0, 0, 0, 0, 0, 0, 0, 0))
    }

    /// How far apart the dots or the lines are drawn in `part`, where a point of the board is
    /// `scale` pixels: twice as far each time they would run together, or be too many for a file.
    static func distance(_ own: CGFloat, scale: CGFloat, part: CGRect) -> CGFloat {
        var distance = own
        while distance < side, distance * scale < 24 || part.width / distance * part.height / distance > 40_000 { distance *= 2 }
        return distance
    }
}

nonisolated extension Page {
    var isBoard: Bool { size.width == Board.size.width }

    /// The page of a new board. Its dots are there from the start, as its paper is.
    static func board(paper: Paper = .dotted, color: PaperColor = .white) -> Page {
        Page(id: UUID(), size: Board.size, paper: paper, paperColor: color)
    }
}

nonisolated extension Notebook {
    /// Pages that an earlier build put beside a board make a notebook of it: all of them are shown.
    var isBoard: Bool {
        let live = livePages
        return live.count == 1 && live[0].isBoard
    }
}

/// The room a thing has on a board. The rules that keep a thing on its page ask for the page's size.
nonisolated extension CGSize {
    static let endless = CGSize(width: CGFloat.infinity, height: CGFloat.infinity)
    var isEndless: Bool { width == .infinity }
    /// The size new things are measured by: the page's, and on a board an ordinary page's.
    var sheet: CGSize { isEndless ? PageGeometry.size : self }
}

#if canImport(UIKit)
import UIKit

nonisolated extension PaperRenderer {
    /// The ground of a board in `part` of it, where a point is `scale` pixels. The dots lie on the
    /// same places whatever part is drawn, so one part meets the next.
    static func draw(board page: Page, in part: CGRect, scale: CGFloat, on ctx: CGContext) {
        ctx.setFillColor(page.ground.cgColor)
        ctx.fill(part)
        let rule = page.rule
        func places(_ low: CGFloat, _ high: CGFloat, _ distance: CGFloat) -> StrideThrough<CGFloat> {
            stride(from: (low / distance).rounded(.down) * distance, through: high + distance, by: distance)
        }
        switch page.paper {
        case .blank: break
        case .lined, .cornell:
            let distance = Board.distance(lineSpacing, scale: scale, part: part)
            ctx.setStrokeColor(rule.cgColor)
            ctx.setLineWidth(max(1, 1 / scale))
            for y in places(part.minY, part.maxY, distance) {
                ctx.move(to: CGPoint(x: part.minX, y: y))
                ctx.addLine(to: CGPoint(x: part.maxX, y: y))
            }
            ctx.strokePath()
        case .dotted, .grid:
            let distance = Board.distance(gridSpacing, scale: scale, part: part)
            let dot = max(2.5, 3 / scale)
            ctx.setFillColor(rule.cgColor)
            for y in places(part.minY, part.maxY, distance) {
                for x in places(part.minX, part.maxX, distance) {
                    ctx.fillEllipse(in: CGRect(x: x - dot / 2, y: y - dot / 2, width: dot, height: dot))
                }
            }
        }
    }
}
#endif
