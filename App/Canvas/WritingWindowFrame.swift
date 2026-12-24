import CoreGraphics
import Foundation

/// The part of the notebook that the writing window shows, and how it moves on: only the
/// arithmetic, in the notebook's own space (`NotebookLayout`).
///
/// The strip at the bottom of the screen shows `rect` enlarged by `zoom`. Its last part, where
/// the line goes on, is the zone: writing there makes the window move on. Hebrew goes to the
/// left (`leftward`), a formula or English to the right; what is said here of the start and the
/// end of a line is by that direction.
nonisolated struct WritingWindowFrame: Equatable, Sendable {
    /// A page as the window sees it: its place, and where writing starts on its paper.
    nonisolated struct Sheet: Equatable, Sendable {
        var id: UUID
        var frame: CGRect
        /// The first printed line, from the page's top. Paper without lines starts there too.
        var firstLine: CGFloat
        /// From one printed line to the next; nil on paper without lines.
        var spacing: CGFloat?
        /// Where a line starts, from the page's right edge and from its left one.
        var right: CGFloat
        var left: CGFloat
    }

    /// How much of the strip the zone may take: its grip never reaches the keys in the middle.
    static let zoneRange: ClosedRange<CGFloat> = 0.08...0.24
    static let zoneShare: CGFloat = 0.14
    static let largestZoom: CGFloat = 10
    /// The height of the page that the window shows when it opens: a line and a half.
    static let lineAndAHalf: CGFloat = 48
    /// Where the printed line stands in the window, from its top: room for what goes below it.
    private static let baseline: CGFloat = 0.75

    private(set) var sheets: [Sheet]
    /// The page the window is on.
    private(set) var index: Int
    /// The strip's size on the screen.
    private(set) var strip: CGSize
    private(set) var zoom: CGFloat
    /// The top left corner of what the window shows.
    private(set) var origin: CGPoint
    var leftward: Bool
    /// The zone's part of the strip's width.
    var zone: CGFloat { didSet { zone = Self.fitted(zone: zone) } }

    /// The window on the page `id`, at the start of the first line that is in `visible`. Nil
    /// when there is no such page or no room for a strip.
    init?(sheets: [Sheet], on id: UUID, visible: CGRect, strip: CGSize, zoom: CGFloat? = nil, leftward: Bool = true, zone: CGFloat = zoneShare) {
        guard let index = sheets.firstIndex(where: { $0.id == id }), strip.width > 0, strip.height > 0 else { return nil }
        (self.sheets, self.index, self.strip, self.leftward) = (sheets, index, strip, leftward)
        self.zone = Self.fitted(zone: zone)
        self.zoom = 1
        origin = sheets[index].frame.origin
        self.zoom = fitted(zoom: zoom ?? strip.height / Self.lineAndAHalf)
        startLine()
        let step = lineStep
        if visible.minY > origin.y, step > 0 {
            place(CGPoint(x: origin.x, y: origin.y + ((visible.minY - origin.y) / step).rounded(.up) * step))
        }
    }

    // MARK: What it shows

    var size: CGSize { CGSize(width: strip.width / zoom, height: strip.height / zoom) }
    var rect: CGRect { CGRect(origin: origin, size: size) }
    var page: UUID { sheets[index].id }
    private var sheet: Sheet { sheets[index] }

    /// The zone in the notebook: at the end of what the window shows.
    var zoneRect: CGRect {
        let (rect, width) = (rect, size.width * zone)
        return CGRect(x: leftward ? rect.minX : rect.maxX - width, y: rect.minY, width: width, height: rect.height)
    }

    /// The window stands at the end of the page's width: from here on goes to a new line.
    var atLineEnd: Bool { leftward ? rect.minX <= sheet.frame.minX + 0.5 : rect.maxX >= sheet.frame.maxX - 0.5 }

    /// From one line to the next: the paper's, or the window's own height.
    private var lineStep: CGFloat { sheet.spacing ?? size.height }

    // MARK: Moving

    /// On along the line, so that what was written in the zone stands at the start of the
    /// window; at the end of the page's width, to a new line.
    mutating func advance() {
        guard !atLineEnd else { return newLine() }
        slide(by: size.width * (1 - zone))
    }

    /// Back along the line by the same step.
    mutating func back() { slide(by: -size.width * (1 - zone)) }

    /// `distance` along the line, never past the page's edge.
    private mutating func slide(by distance: CGFloat) {
        place(CGPoint(x: origin.x + (leftward ? -distance : distance), y: origin.y))
    }

    /// To the start of the next line. Below the last line of a page it is the first line of the
    /// page after it; on the last page of the notebook the window stays at the page's foot.
    mutating func newLine() {
        let y = origin.y + lineStep
        if y + size.height <= sheet.frame.maxY + 0.5 {
            place(CGPoint(x: lineStart, y: y))
        } else if sheets.indices.contains(index + 1) {
            index += 1
            startLine()
        } else {
            place(CGPoint(x: lineStart, y: y))
        }
    }

    /// The window's left side when it stands at the start of a line.
    private var lineStart: CGFloat {
        leftward ? sheet.frame.maxX - sheet.right - size.width : sheet.frame.minX + sheet.left
    }

    /// To the start of the page's first line.
    private mutating func startLine() {
        place(CGPoint(x: lineStart, y: sheet.frame.minY + sheet.firstLine - size.height * Self.baseline))
    }

    /// Puts the window's middle at `point`, on whatever page is there.
    mutating func move(to point: CGPoint) {
        index = Self.nearest(point.y, in: sheets)
        place(CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2))
    }

    /// Puts the top left corner at `point`, inside the page.
    private mutating func place(_ point: CGPoint) {
        let (page, size) = (sheet.frame, size)
        origin = CGPoint(x: max(page.minX, min(point.x, page.maxX - size.width)),
                         y: max(page.minY, min(point.y, page.maxY - size.height)))
    }

    private static func nearest(_ y: CGFloat, in sheets: [Sheet]) -> Int {
        func away(_ frame: CGRect) -> CGFloat { max(frame.minY - y, y - frame.maxY, 0) }
        return sheets.indices.min { away(sheets[$0].frame) < away(sheets[$1].frame) } ?? 0
    }

    // MARK: Its size

    /// Shows more or less of the page. The corner where the line starts stays in its place.
    mutating func resize(zoom: CGFloat) {
        guard zoom.isFinite else { return }
        let start = leftward ? rect.maxX : rect.minX
        self.zoom = fitted(zoom: zoom)
        place(CGPoint(x: leftward ? start - size.width : start, y: origin.y))
    }

    /// The strip is another size: the enlargement stays, and more or less of the page shows.
    mutating func fit(strip: CGSize) {
        guard strip != self.strip, strip.width > 0, strip.height > 0 else { return }
        let start = leftward ? rect.maxX : rect.minX
        self.strip = strip
        zoom = fitted(zoom: zoom)
        place(CGPoint(x: leftward ? start - size.width : start, y: origin.y))
    }

    /// The window never shows more than one page's width or height.
    private func fitted(zoom: CGFloat) -> CGFloat {
        let widest = sheet.frame.width == Board.side ? Board.size.width : sheet.frame.width // a board has no width
        let smallest = max(strip.width / widest, strip.height / sheet.frame.height)
        return max(min(zoom, Self.largestZoom), smallest)
    }

    private static func fitted(zone: CGFloat) -> CGFloat {
        zone.isFinite ? max(zoneRange.lowerBound, min(zone, zoneRange.upperBound)) : zoneShare
    }

    // MARK: The notebook changed

    /// Pages were added, moved or taken away: the window stays at its place on its page. False,
    /// and nothing changes, when its page is gone.
    mutating func follow(_ sheets: [Sheet]) -> Bool {
        guard let index = sheets.firstIndex(where: { $0.id == page }) else { return false }
        let old = sheet.frame.origin
        (self.sheets, self.index) = (sheets, index)
        zoom = fitted(zoom: zoom)
        place(CGPoint(x: origin.x - old.x + sheet.frame.minX, y: origin.y - old.y + sheet.frame.minY))
        return true
    }
}
