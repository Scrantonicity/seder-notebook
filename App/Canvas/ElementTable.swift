import UIKit

/// A table on the page, as a hand works on it: a cell is typed in where it lies, Tab goes on to the
/// next one, and a finger on a line between two cells moves the line.
extension ElementLayer {
    /// A table where the student looks, its first cell ready to be typed in.
    func addTable(rows: Int, columns: Int, header: Bool) {
        guard let spot = landing() else { return }
        let page = size(of: spot.page), style = textStyle
        var cell = TextBody(string: "", size: style.size, colour: style.colour)
        cell.font = style.font
        // As wide as three quarters of the page; more columns than fit there take what they need.
        let table = TableBody(rows: rows, columns: columns, width: page.sheet.width * 0.75, header: header, like: cell)
        let size = TableLayout(table).size, centre = free(spot.at, among: elements(on: spot.page))
        let frame = CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
        put([PageElement(frame: ElementGeometry.onPage(frame, page: page), kind: .text(TextBody(.table(table), size: style.size, colour: style.colour)))], on: spot.page)
        type()
    }

    /// `point` of this view, in the space of the chosen element's box.
    func inBox(_ point: CGPoint) -> CGPoint {
        guard let chosen else { return .zero }
        let at = ElementGeometry.local(self.point(point, on: chosen.page), in: chosen.element)
        return CGPoint(x: at.x - chosen.element.frame.minX, y: at.y - chosen.element.frame.minY)
    }

    func cell(at point: CGPoint) -> TableBody.Place {
        chosen?.element.text?.table.map { TableLayout($0).place(at: inBox(point)) } ?? TableBody.Place(row: 0, column: 0)
    }

    /// The chosen table with a line of it moved by `by`: the column or the row before the line is
    /// wider or higher, and the side the table starts at stays.
    func ruled(_ element: PageElement, by: CGPoint, rule: TableBody.Rule) -> PageElement {
        guard var text = element.text, var table = text.table else { return element }
        switch rule {
        case .column(let column): table.setWidth(table.columns[column] + (table.rightToLeft ? -by.x : by.x), of: column)
        case .row(let row): table.setHeight(TableLayout(table).heights[row] + by.y, of: row)
        }
        text.set(.table(table))
        var element = element
        element.kind = .text(text)
        return ElementGeometry.resized(element, to: TableLayout(table).size, holding: table.rightToLeft ? 1 : -1, -1)
    }
}
