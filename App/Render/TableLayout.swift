import UIKit

/// A table as it lies in its box: how high each row is with what its cells hold, and where each
/// cell and each line between them is.
nonisolated struct TableLayout {
    let table: TableBody
    let heights: [CGFloat]
    static let padding = CGSize(width: 8, height: 6)

    init(_ table: TableBody) {
        self.table = table
        heights = table.rows.indices.map { row in
            table.columns.indices.reduce(table.rows[row]) { height, column in
                let cell = table[TableBody.Place(row: row, column: column)]
                guard !cell.string.isEmpty else { return height }
                return max(height, TextLayout(cell, width: Self.inner(table.columns[column])).height + 2 * Self.padding.height)
            }
        }
    }

    private static func inner(_ width: CGFloat) -> CGFloat { width - 2 * padding.width }

    var size: CGSize { CGSize(width: table.width, height: heights.reduce(0, +)) }

    /// Where a column begins on the side it is read from, as a distance from the box's left.
    private func left(_ column: Int) -> CGFloat {
        let before = table.columns.prefix(column).reduce(0, +)
        return table.rightToLeft ? table.width - before - table.columns[column] : before
    }

    func frame(of place: TableBody.Place) -> CGRect {
        CGRect(x: left(place.column), y: heights.prefix(place.row).reduce(0, +), width: table.columns[place.column], height: heights[place.row])
    }

    /// Where the letters of a cell lie.
    func inside(_ place: TableBody.Place) -> CGRect { frame(of: place).insetBy(dx: Self.padding.width, dy: Self.padding.height) }

    /// The cell at `point`, or the nearest one.
    func place(at point: CGPoint) -> TableBody.Place {
        var down: CGFloat = 0
        let row = heights.firstIndex { height in
            down += height
            return point.y < down
        } ?? heights.count - 1
        let column = table.columns.indices.first { column in
            point.x >= left(column) && point.x < left(column) + table.columns[column]
        } ?? ((point.x < 0) == table.rightToLeft ? table.columns.count - 1 : 0)
        return TableBody.Place(row: row, column: column)
    }

    /// The line within `reach` of `point`: the end of a column, or of a row.
    func rule(at point: CGPoint, reach: CGFloat) -> TableBody.Rule? {
        guard CGRect(origin: .zero, size: size).insetBy(dx: -reach, dy: -reach).contains(point) else { return nil }
        let across = table.columns.indices.map { (TableBody.Rule.column($0), abs(point.x - (table.rightToLeft ? left($0) : left($0) + table.columns[$0]))) }
        let down = heights.indices.map { (TableBody.Rule.row($0), abs(point.y - heights.prefix($0 + 1).reduce(0, +))) }
        return (across + down).filter { $0.1 <= reach }.min { $0.1 < $1.1 }?.0
    }

    func draw(at origin: CGPoint, dark: Bool, in context: CGContext) {
        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y)
        let box = CGRect(origin: .zero, size: size)
        if table.header, let first = heights.first {
            context.setFillColor(TextLook.quiet(dark: dark, 0.07).cgColor)
            context.fill(CGRect(x: 0, y: 0, width: box.width, height: first))
        }
        let lines = CGMutablePath()
        lines.addRect(box)
        for column in table.columns.indices.dropFirst() {
            let x = table.rightToLeft ? left(column) + table.columns[column] : left(column)
            lines.addLines(between: [CGPoint(x: x, y: 0), CGPoint(x: x, y: box.height)])
        }
        for row in heights.indices.dropFirst() {
            let y = heights.prefix(row).reduce(0, +)
            lines.addLines(between: [CGPoint(x: 0, y: y), CGPoint(x: box.width, y: y)])
        }
        context.addPath(lines)
        context.setStrokeColor(TextLook.quiet(dark: dark, 0.35).cgColor)
        context.setLineWidth(TextLook.rule)
        context.strokePath()
        for row in heights.indices {
            for column in table.columns.indices {
                let place = TableBody.Place(row: row, column: column), cell = table[place]
                guard !cell.string.isEmpty else { continue }
                let inside = inside(place)
                TextLayout(cell, width: inside.width, dark: dark).draw(at: inside.origin)
            }
        }
        context.restoreGState()
    }
}

nonisolated extension TextBody {
    /// How high a box `width` wide has to be for all that is in it; `now` for what is as high as
    /// the student made it.
    func height(in width: CGFloat, now: CGFloat) -> CGFloat {
        switch block {
        case .table(let table): TableLayout(table).size.height
        case .graph: now
        case .code, nil:
            note == nil ? TextLayout(self, width: width - 2 * padding).height + 2 * padding
                : max(now, TextLayout(self, width: width - 2 * padding).height + 2 * padding)
        }
    }

    /// Draws what is in a box whose top left corner is at `origin`.
    func draw(in frame: CGRect, dark: Bool, on context: CGContext) {
        switch block {
        case .table(let table): TableLayout(table).draw(at: frame.origin, dark: dark, in: context)
        case .graph(let graph): GraphLayout(graph, size: frame.size).draw(at: frame.origin, dark: dark, in: context)
        case .code, nil:
            // The box's height is not a bound: a text is never cut where its box ends.
            TextLayout(self, width: frame.width - 2 * padding, dark: dark).draw(at: CGPoint(x: frame.minX + padding, y: frame.minY + padding))
        }
    }
}
