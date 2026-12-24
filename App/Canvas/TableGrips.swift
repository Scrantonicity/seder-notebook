import UIKit

/// A row or a column of the table that is typed in, on its way to another place.
struct TableMove {
    let isRow: Bool
    /// Where in the table's box the finger came down, and where it is.
    let start: CGPoint
    var now: CGPoint
    /// The place it lands in when the finger lifts.
    var to: Int
}

/// The handle over the column of the cell that is typed in, or beside its row.
final class TableGrip: UIView {
    let isRow: Bool
    private let mark = CAShapeLayer()
    private let onDrag: (UIGestureRecognizer) -> Void

    /// As a finger finds it: along its row or column, and away from the table.
    static let reach = CGSize(width: Thing.handleReach, height: 32)
    private static let long: CGFloat = 28
    private static let thick: CGFloat = 8

    init(isRow: Bool, onDrag: @escaping (UIGestureRecognizer) -> Void) {
        (self.isRow, self.onDrag) = (isRow, onDrag)
        super.init(frame: CGRect(origin: .zero, size: isRow ? CGSize(width: Self.reach.height, height: Self.reach.width) : Self.reach))
        let size = isRow ? CGSize(width: Self.thick, height: Self.long) : CGSize(width: Self.long, height: Self.thick)
        mark.path = UIBezierPath(roundedRect: CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height),
                                 cornerRadius: Self.thick / 2).cgPath
        mark.lineWidth = Thing.line
        layer.addSublayer(mark)
        // It holds from the moment it is touched, so the page does not scroll under it.
        let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed))
        press.minimumPressDuration = 0
        addGestureRecognizer(press)
        // The menus of the bar move rows and columns by words.
        accessibilityElementsHidden = true
        accessibilityIdentifier = isRow ? "table.row" : "table.column"
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    func paint(dark: Bool) {
        (mark.strokeColor, mark.fillColor) = (UIColor.objectLine(dark: dark).cgColor, UIColor.objectHandle(dark: dark).cgColor)
    }

    @objc private func pressed(_ press: UILongPressGestureRecognizer) { onDrag(press) }
}

/// The rows and the columns of a table go to another place under a finger.
extension ElementLayer {
    func hideTableGrips() {
        tableGrips.forEach { $0.isHidden = true }
        around.carry(nil, landing: nil, dark: false)
    }

    /// `centre` is that of the table on the screen, and `turn` how it is turned.
    func placeTableGrips(on shown: PageElement, centre: CGPoint, turn: CGAffineTransform, dark: Bool) {
        guard let cell = typedCell, let table = shown.text?.table else { return hideTableGrips() }
        let layout = TableLayout(table), size = layout.size, box = layout.frame(of: cell), away = Space.s1 + TableGrip.reach.height / 2
        for grip in tableGrips {
            if grip.superview == nil { addSubview(grip) }
            let aside = grip.isRow ? CGPoint(x: (table.rightToLeft ? 1 : -1) * (size.width / 2 * zoom + away), y: (box.midY - size.height / 2) * zoom)
                : CGPoint(x: (box.midX - size.width / 2) * zoom, y: -(size.height / 2 * zoom + away))
            let at = ElementGeometry.turned(aside, by: shown.angle)
            grip.center = CGPoint(x: centre.x + at.x, y: centre.y + at.y)
            grip.transform = turn
            grip.isHidden = (grip.isRow ? table.rows.count : table.columns.count) < 2
            grip.paint(dark: dark)
        }
        guard let move = tableMove else { return around.carry(nil, landing: nil, dark: dark) }
        func own(_ box: CGRect) -> CGRect {
            CGRect(x: (box.minX - size.width / 2) * zoom, y: (box.minY - size.height / 2) * zoom, width: box.width * zoom, height: box.height * zoom)
        }
        let from = move.isRow ? cell.row : cell.column, whole = CGRect(origin: .zero, size: size)
        let place = layout.frame(of: move.isRow ? .init(row: move.to, column: 0) : .init(row: 0, column: move.to))
        if move.isRow {
            let taken = CGRect(x: 0, y: box.minY + move.now.y - move.start.y, width: whole.width, height: box.height)
            let line = CGRect(x: 0, y: move.to > from ? place.maxY : place.minY, width: whole.width, height: 0)
            around.carry(own(taken), landing: move.to == from ? nil : own(line).insetBy(dx: 0, dy: -Thing.line), dark: dark)
        } else {
            let taken = CGRect(x: box.minX + move.now.x - move.start.x, y: 0, width: box.width, height: whole.height)
            // A column that goes on lands on the far side of the one it takes the place of.
            let line = CGRect(x: (move.to > from) == table.rightToLeft ? place.minX : place.maxX, y: 0, width: 0, height: whole.height)
            around.carry(own(taken), landing: move.to == from ? nil : own(line).insetBy(dx: -Thing.line, dy: 0), dark: dark)
        }
    }

    func dragTable(_ isRow: Bool, _ gesture: UIGestureRecognizer) {
        guard let cell = typedCell, let table = chosen?.element.text?.table else { return tableMove = nil }
        let at = gesture.location(in: self), own = inBox(at), from = isRow ? cell.row : cell.column
        switch gesture.state {
        case .began: tableMove = TableMove(isRow: isRow, start: own, now: own, to: from)
        case .changed: moveTable(to: own, in: table, from: from, at: at)
        default:
            let move = tableMove
            tableMove = nil
            onSnap(nil, at)
            if gesture.state == .ended, let to = move?.to, to != from { return moveTyped(isRow, to: to) }
        }
        arrange()
    }

    private func moveTable(to own: CGPoint, in table: TableBody, from: Int, at point: CGPoint) {
        guard var move = tableMove else { return }
        let place = TableLayout(table).place(at: own)
        (move.now, move.to) = (own, move.isRow ? place.row : place.column)
        tableMove = move
        onSnap(move.to == from ? nil : AnyHashable(move.to), point)
    }

    /// The row or the column that is typed in goes to the place of another one, with the caret in it.
    func moveTyped(_ isRow: Bool, to place: Int) {
        guard let cell = typedCell else { return }
        go(to: isRow ? .init(row: place, column: cell.column) : .init(row: cell.row, column: place)) {
            if isRow { $0.moveRow(cell.row, to: place) } else { $0.moveColumn(cell.column, to: place) }
        }
    }
}
