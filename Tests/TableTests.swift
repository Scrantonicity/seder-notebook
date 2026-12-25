import CoreGraphics
import Foundation
import Testing
@testable import SederNotebook

struct TableTests {
    private func table(_ rows: [[String]], header: Bool = false) -> TableBody {
        var table = TableBody(rows: rows.count, columns: rows[0].count, width: 300, header: header)
        for (row, across) in rows.enumerated() {
            for (column, string) in across.enumerated() { table[.init(row: row, column: column)] = TextBody(string: string) }
        }
        return table
    }

    private func letters(_ table: TableBody) -> [[String]] { table.cells.map { $0.map(\.string) } }

    @Test func tabGoesOnToTheNextCellAndShiftTabBack() {
        let table = table([["א", "ב"], ["ג", "ד"]])
        #expect(table.step(from: .init(row: 0, column: 1), by: 1) == .init(row: 1, column: 0))
        #expect(table.step(from: .init(row: 1, column: 0), by: -1) == .init(row: 0, column: 1))
        #expect(table.step(from: .init(row: 1, column: 1), by: 1) == nil)
        #expect(table.step(from: .init(row: 0, column: 0), by: -1) == nil)
    }

    @Test func rowsAndColumnsComeAndGoAndMove() {
        var table = table([["א", "ב"], ["ג", "ד"]])
        table.addRow(at: 1)
        table.addColumn(at: 2)
        #expect(letters(table) == [["א", "ב", ""], ["", "", ""], ["ג", "ד", ""]])
        #expect(table.columns.count == 3 && table.rows.count == 3)
        table.moveRow(2, to: 1)
        table.moveColumn(0, to: 1)
        #expect(letters(table) == [["ב", "א", ""], ["ד", "ג", ""], ["", "", ""]])
        table.removeRow(0)
        table.removeColumn(1)
        #expect(letters(table) == [["ד", ""], ["", ""]])
        table.removeRow(0)
        table.removeRow(0)
        #expect(table.rows.count == 1, "the last row stays")
    }

    @Test func aRowAndAColumnGoOverMoreThanOnePlace() {
        var table = table([["א", "ב", "ג"], ["ד", "ה", "ו"], ["ז", "ח", "ט"]])
        table.setWidth(150, of: 0)
        table.moveRow(0, to: 2)
        #expect(letters(table) == [["ד", "ה", "ו"], ["ז", "ח", "ט"], ["א", "ב", "ג"]])
        table.moveColumn(0, to: 2)
        #expect(letters(table) == [["ה", "ו", "ד"], ["ח", "ט", "ז"], ["ב", "ג", "א"]])
        #expect(table.columns[2] == 150, "its width goes with it")
        let same = table
        table.moveRow(1, to: 3)
        table.moveColumn(3, to: 0)
        #expect(table == same)
    }

    @Test func theTableSaysWhereEachCellWent() {
        let table = table([["א", "ב"], ["א", "ב"]])
        let places = table.places { $0.addRow(at: 1) }
        #expect(places[.init(row: 0, column: 1)] == .init(row: 0, column: 1))
        #expect(places[.init(row: 1, column: 0)] == .init(row: 2, column: 0))
        let left = table.places { $0.removeColumn(0) }
        #expect(left[.init(row: 1, column: 0)] == nil)
        #expect(left[.init(row: 1, column: 1)] == .init(row: 1, column: 0))
    }

    @Test func aTableHasNoMoreThanItsMost() {
        var table = TableBody(rows: 500, columns: 90, width: 300)
        #expect(table.rows.count == 100 && table.columns.count == 20)
        table.addRow(at: 0)
        table.addColumn(at: 0)
        #expect(table.rows.count == 100 && table.columns.count == 20)
        #expect(table.columns.allSatisfy { $0 >= TableBody.least.width })
    }

    @Test func aColumnIsNeverNarrowerThanAFinger() {
        var table = table([["א", "ב"]])
        table.setWidth(3, of: 0)
        table.setHeight(3, of: 0)
        #expect(table.columns[0] == TableBody.least.width && table.rows[0] == TableBody.least.height)
        table.fit(400)
        #expect(abs(table.width - 400) < 0.01)
    }

    @Test func theLettersOfATableSayItsCells() throws {
        let table = table([["שם", "ציון"], ["דנה\nלוי", "92"]])
        #expect(table.string == "שם\tציון\nדנה\u{2028}לוי\t92")
        let found = try #require(table.cell(of: (table.string as NSString).range(of: "92")))
        #expect(found.place == .init(row: 1, column: 1) && found.range == NSRange(location: 0, length: 2))
        #expect(table.cell(of: (table.string as NSString).range(of: "שם\tציון")) == nil, "in two cells")
    }

    @Test func aHeaderIsAPlaceAndNotAStyleOfItsLetters() {
        var table = table([["שם", "ציון"], ["דנה", "92"]], header: true)
        let first = TableBody.Place(row: 0, column: 0)
        #expect(table[first].lines[0]?.style == .header)
        table[first] = table[first]
        table.header = false
        #expect(table[first].lines.isEmpty)
    }

    @Test func aTableIsWrittenAndReadAndAnEarlierReaderSeesItsLetters() throws {
        var table = table([["שם", "ציון"], ["דנה", "92"]], header: true)
        var cell = table[.init(row: 1, column: 1)]
        cell.take(cell.dressed(NSRange(location: 0, length: 2)) { $0.bold = true })
        table[.init(row: 1, column: 1)] = cell
        let text = TextBody(.table(table)), data = try JSONEncoder().encode(text)
        #expect(try JSONDecoder().decode(TextBody.self, from: data) == text)
        let plain = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(plain["string"] as? String == "שם\tציון\nדנה\t92")
    }

    @Test func aBlockOfALaterBuildLeavesTheLetters() throws {
        let data = Data(#"{"string":"מילים","size":16,"colour":[0,0,0],"rightToLeft":true,"block":{"map":{"places":3}}}"#.utf8)
        let text = try JSONDecoder().decode(TextBody.self, from: data)
        #expect(text.string == "מילים" && text.block == nil)
    }

    @Test func aTableWithAMissingCellIsStillATable() throws {
        let data = Data(#"{"columns":[80,5],"rows":[40,40],"cells":[[{"string":"א","size":16,"colour":[0,0,0],"rightToLeft":true}]]}"#.utf8)
        let table = try JSONDecoder().decode(TableBody.self, from: data)
        #expect(letters(table) == [["א", ""], ["", ""]] && table.columns[1] == TableBody.least.width)
    }

    @Test func whatAMenuDoesKeepsTheTypingInItsCell() {
        let table = table([["א", "ב"], ["ג", "ד"]]), place = TableBody.Place(row: 1, column: 0)
        let above = table.after(.rowAbove, at: place)
        #expect(above.place == place && letters(above.table)[2] == ["ג", "ד"], "the typing is in the new row")
        #expect(table.after(.rowUp, at: place).place.row == 0)
        #expect(table.after(.deleteRow, at: place).place.row == 0)
        #expect(!table.allows(.rowDown, at: place) && table.allows(.rowUp, at: place))
        let alone = TableBody(rows: 1, columns: 1, width: 80)
        #expect(!alone.allows(.deleteRow, at: .init(row: 0, column: 0)) && !alone.allows(.deleteColumn, at: .init(row: 0, column: 0)))
    }
}
