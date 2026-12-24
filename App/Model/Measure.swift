import CoreGraphics
import Foundation

/// What makes a line or a figure a measurement: the unit it is told in, and what a point of the
/// page stands for. Kept with the figure, so that the number is right in every place it is drawn,
/// in another notebook too, and an earlier build still shows the figure.
///
/// The same two are a notebook's scale, for the measurements to come.
nonisolated struct Measure: Codable, Hashable, Sendable {
    var unit: MeasureUnit
    /// How many true metres one point of the page is.
    var metres: Double
    /// Hidden with all the others of the notebook: on its page, and not drawn. Absent: shown.
    var hidden: Bool?

    init(unit: MeasureUnit, metres: Double, hidden: Bool? = nil) {
        (self.unit, self.metres, self.hidden) = (unit, metres, hidden)
    }

    /// The scale by which a line of `points` is `length` long. Nil when that is no scale.
    init?(points: CGFloat, are length: Double, _ unit: MeasureUnit) {
        self.init(unit: unit, metres: length * unit.metres / Double(points))
        guard points > 0, isGood else { return nil }
    }

    /// Never refuses: a notebook's list is read with it. A unit of a later build is told in
    /// metres, which is true as well, and a length that is none makes it no measurement.
    init(from decoder: Decoder) throws {
        let values = try? decoder.container(keyedBy: CodingKeys.self)
        unit = (try? values?.decode(MeasureUnit.self, forKey: .unit)) ?? .metre
        metres = (try? values?.decode(Double.self, forKey: .metres)) ?? 0
        hidden = try? values?.decodeIfPresent(Bool.self, forKey: .hidden)
    }

    var isGood: Bool { metres.isFinite && metres > 0 }

    /// The letters of the number on the page.
    static let letters: CGFloat = 17
    /// How dark the ground of a measured box is.
    static let ground: CGFloat = 0.08
    /// The line that sets the scale: blue.
    static let blue: [CGFloat] = [0.05, 0.33, 0.8, 1]
    /// A line shorter than this says nothing of what is under it.
    static let least: CGFloat = 4

    /// The number in its unit, of a length or an area in points.
    func value(of points: CGFloat, squared: Bool) -> Double {
        let one = metres / unit.metres
        return Double(points) * (squared ? one * one : one)
    }
}

nonisolated extension ShapeBody {
    /// How long a line is, along its way; how much a figure holds, up to its outer edge.
    func extent(in frame: CGRect) -> CGFloat {
        func long(_ way: [CGPoint]) -> CGFloat { zip(way, way.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } }
        if isLine {
            let way = way(in: frame)
            guard route == .curved, way.count == 4 else { return long(way) }
            return long((0...48).map { step in
                let t = CGFloat(step) / 48, u = 1 - t
                let parts = [u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t]
                return zip(way, parts).reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.0.x * $1.1, y: $0.y + $1.0.y * $1.1) }
            })
        }
        let box = frame.width * frame.height
        if form == .ellipse { return box * .pi / 4 }
        let corners = corners
        return box * abs(zip(corners, corners.dropFirst() + corners.prefix(1)).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }) / 2
    }

    /// The number a measurement shows, without its unit. Nil: it is none.
    func number(in frame: CGRect) -> String? {
        measure.map { MeasureUnit.number($0.value(of: extent(in: frame), squared: !isLine)) }
    }

    /// The number and its unit, as they stand on the page.
    func told(in frame: CGRect) -> TextBody? {
        guard let measure, let number = number(in: frame) else { return nil }
        var text = TextBody(string: "\(number) \(isLine ? measure.unit.short : measure.unit.square)", size: Measure.letters, colour: Array(colour.prefix(3)) + [1], rightToLeft: true)
        text.alignment = .middle
        return text
    }
}
