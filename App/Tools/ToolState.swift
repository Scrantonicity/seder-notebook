import CoreGraphics
import Foundation
import Observation
import PencilKit

/// The tools of the writing bar, in the order they stand in it.
nonisolated enum ToolKind: String, Codable, CaseIterable, Sendable {
    case ballPen, fountainPen, calligraphy, pencil, highlighter, eraser, lasso, shapes, tape, laser, hand

    /// The ink of a flat nib, wide and thin by the way the pencil is held, which iPadOS has since 26.
    static var nib: PKInk.InkType? {
        if #available(iOS 26, macOS 26, *) { .reed } else { nil }
    }

    /// The iPad has what the tool draws with.
    var isHere: Bool { self != .calligraphy || Self.nib != nil }

    /// Its line is thick and thin under the hand.
    var thickens: Bool { self == .ballPen || self == .fountainPen || self == .calligraphy }

    /// The ink the tool writes with. Nil for a tool that is no pen.
    var inkType: PKInk.InkType? {
        switch self {
        // The ink every notebook so far is written in. It thickens a little under pressure; with
        // `ToolStyle.even` the ball pen writes in `.monoline`, which does not at all.
        case .ballPen: .pen
        case .fountainPen: .fountainPen
        case .calligraphy: Self.nib ?? .fountainPen
        case .pencil: .pencil
        case .highlighter: .marker
        case .eraser, .lasso, .shapes, .tape, .laser, .hand: nil
        }
    }

    /// PencilKit's canvas takes the pencil itself with this tool. With the others the touch is
    /// the app's (`PageTouch`), or with the hand nobody's but the scroll's.
    var isCanvasTool: Bool { inkType != nil || self == .eraser }

    /// The tool that writes with an ink, by PencilKit's name for it ("com.apple.ink.pen").
    /// An ink that no tool here writes with is the ball pen's.
    init(inkType: String) {
        self = Self.allCases.first { $0.inkType?.rawValue == inkType } ?? .ballPen
    }

    /// Tapping the tool in hand opens its options. The hand has none.
    var hasOptions: Bool { self != .hand }

    /// The tool's three widths, thin to thick, in PencilKit's own measure. For the eraser, its
    /// three sizes. PencilKit's own width for each ink is the middle one (the pencil's is its
    /// thinnest).
    // ponytail: set from PencilKit's defaults, not under a hand; tune with a real Pencil.
    var widths: [CGFloat] {
        switch self {
        case .ballPen: [1, 3, 5]
        case .fountainPen: [2, 4, 8]
        case .calligraphy: [5, 8, 14] // the nib is no thinner
        case .pencil: [2.5, 4, 7]
        case .highlighter: [12, 20, 32]
        case .eraser: [18, 34, 60]
        case .shapes: [1.5, 3, 6]
        case .tape: [12, 24, 42]
        case .laser: [3, 6, 10]
        case .lasso, .hand: []
        }
    }

    /// All the widths one of the three can be set to, thin to thick, from the thinnest its ink has to
    /// the thickest: the stops of the slider, in numbers that are easy to remember. The three as they
    /// come are among them.
    var allWidths: [CGFloat] {
        let steps: [CGFloat] = switch self {
        case .ballPen: [0.3, 0.5, 0.7, 1, 1.5, 2, 3, 4, 5, 6, 8, 10, 15, 20, 25]
        case .fountainPen: [1.5, 2, 3, 4, 5, 6, 8, 10, 12, 15, 20, 25]
        case .calligraphy: [2, 3, 4, 5, 6, 8, 10, 12, 14, 18, 24, 30]
        case .pencil: [2.5, 3, 4, 5, 7, 10, 13, 16]
        case .highlighter: [5, 8, 12, 16, 20, 26, 32, 40]
        case .shapes: [0.5, 1, 1.5, 2, 3, 4, 6, 9, 14]
        case .tape: [2, 4, 6, 8, 12, 18, 24, 30, 36, 42, 48, 64]
        case .laser: [2, 3, 4, 6, 10, 13]
        case .eraser: [10, 14, 18, 24, 34, 46, 60, 80]
        case .lasso, .hand: []
        }
        return steps.filter(widthRange.contains) // the ends of an ink are PencilKit's to say
    }

    /// The width that is `share` of the way from the thinnest to the thickest, and the way to it.
    func width(at share: Double) -> CGFloat {
        let all = allWidths
        return all.isEmpty ? 0 : all[Int((min(max(share, 0), 1) * Double(all.count - 1)).rounded())]
    }

    func share(of width: CGFloat) -> Double {
        let all = allWidths
        guard all.count > 1, let place = all.indices.min(by: { abs(all[$0] - width) < abs(all[$1] - width) }) else { return 0 }
        return Double(place) / Double(all.count - 1)
    }

    /// The next stop up or down from a width, which may lie between two of them.
    func stop(after width: CGFloat, up: Bool) -> CGFloat {
        (up ? allWidths.first { $0 > width + 0.01 } ?? allWidths.last : allWidths.last { $0 < width - 0.01 } ?? allWidths.first) ?? width
    }

    /// Where a width stands on the slider; one that is no stop, as an earlier build let be chosen, between two.
    func sliding(_ width: CGFloat) -> Double {
        let all = allWidths
        guard all.count > 1, let above = all.firstIndex(where: { $0 >= width }) else { return all.count > 1 ? 1 : 0 }
        guard above > 0 else { return 0 }
        return (Double(above - 1) + (width - all[above - 1]) / (all[above] - all[above - 1])) / Double(all.count - 1)
    }

    /// The widths the tool can have at all.
    var widthRange: ClosedRange<CGFloat> {
        switch self {
        case .ballPen: 0.3...PKInk.InkType.pen.validWidthRange.upperBound // finer than PencilKit's: see `Nib`
        case .eraser: PKEraserTool.EraserType.fixedWidthBitmap.validWidthRange
        case .shapes: 0.5...24
        case .tape: 2...64
        case .laser: 2...14
        case .lasso, .hand: 0...0
        default: inkType?.validWidthRange ?? 0...0
        }
    }

    /// The tool's row of colours, each as red, green, blue and alpha.
    var colours: [[CGFloat]] {
        switch self {
        case .ballPen, .fountainPen, .calligraphy, .pencil, .shapes: Self.penColours
        case .highlighter: Self.highlighterColours
        case .tape: Self.tapeColours
        case .laser: Self.laserColours
        case .eraser, .lasso, .hand: []
        }
    }

    /// Black, blue, red, green, graphite, orange, purple, brown. The first three stand in the box of tools.
    static let penColours: [[CGFloat]] = [
        [0, 0, 0, 1], [0.05, 0.33, 0.8, 1], [0.84, 0.15, 0.16, 1], [0.1, 0.55, 0.26, 1],
        [0.35, 0.36, 0.38, 1], [0.95, 0.5, 0.05, 1], [0.48, 0.25, 0.7, 1], [0.5, 0.32, 0.18, 1],
    ]
    /// Where each of them stood when they were kept under `version` 1: black, graphite, blue, red, green.
    static let penColoursBefore = [0, 4, 1, 2, 3, 5, 6, 7]
    /// Yellow, green, pink, blue, orange, purple, blue-violet, grey.
    static let highlighterColours: [[CGFloat]] = [
        [1, 0.9, 0.1, 1], [0.45, 0.9, 0.4, 1], [1, 0.5, 0.75, 1], [0.4, 0.75, 1, 1], [1, 0.65, 0.2, 1], [0.75, 0.55, 1, 1], [0.5, 0.5, 1, 1], [0.6, 0.6, 0.62, 1],
    ]
    /// The colours every tool can take for its row, two rows of eight.
    static let readyColours: [[CGFloat]] = [
        [1, 0.95, 0.1, 1], [1, 0.62, 0.04, 1], [0.92, 0.2, 0.18, 1], [0.98, 0.06, 0.82, 1], [0.66, 0.96, 0.16, 1], [0.4, 0.72, 0.3, 1], [0.03, 0.46, 0.25, 1], [0.04, 0.44, 0.98, 1],
        [0.12, 0.28, 0.72, 1], [0.08, 0.04, 0.44, 1], [0.62, 0.04, 0.76, 1], [0.41, 0.18, 0.58, 1], [1, 1, 1, 1], [0.58, 0.58, 0.6, 1], [0, 0, 0, 1], [0.59, 0.4, 0.23, 1],
    ]

    /// Light blue, pink, green, orange.
    static let tapeColours: [[CGFloat]] = [[0.68, 0.84, 0.96, 1], [0.98, 0.76, 0.84, 1], [0.74, 0.89, 0.72, 1], [0.99, 0.82, 0.62, 1]]
    /// Red, blue, green, orange, purple.
    static let laserColours: [[CGFloat]] = [[1, 0.16, 0.16, 1], [0.1, 0.45, 1, 1], [0.1, 0.75, 0.3, 1], [1, 0.55, 0.05, 1], [0.65, 0.3, 0.95, 1]]
    /// A tool's row of colours is never longer.
    static let mostColours = 8

    /// The tool as it is before the student changes anything: a black ball pen and a black
    /// fountain pen of middle width, a thin graphite pencil, a yellow highlighter, an eraser of
    /// middle size that takes whole strokes and then gives the pen back. What can be steadied is, a little,
    /// until the student chooses otherwise; without it a stroke stays exactly as it was drawn.
    var defaultStyle: ToolStyle {
        switch self {
        case .pencil: ToolStyle(width: 0, colour: 4, smoothing: .low)
        case .ballPen, .fountainPen, .calligraphy, .highlighter: ToolStyle(smoothing: .low)
        case .eraser, .lasso, .shapes, .tape, .laser, .hand: ToolStyle()
        }
    }
}

nonisolated enum LineStyle: String, Codable, CaseIterable, Sendable { case solid, dashed, dotted }
/// How much a finished stroke is steadied.
nonisolated enum Smoothing: String, Codable, CaseIterable, Sendable { case off, low, medium, high }
/// What the eraser takes: the whole stroke it touches, or only the part under it.
nonisolated enum EraserMode: String, Codable, CaseIterable, Sendable { case whole, part }

/// What the shapes tool draws. An arrow is a line with a head; a connector is one that looks for
/// things to hold on to.
nonisolated enum Figure: String, Codable, CaseIterable, Sendable {
    case line, arrow, connector, rectangle, ellipse, triangle, star, diamond, polygon

    var isLine: Bool { self == .line || self == .arrow || self == .connector }

    /// The figures in the row of choices before its key to the rest: the ones drawn most, and in
    /// the last place the chosen one when it is not among them.
    static func quick(_ most: Int, with chosen: Figure) -> [Figure] {
        let first = Array([line, arrow, rectangle, ellipse, triangle].prefix(most))
        return first.contains(chosen) ? first : first.dropLast() + [chosen]
    }

    var form: ShapeBody.Form {
        switch self {
        case .line, .arrow, .connector: .line
        case .rectangle: .rectangle
        case .ellipse: .ellipse
        case .triangle: .triangle
        case .star: .star
        case .diamond: .diamond
        case .polygon: .polygon
        }
    }
}

/// What a line or a box drawn with the shapes tool is for, while the student measures: the line
/// whose true length is known, a length, an area.
nonisolated enum Measuring: Sendable {
    case scale, length, area

    /// The tool's look, as this is drawn: in its colour and width, whatever figure it was on.
    func style(over style: ToolStyle) -> ToolStyle {
        var own = style
        (own.figure, own.line, own.outlined, own.fill) = (self == .area ? .rectangle : .line, .solid, true, nil)
        if self == .area { own.fill = Array(style.ink(of: .shapes).prefix(3)) + [Measure.ground] }
        if self == .scale { (own.line, own.customColour, own.opacity) = (.dashed, Measure.blue, 1) }
        return own
    }
}

/// What the student chose for one tool. A tool reads the choices that are its own: the eraser
/// its size (`width`), its mode and `backToPen`; the highlighter `alwaysStraight`; the lasso none.
nonisolated struct ToolStyle: Codable, Equatable, Sendable {
    /// Which of the tool's three widths.
    var width = 1
    /// The three as the student set them, in any order; nil while they are the tool's own.
    var sizes: [CGFloat]?
    /// The width of a saved pen that is none of the three. While it is set, none of them is the chosen one.
    var customWidth: CGFloat?
    /// Which colour of the tool's row.
    var colour = 0
    /// The colour of a saved pen that is not in the row. While it is set, none of the row is the chosen one.
    var customColour: [CGFloat]?
    /// From 0.1 (faint) to 1 (the ink as PencilKit draws it).
    var opacity: CGFloat = 1
    var line = LineStyle.solid
    /// The ball pen's line has one width from end to end, however hard the pencil is pressed.
    var even = false
    var smoothing = Smoothing.off
    var eraser = EraserMode.whole
    /// The eraser stays in hand when the pencil lifts. Without it the tool that was in hand before
    /// the eraser comes back.
    var keepsErasing = false
    var backToPen: Bool { get { !keepsErasing } set { keepsErasing = !newValue } }
    /// The eraser takes the marker alone. Without it the marker goes first, and the ink under it
    /// with another pass.
    var onlyMarker = false
    /// A highlighter that rests on a word of the page's file marks along the words from there.
    var followsText = true
    /// Every highlighter stroke becomes the straight line between its ends; and every strip of tape.
    var alwaysStraight = false
    /// The row of colours as the student made it; nil while it is the tool's own.
    var row: [[CGFloat]]?
    /// What the shapes tool draws, and how.
    var figure = Figure.rectangle
    var sides = 6
    var outlined = true
    var fill: [CGFloat]?
    var startHead = ShapeBody.Head.none
    var endHead = ShapeBody.Head.arrow
    var route = ShapeBody.Route.elbow
    var pattern = TapeBody.Pattern.stripes
    /// The laser is a dot and leaves no trail.
    var dot = false
    /// The lasso draws a box from corner to corner, and no loop.
    var boxed = false

    /// The colours to choose from.
    func colours(of kind: ToolKind) -> [[CGFloat]] { row ?? kind.colours }

    /// The three widths to choose from.
    func widths(of kind: ToolKind) -> [CGFloat] { sizes ?? kind.widths }

    /// The width the tool draws with.
    func width(of kind: ToolKind) -> CGFloat {
        let range = kind.widthRange, widths = widths(of: kind)
        let width = customWidth ?? (widths.indices.contains(self.width) ? widths[self.width] : range.lowerBound)
        return min(max(width, range.lowerBound), range.upperBound)
    }

    /// The ink the tool draws with, by PencilKit's name for it. Nil for a tool that is no pen.
    func ink(for kind: ToolKind) -> PKInk.InkType? { kind == .ballPen && even && line == .solid ? .monoline : kind.inkType }

    /// How thick its line is on the paper, under a hand that presses neither lightly nor firmly.
    func drawn(of kind: ToolKind) -> CGFloat {
        let width = width(of: kind)
        return ink(for: kind)?.drawn(width) ?? width
    }

    /// The colour the tool draws with, its opacity in the alpha.
    func ink(of kind: ToolKind) -> [CGFloat] {
        let row = colours(of: kind)
        let colour = customColour ?? (row.indices.contains(self.colour) ? row[self.colour] : row.first ?? [0, 0, 0, 1])
        return Array(colour.prefix(3)) + [(colour.count > 3 ? colour[3] : 1) * opacity]
    }

    /// The style with every choice brought within what the tool has: a stored value may come
    /// from another build.
    func fitted(to kind: ToolKind) -> ToolStyle {
        var style = self
        if !kind.widths.isEmpty { style.width = min(max(width, 0), kind.widths.count - 1) }
        if let sizes, sizes.count != kind.widths.count || sizes == kind.widths || !sizes.allSatisfy({ $0.isFinite && $0 > 0 }) { style.sizes = nil }
        if let row {
            let good = row.filter { $0.count >= 3 && $0.allSatisfy(\.isFinite) }.prefix(ToolKind.mostColours)
            style.row = good.isEmpty || Array(good) == kind.colours ? nil : Array(good)
        }
        let colours = style.colours(of: kind)
        if !colours.isEmpty { style.colour = min(max(colour, 0), colours.count - 1) }
        style.sides = min(max(sides, ShapeBody.polygonSides.lowerBound), ShapeBody.polygonSides.upperBound)
        if let fill, fill.count < 3 || !fill.allSatisfy(\.isFinite) { style.fill = nil }
        // A figure with neither an outline nor a colour inside would not be seen.
        if style.fill == nil { style.outlined = true }
        style.opacity = opacity.isFinite ? min(max(opacity, 0.1), 1) : 1
        if let customWidth, !(customWidth.isFinite && customWidth > 0) { style.customWidth = nil }
        if let customColour, customColour.count < 3 || !customColour.allSatisfy(\.isFinite) { style.customColour = nil }
        return style
    }
}

/// A tool that stands in the bar: a kind of tool, or one more of a kind that stands there already,
/// with a colour, a width and a line of its own.
nonisolated struct ToolSlot: Hashable, Sendable {
    /// So many more of one kind there can be.
    static let mostCopies = 4

    let kind: ToolKind
    /// 0 for the tool itself; from 1 on, one more like it.
    let copy: Int

    init(_ kind: ToolKind, copy: Int = 0) { (self.kind, self.copy) = (kind, copy) }

    /// Its name in what is kept: "ballPen", "ballPen.1". A build that knows no copies reads the
    /// first and passes over the second.
    var rawValue: String { copy == 0 ? kind.rawValue : "\(kind.rawValue).\(copy)" }

    init?(rawValue: String) {
        let parts = rawValue.split(separator: ".", omittingEmptySubsequences: false)
        guard let kind = ToolKind(rawValue: String(parts[0])) else { return nil }
        guard parts.count > 1 else { self.init(kind); return }
        guard parts.count == 2, kind.canBeCopied, let copy = Int(parts[1]), (1...Self.mostCopies).contains(copy) else { return nil }
        self.init(kind, copy: copy)
    }
}

extension ToolKind {
    /// The bar can hold it more than once: the pens, the eraser, and the lasso, a loop beside a box.
    nonisolated var canBeCopied: Bool { isCanvasTool || self == .lasso }
}

/// The writing tools as the student left them: the tool in hand and the one before it, each
/// tool's choices, the last colours picked, the saved pens, and whether holding the pencil
/// still at the end of a stroke straightens it.
///
/// Kept on the iPad, one key to a concern, each value with the version of its shape so that a
/// later build can tell an older value. The choices are the same in every notebook; which tool
/// is in hand, with its width and colour, is remembered for each notebook.
@Observable
final class ToolState {
    static let stylesKey = "tools.styles"
    static let copiesKey = "tools.copies"
    static let notebooksKey = "tools.notebooks"
    static let ownColoursKey = "tools.recentColours"
    static let holdKey = "tools.hold"
    static let barKey = "tools.bar"
    static let boardBarKey = "tools.boardBar"
    static let arcKey = "tools.arc"
    static let steadyingKey = "tools.steadying"
    /// The version written with every value. A build that changes a value's shape raises it
    /// and reads the lower ones.
    static let version = 2
    /// So many colours of the student's own are kept.
    static let mostOwnColours = 48
    /// The shortest and the longest the pencil must rest for a stroke to be straightened.
    static let dwellRange: ClosedRange<TimeInterval> = 0.3...1

    /// The tool in hand, as it stands in the bar.
    private(set) var hand = ToolSlot(.ballPen)
    /// The one that was in hand before it.
    private(set) var last = ToolSlot(.ballPen)
    var tool: ToolKind { hand.kind }
    var before: ToolKind { last.kind }
    /// The choices of every tool there is: one of each kind, and those the student added.
    private(set) var styles: [ToolSlot: ToolStyle]
    /// Which tool of a kind was in hand last, where there is more than one.
    private var recent: [ToolKind: ToolSlot] = [:]
    /// The colours the student made, for every tool, in the order they were made.
    private(set) var ownColours: [[CGFloat]]
    private(set) var savedPens: [FavouritePen]
    /// The tools that stand in the bar, in their order. The others are behind its last key.
    private(set) var bar: [ToolSlot]
    /// The tool last taken from behind the last key: it stands in the bar beside that key.
    private(set) var guest: ToolSlot?
    /// The tools are over a board, whose bar the student arranges by itself.
    private(set) var onBoard = false
    /// The arc around the pencil's tip.
    var arc: PencilArc { didSet { if arc != oldValue { Self.write(arc.kept, Self.arcKey, to: defaults) } } }
    /// Whether resting the pencil at the end of a stroke straightens it or makes it a figure.
    var snapsOnHold: Bool { didSet { keepHold() } }
    private(set) var dwell: TimeInterval
    /// What the shapes tool measures, while it does. Not kept: a notebook opens to be written in.
    private(set) var measuring: Measuring?
    /// The tool that comes back when the measuring is over.
    @ObservationIgnored private var beforeMeasuring: ToolKind?
    /// How many times the eraser gave the pen back by itself. Not kept.
    private(set) var returns = 0
    /// How many times going back and forth over the ink took it away.
    private(set) var scribbles = 0
    func scribbled() { scribbles += 1 }
    /// The page is dark: PencilKit draws each ink in the colour that reads there (`shown`). The
    /// canvas tells; it is not kept.
    var darkPaper = false

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let notebook: UUID?

    private static weak var last: ToolState?

    /// The tools of `notebook`, for a view to hold. SwiftUI makes a view's first value each time
    /// it makes the view and keeps only the first: while that one is held, it is given again and
    /// nothing is read.
    static func held(defaults: UserDefaults, notebook: UUID? = nil) -> ToolState {
        if let last, last.defaults === defaults, last.notebook == notebook { return last }
        let tools = ToolState(defaults: defaults, notebook: notebook)
        last = tools
        return tools
    }

    /// The tools as they were left, and in hand what `notebook` had in hand. A notebook that
    /// was never written in starts with the ball pen.
    init(defaults: UserDefaults = .standard, notebook: UUID? = nil) {
        (self.defaults, self.notebook) = (defaults, notebook)
        Self.bringForward(defaults)
        let stored = Self.read(Self.stylesKey, from: defaults) as? [String: Any] ?? [:]
        let copies = Self.read(Self.copiesKey, from: defaults) as? [String: Any] ?? [:]
        var styles: [ToolSlot: ToolStyle] = [:]
        for slot in ToolKind.allCases.map({ ToolSlot($0) }) + copies.keys.compactMap(ToolSlot.init(rawValue:)) {
            let kind = slot.kind
            // A stored style lies over the tool's own, so a choice it does not hold (a build
            // before the choice existed) is the tool's own. One that cannot be read at all is too.
            let own = Self.object(kind.defaultStyle) as? [String: Any] ?? [:]
            let merged = own.merging((slot.copy == 0 ? stored : copies)[slot.rawValue] as? [String: Any] ?? [:]) { $1 }
            styles[slot] = (Self.decode(ToolStyle.self, merged) ?? kind.defaultStyle).fitted(to: kind)
        }
        self.styles = styles
        ownColours = Array(((Self.read(Self.ownColoursKey, from: defaults) as? [[Double]]) ?? [])
            .map { $0.map { CGFloat($0) } }.filter { $0.count >= 3 && $0.allSatisfy(\.isFinite) }.prefix(Self.mostOwnColours))
        savedPens = Favourites.load(from: defaults)
        let hold = Self.read(Self.holdKey, from: defaults) as? [String: Any] ?? [:]
        snapsOnHold = hold["on"] as? Bool ?? true
        dwell = Self.fitted(dwell: hold["dwell"] as? Double ?? 0.6)
        let kept = Self.keptBar(in: defaults).filter { $0.kind.isHere && styles[$0] != nil }
        bar = kept.isEmpty ? Self.ownBar : kept
        arc = PencilArc(kept: Self.read(Self.arcKey, from: defaults))

        let records = Self.read(Self.notebooksKey, from: defaults) as? [String: Any] ?? [:]
        if let notebook, let record = Self.decode(InHand.self, records[notebook.uuidString]) {
            func slot(_ name: String, _ copy: Int?) -> ToolSlot {
                let kind = ToolKind(rawValue: name) ?? .ballPen, slot = ToolSlot(kind, copy: copy ?? 0)
                return styles[slot] == nil ? ToolSlot(kind) : slot
            }
            (hand, last) = (slot(record.tool, record.copy), slot(record.before, record.beforeCopy))
            var style = style
            (style.width, style.customWidth) = (record.width ?? style.width, record.customWidth)
            (style.colour, style.customColour) = (record.colour ?? style.colour, record.customColour)
            self.styles[hand] = style.fitted(to: tool)
            if !bar.contains(hand) { guest = hand }
        }
    }

    // MARK: Which tools stand in the bar

    /// Most used first: where few fit, those that stand are the pen, the highlighter and the eraser.
    static let ownBar = [ToolKind.ballPen, .highlighter, .eraser, .pencil, .lasso, .shapes].map { ToolSlot($0) }

    /// The tools stand over a board, or over a notebook again: each has its bar, and what is
    /// arranged in one is not in the other.
    func stand(onBoard: Bool) {
        guard onBoard != self.onBoard else { return }
        self.onBoard = onBoard
        bar = Self.keptBar(in: defaults, onBoard: onBoard).filter { styles[$0] != nil }
        guest = bar.contains(hand) ? nil : hand
    }

    /// The bar as it was left.
    static func keptBar(in defaults: UserDefaults = .standard, onBoard: Bool = false) -> [ToolSlot] {
        let kept = (read(onBoard ? boardBarKey : barKey, from: defaults) as? [String])?.compactMap(ToolSlot.init(rawValue:)) ?? []
        return kept.isEmpty ? ownBar : kept.enumerated().filter { kept.firstIndex(of: $1) == $0 }.map(\.element)
    }

    /// The tools that are behind the last key when `most` fit in the bar.
    func away(most: Int = .max) -> [ToolSlot] {
        let shown = shown(most: most)
        return (bar + folded).filter { !shown.contains($0) }
    }

    /// The tools the student took out of the bar.
    var folded: [ToolSlot] {
        ToolKind.allCases.flatMap { kind in (0...ToolSlot.mostCopies).map { ToolSlot(kind, copy: $0) } }
            .filter { $0.kind.isHere && styles[$0] != nil && !bar.contains($0) }
    }

    /// The tools to show where `most` fit: the bar's, and the guest. The one in hand is always there.
    func shown(most: Int = .max) -> [ToolSlot] {
        let all = bar + (guest.map { [$0] } ?? [])
        guard all.count > most else { return all }
        let first = Array(all.prefix(max(most, 1)))
        return first.contains(hand) ? first : first.dropLast() + [hand]
    }

    /// The kinds of tools in the bar, each once.
    var kinds: [ToolKind] {
        var kinds: [ToolKind] = []
        for slot in shown() where !kinds.contains(slot.kind) { kinds.append(slot.kind) }
        return kinds
    }

    /// The bar's pages where `most` tools fit in it: first those that stand in it, then the others.
    func pages(most: Int) -> [[ToolSlot]] {
        let away = away(most: most), most = max(most, 1)
        return [shown(most: most)] + stride(from: 0, to: away.count, by: most).map { Array(away.dropFirst($0).prefix(most)) }
    }

    /// The bar as the student arranged it. One tool always stays.
    func setBar(_ new: [ToolSlot]) {
        guard !new.isEmpty, Set(new).count == new.count, new.allSatisfy({ styles[$0] != nil }) else { return }
        bar = new
        guest = guest.flatMap { new.contains($0) ? nil : $0 } ?? (new.contains(hand) ? nil : hand)
        Self.write(new.map(\.rawValue), onBoard ? Self.boardBarKey : Self.barKey, to: defaults)
    }

    /// One more tool like this can be added.
    func canCopy(_ slot: ToolSlot) -> Bool {
        slot.kind.canBeCopied && styles.keys.count { $0.kind == slot.kind } <= ToolSlot.mostCopies
    }

    /// One more tool like this one, with its choices as they are now, beside it in the bar. From
    /// here on each has its own. Nil when there are as many as there can be.
    @discardableResult
    func copy(_ slot: ToolSlot) -> ToolSlot? {
        guard slot.kind.canBeCopied, let style = styles[slot],
              let new = (1...ToolSlot.mostCopies).map({ ToolSlot(slot.kind, copy: $0) }).first(where: { styles[$0] == nil }) else { return nil }
        styles[new] = style
        keepStyles()
        var bar = bar
        bar.insert(new, at: bar.firstIndex(of: slot).map { $0 + 1 } ?? bar.count)
        setBar(bar)
        return new
    }

    /// One that was added goes for good; the first of a kind never does. What was in hand is then
    /// the first of its kind.
    func remove(_ slot: ToolSlot) {
        guard slot.copy > 0, styles[slot] != nil else { return }
        let first = ToolSlot(slot.kind)
        if hand == slot { (hand, guest) = (first, bar.contains(first) ? nil : first) }
        if last == slot { last = first }
        if guest == slot { guest = nil }
        recent[slot.kind] = nil
        let bar = bar.filter { $0 != slot }
        setBar(bar.isEmpty ? [first] : bar)
        styles[slot] = nil
        keepStyles()
        keepHand()
    }

    /// The tools as on a new iPad, once what was kept of them was cleared (`StartOver`).
    func startOver() {
        let new = ToolState(defaults: defaults, notebook: notebook)
        new.stand(onBoard: onBoard)
        (hand, last, styles, recent) = (new.hand, new.last, new.styles, [:])
        (ownColours, savedPens, dwell) = (new.ownColours, new.savedPens, new.dwell)
        (bar, guest) = (new.bar, new.guest)
        (snapsOnHold, arc) = (new.snapsOnHold, new.arc)
    }

    // MARK: What a view reads

    func style(of slot: ToolSlot) -> ToolStyle { styles[slot] ?? slot.kind.defaultStyle }
    func style(of kind: ToolKind) -> ToolStyle { style(of: slot(of: kind)) }

    /// The tool of a kind: the one in hand, or the one of them that was in hand last.
    private func slot(of kind: ToolKind) -> ToolSlot { hand.kind == kind ? hand : recent[kind] ?? ToolSlot(kind) }

    /// The choices of the tool in hand. Setting it keeps them; the simple ones (opacity, line,
    /// smoothing, the eraser's mode, the two switches) are set through it.
    var style: ToolStyle {
        get { style(of: hand) }
        set {
            styles[hand] = newValue.fitted(to: tool)
            keepStyles()
            keepHand()
        }
    }

    /// How long the pencil must rest at the end of a stroke for it to be straightened; nil
    /// when the student turned that off.
    var hold: TimeInterval? { snapsOnHold ? dwell : nil }

    /// The tool in hand as a pen to save: nil for the eraser and the lasso.
    var pen: FavouritePen? {
        guard let ink = style.ink(for: tool) else { return nil }
        return FavouritePen(inkType: ink.rawValue, colour: style.ink(of: tool), width: style.width(of: tool), line: style.line, smoothing: style.smoothing)
    }

    // MARK: What a view asks for

    /// A tap on a tool of the bar. It comes to hand. True when it was in hand already: then
    /// the bar opens its options.
    @discardableResult
    func tap(_ kind: ToolKind) -> Bool { tap(slot(of: kind)) }

    @discardableResult
    func tap(_ slot: ToolSlot) -> Bool {
        if measuring != nil {
            // The shapes tool, tapped while it measures, draws figures again.
            (measuring, beforeMeasuring) = (nil, nil)
            if slot == hand { return false }
        }
        guard slot != hand else { return slot.kind.hasOptions }
        (last, hand) = (hand, slot)
        recent[slot.kind] = slot
        if !bar.contains(slot) { guest = slot }
        keepHand()
        return false
    }

    /// The shapes tool comes to hand to measure with.
    func measure(_ what: Measuring) {
        let was = measuring == nil && tool != .shapes ? tool : beforeMeasuring
        if tool != .shapes { tap(.shapes) }
        (measuring, beforeMeasuring) = (what, was)
    }

    /// The measuring is over, and the tool that was in hand before it is again.
    func stopMeasuring() {
        guard measuring != nil else { return }
        let was = beforeMeasuring
        (measuring, beforeMeasuring) = (nil, nil)
        if let was { tap(was) }
    }

    /// One of the three widths of the tool in hand (or sizes, for the eraser).
    func chooseWidth(_ index: Int) {
        guard tool.widths.indices.contains(index) else { return }
        var style = style
        (style.width, style.customWidth) = (index, nil)
        self.style = style
    }

    /// The chosen one of the three widths becomes another, within `tool.widthRange`, and stays so.
    func setWidth(_ width: CGFloat) {
        guard width.isFinite, !tool.widths.isEmpty else { return }
        var style = style, sizes = style.widths(of: tool)
        sizes[style.width] = min(max(width, tool.widthRange.lowerBound), tool.widthRange.upperBound)
        (style.sizes, style.customWidth) = (sizes, nil)
        self.style = style
    }


    /// One of the row of colours of the tool in hand.
    func chooseColour(_ index: Int) {
        guard style.colours(of: tool).indices.contains(index) else { return }
        var style = style
        (style.colour, style.customColour) = (index, nil)
        self.style = style
    }

    /// A colour from the page of colours: red, green, blue and, if given, alpha. It takes the place
    /// of the chosen one in the tool's row; one that stands there already is chosen.
    func setColour(_ colour: [CGFloat]) {
        guard !tool.colours.isEmpty, colour.count >= 3, colour.allSatisfy(\.isFinite) else { return }
        var style = style, row = style.colours(of: tool)
        if let there = row.firstIndex(where: { Self.same($0, colour) }) { return chooseColour(there) }
        row[min(max(style.colour, 0), row.count - 1)] = colour
        (style.row, style.customColour) = (row, nil)
        self.style = style
    }

    /// A colour the student made joins their own, after the others; with 48 of them the first goes.
    /// `place`: the one it is instead of.
    func keepColour(_ colour: [CGFloat], at place: Int? = nil) {
        guard colour.count >= 3, colour.allSatisfy(\.isFinite) else { return }
        if let place, ownColours.indices.contains(place) { ownColours[place] = colour } else {
            guard !ownColours.contains(where: { Self.same($0, colour) }) else { return }
            ownColours = Array((ownColours + [colour]).suffix(Self.mostOwnColours))
        }
        keepOwnColours()
    }

    func forgetColour(at place: Int) {
        guard ownColours.indices.contains(place) else { return }
        ownColours.remove(at: place)
        keepOwnColours()
    }

    private func keepOwnColours() {
        Self.write(ownColours.map { $0.map { Double($0) } }, Self.ownColoursKey, to: defaults)
    }

    /// One more colour at the end of the tool's row, to be made the one the student wants: the first
    /// of the ready ones that is not in it.
    func addColour() {
        let row = style.colours(of: tool)
        if let new = ToolKind.readyColours.first(where: { ready in !row.contains { Self.same($0, ready) } }) { addColour(new) }
    }

    /// A colour joins the end of the tool's row and is the one in hand. False when the row is full.
    @discardableResult
    func addColour(_ colour: [CGFloat]) -> Bool {
        var row = style.colours(of: tool)
        guard !tool.colours.isEmpty, row.count < ToolKind.mostColours, colour.count >= 3, colour.allSatisfy(\.isFinite) else { return false }
        if let there = row.firstIndex(where: { Self.same($0, colour) }) { chooseColour(there); return true }
        row.append(colour)
        var style = style
        (style.row, style.colour, style.customColour) = (row, row.count - 1, nil)
        self.style = style
        return true
    }

    /// A colour of the row becomes another.
    func changeColour(_ index: Int, to colour: [CGFloat]) {
        var row = style.colours(of: tool)
        guard row.indices.contains(index), colour.count >= 3, colour.allSatisfy(\.isFinite) else { return }
        row[index] = colour
        style.row = row
    }

    /// A colour leaves the row. The last one stays: a tool always has a colour.
    func removeColour(_ index: Int) {
        var style = style, row = style.colours(of: tool)
        guard row.indices.contains(index), row.count > 1 else { return }
        row.remove(at: index)
        style.row = row
        if style.colour > index || style.colour == row.count { style.colour -= 1 }
        self.style = style
    }

    /// The tool's row as it came.
    func resetColours() {
        style.row = nil
    }

    /// The steadying that a pen has until the student gives it one of its own. Where tools were kept and
    /// this was not, a build kept them in which no pen came steadied.
    var steadying: Smoothing {
        (Self.read(Self.steadyingKey, from: defaults) as? String).flatMap(Smoothing.init(rawValue:))
            ?? (defaults.object(forKey: Self.stylesKey) == nil ? .low : .off)
    }

    /// A pen has a steadying of its own, which one for all of them would take away.
    var hasOwnSteadying: Bool { steadied.contains { style(of: $0).smoothing != steadying } }

    /// `resets`: also the pens that have one of their own.
    func setSteadying(_ level: Smoothing, resets: Bool) {
        for slot in steadied where resets || style(of: slot).smoothing == steadying { styles[slot, default: slot.kind.defaultStyle].smoothing = level }
        Self.write(level.rawValue, Self.steadyingKey, to: defaults)
        keepStyles()
        keepHand()
    }

    private var steadied: [ToolSlot] { styles.keys.filter { $0.kind.options.contains(.smoothing) } }

    func setDwell(_ seconds: TimeInterval) {
        dwell = Self.fitted(dwell: seconds)
        keepHold()
    }

    /// The pencil lifted. After erasing, with the eraser's "back to my pen" on, the pen that was
    /// in hand before the eraser is in hand again and is returned (the ball pen, when it was the
    /// lasso); else nil, and nothing changes.
    @discardableResult
    func liftedAfterErasing() -> ToolKind? {
        guard tool == .eraser, style.backToPen, before != .eraser else { return nil }
        tap(before == .lasso || before == .hand ? slot(of: .ballPen) : last)
        returns += 1
        return tool
    }

    /// A double tap on the pencil, set on the iPad to switch to the eraser: the eraser comes
    /// to hand, and from the eraser the tool before it. Returns the tool now in hand.
    @discardableResult
    func doubleTapForEraser() -> ToolKind {
        tap(tool != .eraser ? slot(of: .eraser) : before != .eraser ? last : slot(of: .ballPen))
        return tool
    }

    /// A double tap on the pencil, set on the iPad to switch to the last tool.
    @discardableResult
    func doubleTapForLastTool() -> ToolKind {
        tap(last)
        return tool
    }

    // MARK: Saved pens

    /// Saves the pen in hand at the end of the row. False when the row is full, or when the
    /// tool in hand is no pen: then nothing changes.
    @discardableResult
    func savePen() -> Bool {
        guard let pen, Favourites.add(pen, in: defaults) else { return false }
        savedPens = Favourites.load(from: defaults)
        return true
    }

    func forget(_ pen: FavouritePen) {
        Favourites.remove(pen, in: defaults)
        savedPens = Favourites.load(from: defaults)
    }

    /// A saved pen comes to hand: its tool, with its width, colour, line and smoothing.
    func take(_ pen: FavouritePen) {
        let kind = ToolKind(inkType: pen.inkType)
        tap(kind)
        var style = style(of: kind)
        if let index = style.widths(of: kind).firstIndex(where: { abs($0 - pen.width) < 0.01 }) {
            (style.width, style.customWidth) = (index, nil)
        } else {
            style.customWidth = pen.width
        }
        if let index = style.colours(of: kind).firstIndex(where: { Self.same($0, pen.colour) }) {
            (style.colour, style.customColour) = (index, nil)
        } else {
            style.customColour = Array(pen.colour.prefix(3)) + [1]
        }
        style.opacity = pen.colour.count > 3 ? pen.colour[3] : 1
        (style.line, style.smoothing, style.even) = (pen.line, pen.smoothing, pen.inkType == PKInk.InkType.monoline.rawValue)
        self.style = style
    }

    // MARK: Keeping

    /// What a notebook had in hand.
    private nonisolated struct InHand: Codable {
        var tool: String
        var before: String
        var width: Int?
        var customWidth: CGFloat?
        var colour: Int?
        var customColour: [CGFloat]?
        /// Which of the tools of that kind, where the student added one.
        var copy: Int?
        var beforeCopy: Int?
    }

    /// The tools the student added are kept beside the others: a build that knows none reads its own.
    private func keepStyles() {
        if defaults.object(forKey: Self.steadyingKey) == nil { Self.write(steadying.rawValue, Self.steadyingKey, to: defaults) }
        for (key, copies) in [(Self.stylesKey, false), (Self.copiesKey, true)] {
            let kept = styles.filter { ($0.key.copy > 0) == copies }.map { ($0.key.rawValue, $0.value) }
            Self.write(Self.object(Dictionary(uniqueKeysWithValues: kept)), key, to: defaults)
        }
    }

    // ponytail: a deleted notebook's line stays in the list (some hundred bytes); clear them
    // against the store's notebooks if the list ever grows large.
    private func keepHand() {
        guard let notebook else { return }
        var records = Self.read(Self.notebooksKey, from: defaults) as? [String: Any] ?? [:]
        let record = InHand(tool: tool.rawValue, before: before.rawValue, width: style.width, customWidth: style.customWidth,
                            colour: style.colour, customColour: style.customColour,
                            copy: hand.copy == 0 ? nil : hand.copy, beforeCopy: last.copy == 0 ? nil : last.copy)
        records[notebook.uuidString] = Self.object(record)
        Self.write(records, Self.notebooksKey, to: defaults)
    }

    private func keepHold() {
        Self.write(["on": snapsOnHold, "dwell": dwell], Self.holdKey, to: defaults)
    }

    private static func fitted(dwell: TimeInterval) -> TimeInterval {
        dwell.isFinite ? min(max(dwell, dwellRange.lowerBound), dwellRange.upperBound) : 0.6
    }

    /// Two colours that look the same: their red, green and blue, whatever their alpha.
    private static func same(_ a: [CGFloat], _ b: [CGFloat]) -> Bool {
        a.count >= 3 && b.count >= 3 && zip(a.prefix(3), b.prefix(3)).allSatisfy { abs($0 - $1) < 0.002 }
    }

    // A value is kept as JSON: {"version": 2, "value": …}.

    /// What an earlier build kept, brought to the shape of this one: until version 2 the row of the
    /// pens' colours stood in another order, and a colour is kept by its place.
    private static func bringForward(_ defaults: UserDefaults) {
        let pens = Set(ToolKind.allCases.filter { $0.colours == ToolKind.penColours }.map(\.rawValue))
        // A row the student made stands as it was, and so do the places in it.
        let own = Set((read(stylesKey, from: defaults) as? [String: [String: Any]] ?? [:]).filter { $1["row"] != nil }.keys)
        func moved(_ choice: [String: Any]) -> [String: Any] {
            guard choice["row"] == nil, let place = choice["colour"] as? Int, ToolKind.penColoursBefore.indices.contains(place) else { return choice }
            return choice.merging(["colour": ToolKind.penColoursBefore[place]]) { $1 }
        }
        for key in [stylesKey, copiesKey, notebooksKey] {
            guard let data = defaults.data(forKey: key), let kept = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let version = kept["version"] as? Int, version < 2, var value = kept["value"] as? [String: Any] else { continue }
            for (name, choice) in value {
                guard let choice = choice as? [String: Any] else { continue }
                // A notebook's own line names the tool; a tool's own is under its name.
                let kind = key == notebooksKey ? choice["tool"] as? String : name.split(separator: ".").first.map(String.init)
                if let kind, pens.contains(kind), key != notebooksKey || !own.contains(kind) { value[name] = moved(choice) }
            }
            write(value, key, to: defaults)
        }
    }

    private static func read(_ key: String, from defaults: UserDefaults) -> Any? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["value"]
    }

    private static func write(_ value: Any?, _ key: String, to defaults: UserDefaults) {
        guard let value else { return }
        let kept: [String: Any] = ["version": version, "value": value]
        guard JSONSerialization.isValidJSONObject(kept) else { return }
        defaults.set(try? JSONSerialization.data(withJSONObject: kept), forKey: key)
    }

    private static func object<Value: Encodable>(_ value: Value) -> Any? {
        (try? JSONEncoder().encode(value)).flatMap { try? JSONSerialization.jsonObject(with: $0) }
    }

    private static func decode<Value: Decodable>(_ type: Value.Type, _ object: Any?) -> Value? {
        guard let object, JSONSerialization.isValidJSONObject(object), let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

#if canImport(UIKit)
import UIKit

extension ToolState {
    // A colour is kept as it is on light paper, like the ink itself. On dark paper PencilKit
    // draws every ink in another colour, black as white, by a rule of its own.

    /// A kept colour as the ink of it looks on the paper.
    func shown(_ ink: [CGFloat]) -> [CGFloat] {
        darkPaper ? Self.convert(ink, from: .light, to: .dark) : ink
    }

    /// A colour picked for its look on the paper, as it is kept.
    func kept(_ picked: [CGFloat]) -> [CGFloat] {
        darkPaper ? Self.convert(picked, from: .dark, to: .light) : picked
    }

    private static func convert(_ colour: [CGFloat], from: UIUserInterfaceStyle, to: UIUserInterfaceStyle) -> [CGFloat] {
        guard colour.count >= 3 else { return colour }
        let converted = PKInkingTool.convertColor(UIColor(red: colour[0], green: colour[1], blue: colour[2], alpha: 1), from: from, to: to)
        var (red, green, blue): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        guard converted.getRed(&red, green: &green, blue: &blue, alpha: nil) else { return colour }
        return [red, green, blue].map { min(max($0, 0), 1) } + colour.dropFirst(3)
    }

    /// The tool the canvas draws with (`PKCanvasView.tool`), for the tool in hand.
    var canvasTool: any PKTool { Self.canvasTool(tool, style) }

    /// A pen in its colour and width; an eraser that takes whole strokes, or one of the chosen
    /// size that takes what is under it; the lasso.
    static func canvasTool(_ kind: ToolKind, _ style: ToolStyle) -> any PKTool {
        if let ink = style.ink(for: kind) {
            let colour = style.ink(of: kind)
            return PKInkingTool(ink, color: UIColor(red: colour[0], green: colour[1], blue: colour[2], alpha: colour[3]), width: style.width(of: kind))
        }
        // While the app takes the touch itself the canvas holds the tool that can leave no mark.
        if kind != .eraser { return PKLassoTool() }
        return style.eraser == .whole ? PKEraserTool(.vector) : PKEraserTool(.fixedWidthBitmap, width: style.width(of: kind))
    }
}
#endif
