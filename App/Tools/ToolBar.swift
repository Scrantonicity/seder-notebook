import CoreGraphics
import Foundation

/// Where the bar of writing tools is docked: under the page (where it starts) or over it. The
/// student drags it; where it was left is kept on the iPad under `key`.
enum ToolBarDock: String, CaseIterable {
    case bottom, top

    static let key = "tools.dock"

    /// Where the bar docks when it is let go at height `y` of a page area `height` high: in
    /// the half it is in.
    static func after(dragEndingAt y: CGFloat, in height: CGFloat) -> ToolBarDock {
        y < height / 2 ? .top : .bottom
    }

    var other: ToolBarDock { self == .top ? .bottom : .top }
    /// What the key that moves the bar here says.
    var moveName: String { self == .top ? "הכלים למעלה" : "הכלים למטה" }
}

/// What stands in the bar of tools over a page area `width` points wide. The six tools always
/// do; undo and redo, and the saved pens, where there is room. What has none is behind the key
/// for more: the saved pens under 600 points and wherever they do not all fit, undo and redo
/// in a sliver beside another app.
struct ToolBarLayout: Equatable {
    /// A key of the bar, the least a control is to tap; the bar is one key high.
    static let key: CGFloat = 44
    /// Between the bar and the edge of the page area, and between the bar and the page.
    static let margin: CGFloat = 12
    /// A line between two groups of keys, with the room around it.
    static let divider: CGFloat = 9
    /// The room inside the bar's ends.
    static let padding: CGFloat = 4
    /// Under this width the saved pens are behind the key for more.
    static let folds: CGFloat = 600

    /// Undo and redo stand in the bar.
    let undo: Bool
    /// How many saved pens stand in the bar: all of them, or none.
    let pens: Int
    /// The saved pens are behind the key for more.
    let pensFolded: Bool

    init(undo: Bool, pens: Int, pensFolded: Bool) {
        (self.undo, self.pens, self.pensFolded) = (undo, pens, pensFolded)
    }

    init(width: CGFloat, savedPens: Int) {
        let room = width - 2 * Self.margin
        let withUndo = ToolBarLayout(undo: true, pens: 0, pensFolded: false)
        let withPens = ToolBarLayout(undo: true, pens: savedPens, pensFolded: false)
        let undo = withUndo.width <= room
        let pens = undo && savedPens > 0 && width >= Self.folds && withPens.width <= room
        self.init(undo: undo, pens: pens ? savedPens : 0, pensFolded: savedPens > 0 && !pens)
    }

    /// How wide the bar is: its keys, the lines between its groups and the room at its ends.
    var width: CGFloat {
        let tools = CGFloat(ToolKind.allCases.count)
        // The six tools and the key for more always; in a sliver they stand with no line between them.
        var width = 2 * Self.padding + (tools + 1) * Self.key
        if undo { width += 2 * Self.key + 2 * Self.divider }
        if pens > 0 { width += CGFloat(pens) * Self.key + Self.divider }
        return width
    }

    /// The room the canvas keeps free of pages for the bar, over the notebook's first page or
    /// under its last, so that every line of a page can be scrolled clear of it: the bar, its
    /// margin, and as much again between it and the page. Under the page the canvas reaches
    /// below the screen's safe area (`safeBottom`) and the bar stands above it. No bar, no room.
    static func room(dock: ToolBarDock, shown: Bool, safeBottom: CGFloat) -> (top: CGFloat, bottom: CGFloat) {
        guard shown else { return (0, 0) }
        let room = key + 2 * margin
        return dock == .top ? (room, 0) : (0, room + safeBottom)
    }
}

/// What stands open over the bar: the options of the tool in hand, or what is behind the key
/// for more. One thing at a time.
struct ToolBarOpen: Equatable {
    /// The tool whose options are open.
    var options: ToolKind?
    var more = false

    /// A tap on a tool. Another tool than the one in hand comes to hand, and whatever was open
    /// closes. The tool in hand opens its options, and closes them when they are open.
    mutating func tap(_ kind: ToolKind, in tools: ToolState) {
        let wasOpen = options == kind
        close()
        if tools.tap(kind), !wasOpen { options = kind }
    }

    /// The pencil asked for the choices of the tool in hand (a double tap, where the iPad is
    /// set so). The lasso has none.
    mutating func showOptions(in tools: ToolState) {
        close()
        if tools.tool.hasOptions { options = tools.tool }
    }

    mutating func close() {
        self = ToolBarOpen()
    }
}

/// One of the choices a tool's panel holds.
enum ToolOption: Equatable {
    case width, colour, line, smoothing, save, opacity, alwaysStraight, eraserMode, backToPen
}

/// Whether the pen in hand can be saved: there is room for it in the row, it is in the row
/// already, or the row is full (and for the eraser and the lasso, which are no pens).
enum PenSaving: Equatable {
    case open, saved, full
}

extension ToolState {
    var saving: PenSaving {
        guard let pen else { return .full }
        if savedPens.contains(pen) { return .saved }
        return savedPens.count < Favourites.limit ? .open : .full
    }
}

extension ToolKind {
    /// What the tool's panel of choices holds, from its top down. The lasso has no panel.
    var options: [ToolOption] {
        switch self {
        case .ballPen, .fountainPen: [.width, .colour, .line, .smoothing, .save]
        case .pencil: [.width, .colour]
        case .highlighter: [.width, .colour, .opacity, .alwaysStraight]
        case .eraser: [.eraserMode, .width, .backToPen]
        case .lasso: []
        }
    }

    var name: String {
        switch self {
        case .ballPen: "עט כדורי"
        case .fountainPen: "עט נובע"
        case .pencil: "עיפרון"
        case .highlighter: "מרקר"
        case .eraser: "מחק"
        case .lasso: "לאסו"
        }
    }
}

/// What a double tap or a squeeze of the pencil asks of the tools, by what the iPad's settings
/// say the gesture does: the eraser and back, the tool before this one, the choices of the tool
/// in hand, a small palette at the pencil's tip, or nothing.
enum PencilAsk: Equatable {
    case nothing, eraser, lastTool, options, palette

    /// What the gesture then does here, as the settings say it.
    var does: String {
        switch self {
        case .nothing: "לא עושה כאן דבר"
        case .eraser: "עוברת למחק, ובפעם הבאה חוזרת לכלי הקודם"
        case .lastTool: "עוברת לכלי הקודם"
        case .options: "פותחת את העובי והצבעים של הכלי שביד"
        case .palette: "פותחת ליד קצה העט לוח קטן: כלים, עובי וצבעים"
        }
    }
}

extension LineStyle {
    var name: String {
        switch self {
        case .solid: "רציף"
        case .dashed: "מקווקו"
        case .dotted: "מנוקד"
        }
    }
}

extension Smoothing {
    var name: String {
        switch self {
        case .off: "ללא"
        case .low: "מעט"
        case .medium: "בינוני"
        case .high: "הרבה"
        }
    }
}

extension EraserMode {
    var name: String {
        switch self {
        case .whole: "קו שלם"
        case .part: "חלקי"
        }
    }
}

/// What the bar of tools and the panels it opens say.
enum ToolWords {
    static let undo = "ביטול"
    static let redo = "חזרה"
    static let more = "עוד"
    static let width = "עובי"
    static let size = "גודל"
    static let colour = "צבע"
    static let otherColour = "צבע אחר"
    static let line = "סוג הקו"
    static let smoothing = "ייצוב הקו"
    static let opacity = "עוצמת הצבע"
    static let eraserMode = "מה נמחק"
    static let alwaysStraight = "תמיד ישר"
    static let backToPen = "חזרה לעט כשמרימים"
    static let savePen = "שמירת העט"
    static let penSaved = "העט שמור"
    static let pensFull = "יש כבר 8 עטים שמורים"
    static let savedPens = "עטים שמורים"
    static let savedPen = "עט שמור"
    static let remove = "הסרה"
    static let ruler = "סרגל"
    static let settings = "עט ואצבע"
}
