import CoreGraphics
import Foundation

/// Whether a pencil that hovers over the page shows what it will do there.
nonisolated enum HoverChoice: String, CaseIterable, Sendable {
    /// As the iPad's own settings have it for every app.
    case system, on, off

    static let key = "input.hover"

    static func chosen(in defaults: UserDefaults) -> HoverChoice { defaults.string(forKey: key).flatMap(Self.init) ?? .system }

    func isOn(asOnTheIPad iPad: Bool) -> Bool {
        switch self {
        case .system: iPad
        case .on: true
        case .off: false
        }
    }
}

/// What is shown under the tip of a pencil that hovers.
enum HoverMark: Equatable {
    /// The mark the tool leaves, as wide as its line; a broad nib is turned as the pencil is.
    case tip(CGFloat, broad: Bool)
    /// How much the eraser rubs out.
    case ring(CGFloat)
    /// The stroke or the thing that a touch would take.
    case taken

    /// PencilKit writes these itself, and only its own tip lies as their line will: a marker's line is as thick whichever
    /// way the pencil is turned. The ballpoint's line is the app's (`PenPressure`), and so is its tip.
    static func isCanvasOwn(_ kind: ToolKind) -> Bool { kind.inkType != nil && kind != .ballPen }

    /// `canvasShows`: the iPad is set to show such tips, so PencilKit shows its own.
    static func of(_ kind: ToolKind, _ style: ToolStyle, canvasShows: Bool) -> HoverMark? {
        if canvasShows, isCanvasOwn(kind) { return nil }
        return switch kind {
        case .ballPen, .pencil, .fountainPen, .calligraphy, .highlighter: .tip(style.drawn(of: kind), broad: kind == .fountainPen)
        case .shapes, .tape, .laser: .tip(style.width(of: kind), broad: false)
        case .eraser: style.eraser == .part ? .ring(style.width(of: kind)) : .taken
        case .lasso: .taken
        case .hand: nil
        }
    }

    /// The angle a broad nib lies at: the pencil's own turn around itself, where it tells it, and
    /// otherwise the side it leans to.
    static func angle(roll: CGFloat, azimuth: CGFloat) -> CGFloat { roll == 0 ? azimuth : roll }

    /// The nib around `at`: a circle, or a flat one that is a quarter as thick as it is wide.
    static func nib(_ width: CGFloat, at: CGPoint, angle: CGFloat?) -> CGPath {
        let thick = angle == nil ? width : max(1, width / 4)
        var way = CGAffineTransform(translationX: at.x, y: at.y).rotated(by: angle ?? 0)
        return CGPath(ellipseIn: CGRect(x: -width / 2, y: -thick / 2, width: width, height: thick), transform: &way)
    }
}

/// The words of what a hovering pencil shows.
enum HoverWords {
    static let title = "תצוגה מקדימה בריחוף"
    static let text = "כשהעט קרוב לדף רואים את הכלי, את העובי ואת מה שיימחק או ייבחר."

    static func name(of choice: HoverChoice) -> String {
        switch choice {
        case .system: "לפי האייפד"
        case .on: "תמיד"
        case .off: "כבוי"
        }
    }
}
