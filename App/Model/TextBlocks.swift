import CoreGraphics
import Foundation

/// A text that is drawn as something else than lines of letters. Its `string` always says the
/// same in letters, so a search finds it, a copy of it can be read, and a build that does not know
/// the block shows the letters and keeps them.
nonisolated extension TextBody {
    enum Block: Hashable, Sendable {
        case table(TableBody)
        /// Typed as any text is; the name of its language is kept also when this build does not know it.
        case code(String)
        case graph(GraphBody)
    }

    init(_ block: Block, size: CGFloat = TextBody.size, colour: [CGFloat] = TextBody.black) {
        self.init(string: "", size: size, colour: colour)
        set(block)
    }

    mutating func set(_ new: Block) {
        block = new
        switch new {
        case .table(let table): (string, rightToLeft) = (table.string, table.rightToLeft)
        case .code: rightToLeft = false
        case .graph(let graph): (string, rightToLeft) = (graph.string, false)
        }
    }

    var table: TableBody? { if case .table(let table) = block { table } else { nil } }
    var graph: GraphBody? { if case .graph(let graph) = block { graph } else { nil } }

    /// It is something also while it has no letters.
    var staysEmpty: Bool { note != nil || table != nil || graph != nil }
    /// As high as the student makes it, whatever is in it.
    var isFree: Bool { note != nil || graph != nil }
}

nonisolated extension TextBody.Block: Codable {
    private enum CodingKeys: String, CodingKey { case table, code, graph }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self = if let table = try values.decodeIfPresent(TableBody.self, forKey: .table) { .table(table) }
            else if let graph = try values.decodeIfPresent(GraphBody.self, forKey: .graph) { .graph(graph) }
            else { .code(try values.decode(String.self, forKey: .code)) }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .table(let table): try values.encode(table, forKey: .table)
        case .code(let language): try values.encode(language, forKey: .code)
        case .graph(let graph): try values.encode(graph, forKey: .graph)
        }
    }
}

/// Rows and columns, a text in each cell. Column 0 is the first one read: at the right in a table
/// that runs from the right.
nonisolated struct TableBody: Codable, Hashable, Sendable {
    struct Place: Hashable, Sendable { var row: Int, column: Int }
    /// A line of the table that a finger can move: the end of a column, or of a row.
    enum Rule: Hashable, Sendable { case column(Int), row(Int) }

    static let most = Place(row: 100, column: 20)
    /// No cell is smaller, so there is always room for a finger and a letter.
    static let least = CGSize(width: 44, height: 36)

    /// How wide each column is, and how low each row may be: one with more lines is higher.
    private(set) var columns: [CGFloat]
    private(set) var rows: [CGFloat]
    /// The first row names the columns.
    var header: Bool
    var rightToLeft: Bool
    private(set) var cells: [[TextBody]]

    init(rows: Int, columns: Int, width: CGFloat, header: Bool = true, rightToLeft: Bool = true, like text: TextBody = TextBody(string: "")) {
        let (rows, columns) = (min(max(1, rows), Self.most.row), min(max(1, columns), Self.most.column))
        self.columns = Array(repeating: max(Self.least.width, (width / CGFloat(columns)).rounded(.down)), count: columns)
        self.rows = Array(repeating: Self.least.height, count: rows)
        (self.header, self.rightToLeft) = (header, rightToLeft)
        cells = Array(repeating: Array(repeating: text, count: columns), count: rows)
    }

    /// A file is not trusted to have a cell in every place.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        columns = try values.decode([CGFloat].self, forKey: .columns).prefix(Self.most.column).map { max(Self.least.width, $0) }
        rows = try values.decode([CGFloat].self, forKey: .rows).prefix(Self.most.row).map { max(Self.least.height, $0) }
        header = try values.decodeIfPresent(Bool.self, forKey: .header) ?? false
        rightToLeft = try values.decodeIfPresent(Bool.self, forKey: .rightToLeft) ?? true
        let read = try values.decode([[TextBody]].self, forKey: .cells), across = columns.count
        guard !columns.isEmpty, !rows.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .columns, in: values, debugDescription: "a table without a cell")
        }
        cells = rows.indices.map { row in
            (0..<across).map { read.indices.contains(row) && read[row].indices.contains($0) ? read[row][$0] : TextBody(string: "") }
        }
    }

    var width: CGFloat { columns.reduce(0, +) }

    /// The cells in letters: a tab between two of them and a line for each row. A line that ends
    /// inside a cell is a line separator, one letter as well, so a place in here is one in a cell.
    var string: String {
        cells.map { row in
            row.map { $0.string.replacingOccurrences(of: "\n", with: "\u{2028}").replacingOccurrences(of: "\t", with: " ") }.joined(separator: "\t")
        }.joined(separator: "\n")
    }

    /// The cell that has the letters of `range` in `string`, and where in it they are.
    func cell(of range: NSRange) -> (place: Place, range: NSRange)? {
        var start = 0
        for (row, across) in cells.enumerated() {
            for (column, cell) in across.enumerated() {
                let length = cell.string.utf16.count
                if range.location >= start, NSMaxRange(range) <= start + length {
                    return (Place(row: row, column: column), NSRange(location: range.location - start, length: range.length))
                }
                start += length + 1
            }
        }
        return nil
    }

    func has(_ place: Place) -> Bool { cells.indices.contains(place.row) && columns.indices.contains(place.column) }

    /// A cell as it is shown and typed: in the first row its lines are those of a header.
    subscript(place: Place) -> TextBody {
        get {
            var cell = cells[place.row][place.column]
            guard header, place.row == 0 else { return cell }
            for line in TextList.lines(of: cell.string).indices where cell.lines[line]?.style == nil { cell.lines[line, default: .init()].style = .header }
            return cell
        }
        set {
            var cell = newValue
            for (line, own) in cell.lines where own.style == .header {
                cell.lines[line]?.style = nil
                if cell.lines[line] == TextBody.Line() { cell.lines[line] = nil }
            }
            cells[place.row][place.column] = cell
        }
    }

    /// The next cell in the order it is read, or the one before it. Nil past either end.
    func step(from place: Place, by step: Int) -> Place? {
        let at = place.row * columns.count + place.column + step
        guard at >= 0, at < rows.count * columns.count else { return nil }
        return Place(row: at / columns.count, column: at % columns.count)
    }

    // MARK: Changes

    /// An empty one like its neighbour: the same letters, the same width.
    private static func empty(like text: TextBody) -> TextBody {
        var new = TextBody(string: "", size: text.size, colour: text.colour, rightToLeft: text.rightToLeft)
        (new.font, new.alignment) = (text.font, text.alignment)
        return new
    }

    mutating func addRow(at row: Int) {
        guard rows.count < Self.most.row else { return }
        let like = cells[min(row, rows.count - 1)]
        cells.insert(like.map(Self.empty), at: row)
        rows.insert(Self.least.height, at: row)
    }

    mutating func addColumn(at column: Int) {
        guard columns.count < Self.most.column else { return }
        let like = min(column, columns.count - 1)
        for row in cells.indices { cells[row].insert(Self.empty(like: cells[row][like]), at: column) }
        columns.insert(columns[like], at: column)
    }

    mutating func removeRow(_ row: Int) {
        guard rows.count > 1 else { return }
        cells.remove(at: row)
        rows.remove(at: row)
    }

    mutating func removeColumn(_ column: Int) {
        guard columns.count > 1 else { return }
        for row in cells.indices { cells[row].remove(at: column) }
        columns.remove(at: column)
    }

    /// To the place of another row, which with those between them goes one place on.
    mutating func moveRow(_ row: Int, to place: Int) {
        guard rows.indices.contains(row), rows.indices.contains(place) else { return }
        cells.insert(cells.remove(at: row), at: place)
        rows.insert(rows.remove(at: row), at: place)
    }

    mutating func moveColumn(_ column: Int, to place: Int) {
        guard columns.indices.contains(column), columns.indices.contains(place) else { return }
        for row in cells.indices { cells[row].insert(cells[row].remove(at: column), at: place) }
        columns.insert(columns.remove(at: column), at: place)
    }

    /// Where each cell is after `change`. One that is not in the table any more has no place.
    func places(after change: (inout TableBody) -> Void) -> [Place: Place] {
        var marked = self
        for row in cells.indices {
            for column in cells[row].indices { marked.cells[row][column] = TextBody(string: "\(row) \(column)") }
        }
        change(&marked)
        var places: [Place: Place] = [:]
        for row in marked.cells.indices {
            for column in marked.cells[row].indices {
                let was = marked.cells[row][column].string.split(separator: " ").compactMap { Int($0) }
                if was.count == 2 { places[Place(row: was[0], column: was[1])] = Place(row: row, column: column) }
            }
        }
        return places
    }

    func coloured(_ colour: [CGFloat]) -> TableBody {
        var table = self
        table.cells = cells.map { $0.map { $0.coloured(colour) } }
        return table
    }

    /// The table with everything in it made larger or smaller.
    /// ponytail: the margin inside a cell stays as it is, so a line that just fitted may be two.
    func scaled(by part: CGFloat) -> TableBody {
        var table = self
        table.columns = columns.map { $0 * part }
        table.rows = rows.map { $0 * part }
        table.cells = cells.map { $0.map { $0.scaled(by: part) } }
        return table
    }

    mutating func setWidth(_ width: CGFloat, of column: Int) { columns[column] = max(Self.least.width, width) }
    mutating func setHeight(_ height: CGFloat, of row: Int) { rows[row] = max(Self.least.height, height) }

    /// All of it wider or narrower: each column keeps its part.
    mutating func fit(_ width: CGFloat) {
        let by = width / self.width
        columns = columns.map { max(Self.least.width, $0 * by) }
    }
}

/// What can be done to a table, from the cell that is typed in.
nonisolated enum TableAction: CaseIterable, Sendable {
    case rowAbove, rowBelow, columnBefore, columnAfter, rowUp, rowDown, columnBack, columnOn, deleteRow, deleteColumn, header, side
}

nonisolated extension TableBody {
    /// What the table is after `action` in the cell at `place`, and the cell the typing goes on in.
    func after(_ action: TableAction, at place: Place) -> (table: TableBody, place: Place) {
        var (table, place) = (self, place)
        switch action {
        case .rowAbove: table.addRow(at: place.row)
        case .rowBelow:
            table.addRow(at: place.row + 1)
            if table.rows.count > rows.count { place.row += 1 }
        case .columnBefore: table.addColumn(at: place.column)
        case .columnAfter:
            table.addColumn(at: place.column + 1)
            if table.columns.count > columns.count { place.column += 1 }
        case .rowUp, .rowDown:
            let by = action == .rowUp ? -1 : 1
            table.moveRow(place.row, to: place.row + by)
            if rows.indices.contains(place.row + by) { place.row += by }
        case .columnBack, .columnOn:
            let by = action == .columnBack ? -1 : 1
            table.moveColumn(place.column, to: place.column + by)
            if columns.indices.contains(place.column + by) { place.column += by }
        case .deleteRow:
            table.removeRow(place.row)
            place.row = min(place.row, table.rows.count - 1)
        case .deleteColumn:
            table.removeColumn(place.column)
            place.column = min(place.column, table.columns.count - 1)
        case .header: table.header.toggle()
        case .side: table.rightToLeft.toggle()
        }
        return (table, place)
    }

    func allows(_ action: TableAction, at place: Place) -> Bool {
        switch action {
        case .rowAbove, .rowBelow: rows.count < Self.most.row
        case .columnBefore, .columnAfter: columns.count < Self.most.column
        case .rowUp: place.row > 0
        case .rowDown: place.row < rows.count - 1
        case .columnBack: place.column > 0
        case .columnOn: place.column < columns.count - 1
        case .deleteRow: rows.count > 1
        case .deleteColumn: columns.count > 1
        case .header, .side: true
        }
    }
}
