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

/// What stands in the bar of tools over a page area `width` points wide. The student's
/// tools do, as many as fit. Beside them, where there is room: undo and redo; the quick strip of the tool in hand
/// (its first colours and its three widths), in the bar's own row where it fits and as a row
/// of its own where not; and from 600 points as many saved pens as fit, with a key that saves
/// the pen in hand. What has no room is behind the last key.
struct ToolBarLayout: Equatable {
    /// Where the quick strip of the tool in hand is.
    enum Strip: Equatable {
        /// In the bar's own row, after the tools.
        case inRow
        /// A row of its own, at the bar's side towards the page.
        case row
        /// A row of its own with the colours only: the widths are in the tool's panel.
        case short
    }

    /// A key of the bar is this wide, the least a control is to tap.
    static let key: CGFloat = 44
    /// The bar is this high, and so is every key in it.
    static let height: CGFloat = 64
    /// The quick strip as a row of its own, and the room between it and the bar.
    static let stripHeight: CGFloat = 52
    static let gap: CGFloat = 4
    /// Between the bar and the edge of the page area, and between the bar and the page.
    static let margin: CGFloat = 12
    /// A line between two groups of keys, with the room around it.
    static let divider: CGFloat = 9
    /// From this width on the quick strip stands in the bar's own row, when the tools leave it room.
    static let wide: CGFloat = 900
    /// Under this width the saved pens are behind the last key.
    static let folds: CGFloat = 600
    /// How many colours the quick strip shows before its key to the rest.
    static let stripColours = 5
    /// The strip's colours with the key to the rest, and with the three widths after a line.
    static let shortStrip = CGFloat(stripColours + 1) * key
    static let fullStrip = shortStrip + divider + 3 * key

    /// Undo and redo stand in the bar.
    let undo: Bool
    let strip: Strip
    /// How many saved pens stand in the bar, from the first one on.
    let pens: Int
    /// The key that saves the pen in hand stands after them.
    let saves: Bool
    /// Some saved pens are not in the bar: all of them are behind the last key.
    let pensFolded: Bool
    /// The room inside the bar's ends: less in a sliver.
    let padding: CGFloat
    /// How many tools stand in it. The others are behind the last key.
    let tools: Int

    init(undo: Bool, strip: Strip, pens: Int, saves: Bool, pensFolded: Bool, padding: CGFloat = 8, tools: Int = ToolState.ownBar.count) {
        (self.undo, self.strip, self.pens, self.saves, self.pensFolded, self.padding) = (undo, strip, pens, saves, pensFolded, padding)
        self.tools = tools
    }

    init(width: CGFloat, savedPens: Int, tools asked: Int = ToolState.ownBar.count) {
        let room = width - 2 * Self.margin
        func bar(_ tools: Int, undo: Bool = false, strip: Strip = .row, padding: CGFloat = 8) -> ToolBarLayout {
            ToolBarLayout(undo: undo, strip: strip, pens: 0, saves: false, pensFolded: false, padding: padding, tools: tools)
        }
        let padding: CGFloat = bar(asked).width <= room ? 8 : 4
        let tools = min(asked, max(1, Int((room - 2 * padding) / Self.key) - 1))
        let inRow = width >= Self.wide && bar(tools, undo: true, strip: .inRow, padding: padding).width <= room
        let strip: Strip = inRow ? .inRow : 2 * padding + Self.fullStrip <= room ? .row : .short
        let base = bar(tools, undo: true, strip: strip, padding: padding).width
        let undo = base <= room
        // The saved pens and the key that saves one, after a line: as many pens as fit.
        let left = room - base - Self.divider - Self.key
        let saves = undo && width >= Self.folds && left >= 0
        let pens = saves ? min(savedPens, Int(left / Self.key)) : 0
        self.init(undo: undo, strip: strip, pens: pens, saves: saves, pensFolded: pens < savedPens, padding: padding, tools: tools)
    }

    /// How wide the bar's own row is: its keys, the lines between its groups and the room at
    /// its ends. The same with every tool in hand, so no key moves under the hand: the lasso
    /// has no quick strip, and the strip's room is then empty.
    var width: CGFloat {
        // The tools and the last key always; in a sliver they stand with no line between them.
        var width = 2 * padding + CGFloat(tools + 1) * Self.key
        if undo { width += 2 * Self.key + 2 * Self.divider }
        if strip == .inRow { width += Self.divider + Self.fullStrip }
        if saves { width += Self.divider + CGFloat(pens + 1) * Self.key }
        return width
    }

    /// How wide the quick strip is: in the bar's row its keys, as a row of its own with the
    /// room at its ends.
    var stripWidth: CGFloat {
        switch strip {
        case .inRow: Self.fullStrip
        case .row: 2 * padding + Self.fullStrip
        case .short: 2 * padding + Self.shortStrip
        }
    }

    /// How high the bar is with everything that belongs to it.
    func height(strip shown: Bool) -> CGFloat {
        strip == .inRow || !shown ? Self.height : Self.height + Self.gap + Self.stripHeight
    }

    /// The room the canvas keeps free of pages for a bar `height` high, over the notebook's
    /// first page or under its last, so that every line of a page can be scrolled clear of it:
    /// the bar, its margin, and as much again between it and the page. Under the page the
    /// canvas reaches below the screen's safe area (`safeBottom`) and the bar stands above it.
    /// No bar (`dock` nil), no room.
    static func room(dock: ToolBarDock?, height: CGFloat, safeBottom: CGFloat) -> (top: CGFloat, bottom: CGFloat) {
        guard let dock else { return (0, 0) }
        let room = height + 2 * margin
        return dock == .top ? (room, 0) : (0, room + safeBottom)
    }
}

extension ToolKind {
    /// The tool in hand shows its quick strip beside the bar, when it has anything to show.
    var hasStrip: Bool { hasOptions }
}

extension ToolStyle {
    /// How many of the tool's colours the quick strip shows.
    func quickColours(of kind: ToolKind) -> Int { min(ToolBarLayout.stripColours, colours(of: kind).count) }

    /// The colour in hand is none of those the quick strip shows: one further along the
    /// tool's row, or one from the colour picker.
    func usesOtherColour(of kind: ToolKind) -> Bool {
        customColour != nil || colour >= quickColours(of: kind)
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

    /// Another tool came to hand, and not by a tap on the bar (the pencil's double tap): the
    /// options of the tool before it close. They would show this one's.
    mutating func toolChanged(to tool: ToolKind) {
        if let options, options != tool { close() }
    }

    mutating func close() {
        self = ToolBarOpen()
    }
}

/// One of the choices a tool's panel holds.
enum ToolOption: Equatable {
    case width, colour, line, smoothing, save, opacity, alwaysStraight, followsText, eraserMode, onlyMarker, backToPen
    case figure, sides, route, heads, fill, pattern, trail, cover, loop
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
    /// What the tool's panel of choices holds, from its top down. The hand has no panel.
    var options: [ToolOption] {
        switch self {
        case .ballPen, .fountainPen: [.width, .colour, .line, .smoothing, .save]
        case .pencil: [.width, .colour]
        case .highlighter: [.width, .colour, .opacity, .line, .alwaysStraight, .followsText]
        case .eraser: [.eraserMode, .width, .onlyMarker, .backToPen]
        case .shapes: [.figure, .sides, .route, .heads, .width, .colour, .line, .fill]
        case .tape: [.cover, .width, .colour, .pattern, .alwaysStraight]
        case .laser: [.trail, .width, .colour]
        case .lasso: [.loop]
        case .hand: []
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
        case .shapes: "צורות"
        case .tape: "סרט כיסוי"
        case .laser: "לייזר"
        case .hand: "יד"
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

extension ToolStyle {
    /// Whether a choice has anything to choose for the tool as it is now: a polygon has sides,
    /// a line has ends, a closed figure has an inside.
    func shows(_ option: ToolOption) -> Bool {
        switch option {
        case .sides: figure == .polygon
        case .route: figure == .connector
        case .heads: figure == .arrow || figure == .connector
        case .fill: !figure.isLine
        default: true
        }
    }
}

extension Figure {
    var name: String {
        switch self {
        case .line: "קו"
        case .arrow: "חץ"
        case .connector: "קו מחבר"
        case .rectangle: "מלבן"
        case .ellipse: "עיגול"
        case .triangle: "משולש"
        case .star: "כוכב"
        case .diamond: "מעוין"
        case .polygon: "מצולע"
        }
    }
}

extension ShapeBody.Head {
    var name: String {
        switch self {
        case .none: "ללא"
        case .arrow: "חץ"
        case .triangle: "משולש"
        case .circle: "עיגול"
        case .diamond: "מעוין"
        }
    }
}

extension ShapeBody.Route {
    var name: String {
        switch self {
        case .straight: "ישר"
        case .elbow: "עם פינות"
        case .curved: "מעוגל"
        }
    }
}

extension TapeBody.Pattern {
    var name: String {
        switch self {
        case .stripes: "פסים"
        case .grid: "רשת"
        case .dots: "נקודות"
        case .plain: "חלק"
        case .stars: "כוכבים"
        case .flowers: "פרחים"
        case .hearts: "לבבות"
        case .waves: "גלים"
        case .chess: "שחמט"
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
    static let followsText = "היצמדות לטקסט ב\u{2011}PDF"
    static let onlyMarker = "מחיקת מרקר בלבד"
    static let backToPen = "חזרה לעט כשמרימים"
    static let savePen = "שמירת העט"
    static let penSaved = "העט שמור"
    static let pensFull = "יש כבר 8 עטים שמורים"
    static let savedPens = "עטים שמורים"
    static let savedPen = "עט שמור"
    static let remove = "הסרה"
    static let ruler = "סרגל"
    static let figure = "צורה"
    static let sides = "צלעות"
    static let route = "מסלול הקו"
    static let start = "ההתחלה"
    static let end = "הסוף"
    static let swap = "החלפה בין הקצוות"
    static let fill = "מילוי"
    static let noFill = "ללא מילוי"
    static let outlined = "קו מסביב"
    static let pattern = "דוגמה"
    static let trail = "שביל שנעלם"
    static let dot = "נקודה בלבד"
    static let loop = "איך בוחרים"
    static let freeLoop = "חופשי"
    static let boxLoop = "מלבן"
    static let coverAll = "כיסוי הכול"
    static let openAll = "חשיפת הכול"
    static let addColour = "הוספת צבע לשורה"
    static let editColour = "שינוי הצבע"
    static let ownColours = "חזרה לצבעים הרגילים"
    static let arrange = "סידור הכלים"
    static let arrangeHint = "גוררים כדי לסדר. כלי שמוסתר נמצא מאחורי הכפתור \"עוד\"."
    static let hiddenTools = "מאחורי \"עוד\""
    static let ownOrder = "חזרה לסדר הרגיל"
    static func hide(_ kind: ToolKind) -> String { "להסתיר: \(kind.name)" }
    static func show(_ kind: ToolKind) -> String { "להחזיר לסרגל: \(kind.name)" }
    static let settings = "הגדרות"
}
