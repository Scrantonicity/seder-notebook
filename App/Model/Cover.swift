import Foundation

/// The covers a notebook can have. A cover is the notebook's first page, so the library shows
/// it, it can be written and drawn on, it is exported with the rest, and it goes as a page does.
/// The page keeps the design's name in `form` ("cover.waves") and its colour in `tint`.
nonisolated enum Cover: String, CaseIterable, Identifiable, Sendable {
    case label, plain, band, stripes, dots, waves, blocks, arcs, hills, grid, speckled, sun
    /// A picture of the student's own, the page's `background`.
    case picture

    var id: Self { self }
    static let designs = allCases.filter { $0 != .picture }

    /// As a page keeps it.
    var name: String { "cover.\(rawValue)" }

    init?(name: String?) {
        guard let name, name.hasPrefix("cover.") else { return nil }
        self.init(rawValue: String(name.dropFirst("cover.".count)))
    }

    var title: String {
        switch self {
        case .label: "תווית"
        case .plain: "חלקה"
        case .band: "פס"
        case .stripes: "אלכסונים"
        case .dots: "עיגולים"
        case .waves: "גלים"
        case .blocks: "מלבנים"
        case .arcs: "קשתות"
        case .hills: "הרים"
        case .grid: "משבצות"
        case .speckled: "מנומרת"
        case .sun: "שמש"
        case .picture: "תמונה"
        }
    }

    /// The colours that are offered; any other can be chosen too. By name, as `Page.tint` keeps one.
    static let colours: [(name: String, title: String)] = [
        ("#2F5D8C", "כחול"), ("#1F2A44", "כחול כהה"), ("#7FB2D9", "תכלת"), ("#2A8C7E", "טורקיז"), ("#5B8C5A", "ירוק"), ("#E2B64B", "צהוב"),
        ("#E07A4F", "כתום"), ("#C2463F", "אדום"), ("#D98BA3", "ורוד"), ("#7A5C9E", "סגול"), ("#D8CBB4", "חול"), ("#3A3A3C", "שחור"),
    ]
}
