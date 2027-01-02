import CoreGraphics
import Foundation

/// Where the box of writing tools is docked: over the page (where it starts), under it, or standing
/// upright at one of its sides. The student drags it; where it was left is kept on the iPad under
/// `key`. (An earlier build knows no sides: there it is under the page.)
enum ToolBarDock: String, CaseIterable {
    case bottom, top, right, left

    static let key = "tools.dock"

    /// It stands upright.
    var isSide: Bool { self == .right || self == .left }

    /// Where it stands over a page area `width` wide: with no room for it beside the keys at the
    /// top, at the foot of the page.
    func standing(in width: CGFloat) -> ToolBarDock { self == .top && width < ToolBarLayout.narrow ? .bottom : self }

    /// Where the bar docks when it is let go `moved` away from where it was docked, over a page
    /// area of `size`: at the edge its middle is nearest to.
    func after(_ moved: CGSize, in size: CGSize) -> ToolBarDock {
        let half = ToolBarLayout.height / 2 + ToolBarLayout.margin
        var middle = CGPoint(x: size.width / 2, y: size.height / 2)
        switch self {
        case .bottom: middle.y = size.height - half
        case .top: middle.y = half
        case .right: middle.x = size.width - half
        case .left: middle.x = half
        }
        middle.x += moved.width
        middle.y += moved.height
        let far: [(ToolBarDock, CGFloat)] = [(.bottom, size.height - middle.y), (.top, middle.y), (.right, size.width - middle.x), (.left, middle.x)]
        return far.min { $0.1 < $1.1 }?.0 ?? self
    }

    /// What the key that moves the bar here says.
    var moveName: String {
        switch self {
        case .bottom: "למטה"
        case .top: "למעלה"
        case .right: "מימין"
        case .left: "משמאל"
        }
    }
}

/// One key of the box of tools.
enum BarItem: Hashable {
    case tool(ToolSlot)
    /// What puts something on the page: typed text, any other thing, and a recording; and what plays the last one.
    case text, insert, record, play
    /// On its second page: the writing window, the ruler, and the order of the tools.
    case window, ruler, arrange
}

/// What stands in the box of tools over a page area: the student's tools, as many as fit; the keys
/// that put something on the page; and past a line the tool last taken from the box's second page,
/// with the arrow that turns to it. The choices of the tool in hand open inside the box, in a row of
/// their own at its side towards the page: the box grows, and nothing else on the screen moves.
struct ToolBarLayout: Equatable {
    /// A key of the box is this wide, and the box this high; in a box that stands upright, the other way.
    static let key: CGFloat = 40
    static let height: CGFloat = 44
    /// The choices of the tool in hand, open.
    static let stripHeight: CGFloat = 44
    /// Between the box and the edge of the page area, and between it and the keys beside it.
    static let margin: CGFloat = 10
    static let edge: CGFloat = 12
    /// The room inside its ends.
    static let padding: CGFloat = 8
    /// A line between two groups of keys, with the room around it.
    static let divider: CGFloat = 17
    /// Under this width the box has no room beside the keys at the top of the page.
    static let narrow: CGFloat = 480
    /// The keys at the page's top corners: the way back, and a capsule of so many keys.
    static func capsule(_ keys: Int) -> CGFloat { CGFloat(keys) * key + 2 * padding }
    /// The room those take over the page, and the box with them.
    static let top = height + 2 * margin
    /// How many colours the row of choices shows before its key to the rest: in a box with room for
    /// all its tools, and in a shorter one.
    static let stripColours = (whole: 5, short: 3)

    /// How many tools stand in the box; the others are behind its arrow.
    let tools: Int
    /// How many of the keys that put something on the page stand after them. The others are behind the arrow.
    let adds: Int
    /// The box stands upright at a side of the page.
    let upright: Bool

    /// The box where it is docked, over a page area of `size`. `adding`: how many keys put something on the page.
    init(dock: ToolBarDock, size: CGSize, tools asked: Int, adding: Int) {
        let room = switch dock {
        case .top: size.width - 2 * Self.edge - Self.height - Self.capsule(4) - 2 * Self.edge
        case .bottom: size.width - 2 * Self.margin
        // Under the keys at the page's top corners.
        case .right, .left: size.height - Self.top - Self.margin
        }
        /// The tools that fit beside so many other keys, the line and the arrow.
        func fits(_ others: Int) -> Int { Int((room - 2 * Self.padding - Self.divider) / Self.key) - 1 - others }
        // The keys that add stay while at least three tools stand beside them. The one that plays, the
        // last of four, is the first to go: the others stay where they were before there was a recording.
        adds = [adding, min(adding, 3)].first { fits($0) >= min(asked, 3) } ?? 0
        tools = max(1, min(asked, fits(adds)))
        upright = dock.isSide
    }

    /// Whether the notebook's name has room beside the way back, in a page area `width` wide with a
    /// box so long next to it.
    static func named(in width: CGFloat, beside box: CGFloat) -> Bool {
        width - 4 * edge - height - capsule(4) - box >= 4 * key
    }

    /// How long the box is.
    var length: CGFloat { CGFloat(tools + adds + 1) * Self.key + Self.divider + 2 * Self.padding }

    /// The colours in the row of choices, which is as long as the box.
    var colours: Int { length >= Self.key * 10 ? Self.stripColours.whole : Self.stripColours.short }

    /// The box's pages, each as many keys as the first at the most. On the first the tools of the
    /// student's order, and `adding`; then everything that has no room there, and what is asked for less.
    func pages(of tools: ToolState, adding: [BarItem]) -> [[BarItem]] {
        let first = tools.shown(most: self.tools), size = max(first.count + adds, 1)
        let guest = first.last.flatMap { $0 == tools.guest ? $0 : nil }
        let own = (guest == nil ? first : first.dropLast()).map(BarItem.tool) + adding.prefix(adds) + (guest.map { [.tool($0)] } ?? [])
        let rest = tools.away(most: self.tools).map(BarItem.tool) + adding.dropFirst(adds) + [.window, .ruler, .arrange]
        return [own] + stride(from: 0, to: rest.count, by: size).map { Array(rest.dropFirst($0).prefix(size)) }
    }

    /// The room the canvas keeps free of pages over the notebook's first page and under its last,
    /// so that every line of a page can be scrolled clear of what floats: at the top for the keys at
    /// its corners, and at the bottom for the box when it is docked there. With only the page on
    /// screen no room; and beside a box that is upright the canvas itself is narrower.
    static func room(bars: Bool, dock: ToolBarDock?, safe: UIEdges) -> (top: CGFloat, bottom: CGFloat) {
        (bars ? top + safe.top : 0, dock == .bottom ? top + safe.bottom : 0)
    }

    /// What the system keeps at the screen's edges.
    typealias UIEdges = (top: CGFloat, bottom: CGFloat)
}

extension ToolKind {
    /// The tool in hand shows its quick strip beside the bar, when it has anything to show.
    var hasStrip: Bool { hasOptions }
}

extension ToolStyle {
    /// How many of the tool's colours the quick strip shows, where it has room for `most`.
    func quickColours(of kind: ToolKind, most: Int = ToolBarLayout.stripColours.whole) -> Int { min(most, colours(of: kind).count) }

    /// The colour in hand is none of those the quick strip shows: one further along the
    /// tool's row, or one from the colour picker.
    func usesOtherColour(of kind: ToolKind, most: Int = ToolBarLayout.stripColours.whole) -> Bool {
        customColour != nil || colour >= quickColours(of: kind, most: most)
    }

    /// The keys of the three widths, from thin to thick: the place of each among them. The slider
    /// changes the chosen one, and can leave them in any order.
    func widthKeys(of kind: ToolKind) -> [Int] {
        let widths = widths(of: kind)
        return widths.indices.sorted { (widths[$0], $0) < (widths[$1], $1) }
    }

    /// The key that looks chosen: none while the tool draws with the width of a saved pen.
    var chosenWidth: Int? { customWidth == nil ? width : nil }

    /// How large the dot on each of those keys is: the thickest fills its place, and the others are smaller
    /// by less than their lines are. As thick as on the page, 1 and 3 would be two specks; the line on
    /// the last key and the slider show that.
    func widthDots(of kind: ToolKind, most: CGFloat) -> [CGFloat] {
        let widths = widths(of: kind), thickest = widths.max() ?? 1
        return widths.map { max(most * ($0 / thickest).squareRoot(), 3) }
    }

    /// An eraser that takes whole strokes has no size.
    func hasWidth(_ kind: ToolKind) -> Bool { kind != .eraser || eraser == .part }
}

/// What stands open in the box of tools: the choices of the tool in hand, a panel over them, and which
/// of the box's pages is shown.
struct ToolBarOpen: Equatable {
    /// What a tool has to choose and its row does not show; its colours, from the key after them or
    /// from the one in hand; how wide the chosen one of its widths is; what fills a figure; and all the figures.
    enum Panel { case all, colours, colour, fill, figures }

    /// The tool whose choices are open, in a row of the box.
    var options: ToolSlot?
    /// Opened from a key of that row.
    var panel: Panel?
    /// Which of the box's pages is shown, the first of them with the tools that stand in it.
    var page = 0

    /// A tap on a tool. Another tool than the one in hand comes to hand, and whatever was open
    /// closes. The tool in hand opens its choices, and closes them when they are open.
    mutating func tap(_ slot: ToolSlot, in tools: ToolState) {
        let wasOpen = options == slot
        close()
        if tools.tap(slot), !wasOpen { options = slot }
    }

    /// The arrow: to the box's next page, and from the last back to the first.
    mutating func turn(of pages: Int) {
        let next = (page + 1) % max(pages, 1)
        close()
        page = next
    }

    /// The pencil asked for the choices of the tool in hand (a double tap, where the iPad is
    /// set so). The hand has none.
    mutating func showOptions(in tools: ToolState) {
        close()
        if tools.tool.hasOptions { options = tools.hand }
    }

    /// Another tool came to hand, and not by a tap on the box (the pencil's double tap): the
    /// choices of the tool before it close. They would show this one's.
    mutating func toolChanged(to tool: ToolSlot) {
        if let options, options != tool { close() }
    }

    mutating func close() {
        self = ToolBarOpen()
    }
}

extension ToolSlot {
    var name: String { copy == 0 ? kind.name : "\(kind.name) \(copy + 1)" }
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
    /// What has keys of its own in the tool's row, and opens from them: the panel behind the last key
    /// does not show it a second time. The widths are in both: a key for each in the row, and in the
    /// panel the slider that changes the chosen one.
    var inRow: [ToolOption] {
        switch self {
        case .ballPen, .fountainPen, .calligraphy, .pencil, .highlighter, .tape, .laser: [.colour]
        case .eraser: [.eraserMode]
        case .shapes: [.figure, .fill]
        case .lasso: [.loop]
        case .hand: []
        }
    }

    /// What the panel behind the last key of the row holds, from its top down.
    var panel: [ToolOption] { options.filter { !inRow.contains($0) } }

    /// All that the tool has to choose, from the top down. The hand has nothing.
    var options: [ToolOption] {
        switch self {
        case .ballPen, .fountainPen: [.width, .colour, .line, .smoothing, .save]
        case .calligraphy: [.width, .colour, .smoothing, .save]
        case .pencil: [.width, .colour, .smoothing]
        case .highlighter: [.width, .colour, .opacity, .line, .smoothing, .alwaysStraight, .followsText]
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
        case .calligraphy: "עט קליגרפיה"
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

/// A pen's four lines, as the student chooses between them.
enum PenLine: CaseIterable {
    case pressed, even, dashed, dotted

    var name: String {
        switch self {
        case .pressed: "לפי לחץ"
        case .even: "אחיד"
        case .dashed: LineStyle.dashed.name
        case .dotted: LineStyle.dotted.name
        }
    }
}

extension ToolStyle {
    var penLine: PenLine {
        get {
            switch line {
            case .solid: even ? .even : .pressed
            case .dashed: .dashed
            case .dotted: .dotted
            }
        }
        set {
            switch newValue {
            case .pressed: (line, even) = (.solid, false)
            case .even: (line, even) = (.solid, true)
            case .dashed: line = .dashed
            case .dotted: line = .dotted
            }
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
    static let smoothing = "החלקת הקו"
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
    static let otherFigures = "עוד צורות"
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
    static let otherWidths = "עוד על הכלי"
    static let addColour = "עוד צבע בשורה"
    static let editColour = "שינוי הצבע"
    static let readyColours = "צבעים"
    static let myColours = "הצבעים שלי"
    static let newColour = "צבע חדש"
    static let ownColours = "חזרה לצבעים הרגילים"
    static let arrange = "סידור הכלים"
    static let arrangeHint = "גוררים כדי לסדר. הסימן עם הפלוס מוסיף עוד כלי כמו זה, עם צבע ועובי משלו. כלי שמוסתר נמצא מאחורי החץ."
    static let hiddenTools = "כלים מוסתרים"
    static let ownOrder = "חזרה לסדר הרגיל"
    static func hide(_ slot: ToolSlot) -> String { "להסתיר: \(slot.name)" }
    static func show(_ slot: ToolSlot) -> String { "להחזיר לסרגל: \(slot.name)" }
    static func copy(_ slot: ToolSlot) -> String { "עוד כלי כמו זה: \(slot.name)" }
    static func delete(_ slot: ToolSlot) -> String { "למחוק: \(slot.name)" }
    static let otherTools = "לכלים הנוספים"
    static let mainTools = "חזרה לכלים הראשונים"
    static let place = "מקום הכלים"
    static let settings = "הגדרות"
}
