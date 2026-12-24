import Foundation

/// A unit a length on the page is told in; an area is told in its square.
nonisolated enum MeasureUnit: String, Codable, CaseIterable {
    case millimetre = "mm", centimetre = "cm", metre = "m", kilometre = "km", inch = "in", foot = "ft", yard = "yd", mile = "mi"

    var metres: Double {
        switch self {
        case .millimetre: 0.001
        case .centimetre: 0.01
        case .metre: 1
        case .kilometre: 1000
        case .inch: 0.0254
        case .foot: 0.3048
        case .yard: 0.9144
        case .mile: 1609.344
        }
    }

    var name: String {
        switch self {
        case .millimetre: "מילימטר"
        case .centimetre: "סנטימטר"
        case .metre: "מטר"
        case .kilometre: "קילומטר"
        case .inch: "אינץ׳"
        case .foot: "רגל"
        case .yard: "יארד"
        case .mile: "מייל"
        }
    }

    /// As it is written after a number.
    var short: String {
        switch self {
        case .millimetre: "מ״מ"
        case .centimetre: "ס״מ"
        case .metre: "מ׳"
        case .kilometre: "ק״מ"
        case .inch, .foot, .yard, .mile: name
        }
    }

    /// As it is written after an area.
    var square: String {
        switch self {
        case .millimetre: "ממ״ר"
        case .centimetre: "סמ״ר"
        case .metre: "מ״ר"
        case .kilometre: "קמ״ר"
        case .inch: "אינץ׳ רבוע"
        case .foot: "רגל רבועה"
        case .yard: "יארד רבוע"
        case .mile: "מייל רבוע"
        }
    }

    /// Two digits after the point, three when the number is small, and none that say nothing.
    static func number(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let digits = abs(value) >= 1 || value == 0 ? 2 : 3
        var words = String(format: "%.\(digits)f", value)
        while words.hasSuffix("0") { words.removeLast() }
        if words.hasSuffix(".") { words.removeLast() }
        return words == "-0" ? "0" : words
    }

    /// A number as it is typed: with a point or a comma, and with spaces around it.
    static func read(_ typed: String) -> Double? {
        let plain = typed.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !plain.isEmpty, plain.allSatisfy({ $0.isNumber || $0 == "." }), let value = Double(plain), value.isFinite else { return nil }
        return value
    }
}
