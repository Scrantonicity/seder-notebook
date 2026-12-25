import Foundation
import PencilKit

/// A pen the student keeps to come back to: the kind of ink, its colour and its width, whether
/// its line is whole, dashed or dotted, and how much it is steadied.
nonisolated struct FavouritePen: Codable, Hashable, Sendable {
    /// PencilKit's name for the ink: "com.apple.ink.pen", "com.apple.ink.marker", …
    var inkType: String
    /// Red, green, blue and alpha, as PencilKit keeps a colour: the way it looks on light
    /// paper. On dark paper the canvas turns it, as it turns the ink.
    var colour: [CGFloat]
    var width: CGFloat
    var line = LineStyle.solid
    var smoothing = Smoothing.off
    /// The ball pen's own line by direction, in the ink the fountain pen writes with too.
    var nib = false

    var kind: ToolKind { nib ? .ballPen : ToolKind(inkType: inkType) }

    private enum CodingKeys: String, CodingKey { case inkType, colour, width, line, smoothing, nib }
}

extension FavouritePen {
    /// A pen saved before pens had a line and a smoothing has a whole line and none. So has
    /// one whose line or smoothing this build does not know. One that says nothing of `nib` is the fountain pen's.
    nonisolated init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(inkType: try values.decode(String.self, forKey: .inkType), colour: try values.decode([CGFloat].self, forKey: .colour),
                  width: try values.decode(CGFloat.self, forKey: .width),
                  line: (try? values.decode(LineStyle.self, forKey: .line)) ?? .solid,
                  smoothing: (try? values.decode(Smoothing.self, forKey: .smoothing)) ?? .off,
                  nib: (try? values.decode(Bool.self, forKey: .nib)) ?? false)
    }
}

/// The row of saved pens, kept on the iPad. At most `limit` of them, in the order they were saved.
nonisolated enum Favourites {
    static let key = "tools.favourites"
    static let limit = 8

    static func load(from defaults: UserDefaults = .standard) -> [FavouritePen] {
        guard let data = defaults.data(forKey: key), let pens = try? JSONDecoder().decode([FavouritePen].self, from: data) else { return [] }
        return Array(pens.prefix(limit))
    }

    /// Keeps the row as given, up to its first `limit` pens.
    static func save(_ pens: [FavouritePen], to defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(Array(pens.prefix(limit))), forKey: key)
    }

    /// Saves a pen at the end of the row. False when the row is full: then nothing changes.
    /// A pen that is already in the row is not saved twice.
    @discardableResult
    static func add(_ pen: FavouritePen, in defaults: UserDefaults = .standard) -> Bool {
        let pens = load(from: defaults)
        if pens.contains(pen) { return true }
        guard pens.count < limit else { return false }
        save(pens + [pen], to: defaults)
        return true
    }

    static func remove(_ pen: FavouritePen, in defaults: UserDefaults = .standard) {
        save(load(from: defaults).filter { $0 != pen }, to: defaults)
    }
}

#if canImport(UIKit)
import UIKit

extension FavouritePen {
    /// The pen the tool picker holds. Nil for a tool that is not a pen: the eraser, the lasso,
    /// the ruler.
    init?(tool: any PKTool) {
        guard let tool = tool as? PKInkingTool else { return nil }
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        // Read as on a light screen, whatever this one is set to.
        guard tool.color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            .getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        self.init(inkType: tool.inkType.rawValue, colour: [red, green, blue, alpha], width: tool.width)
    }

    /// The pen for the tool picker (`selectedTool`). An ink this iPad does not have becomes a
    /// pen, and a width it does not allow becomes the nearest it does.
    func tool() -> PKInkingTool {
        let type = PKInkingTool.InkType(rawValue: inkType) ?? .pen
        let part = { (i: Int) in colour.indices.contains(i) ? colour[i] : (i == 3 ? 1 : 0) }
        let widths = type.validWidthRange
        return PKInkingTool(type, color: UIColor(red: part(0), green: part(1), blue: part(2), alpha: part(3)),
                            width: min(max(width, widths.lowerBound), widths.upperBound))
    }
}
#endif
