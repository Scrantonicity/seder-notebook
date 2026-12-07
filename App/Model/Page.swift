import CoreGraphics
import Foundation

/// The logical page, in canvas points. Ink is stored in this space, so a page looks the same
/// on every screen size and zoom. Every page is 768 wide; `size` is the A4 page, and a slide
/// page takes its height from its slide.
nonisolated enum PageGeometry {
    static let size = CGSize(width: 768, height: 1086)
}

/// One page of a notebook: its own paper, an optional slide behind the ink, and the fields
/// sync will need later (soft delete, revision). Its ink is `<notebook>/<id>.drawing`.
/// A plain value with no actor of its own, as the paper types are: pages are also drawn off
/// the main actor.
nonisolated struct Page: Codable, Identifiable, Hashable {
    let id: UUID
    /// Logical points; the width is always 768.
    var size = PageGeometry.size
    var paper: Paper
    var paperColor: PaperColor
    /// Nil: paper only.
    var background: PageBackground?
    /// Set while the page is in the trash. The page keeps its place in `Notebook.pages`.
    var deletedAt: Date?
    /// +1 on every change to what the page shows (a save of its ink, a change of its paper).
    var revision = 0

    /// Written by hand, here and in `PageBackground`: CGSize and CGRect are Hashable only from
    /// iPadOS 18. A synthesised hash compiles for 17 without a warning and fails there at run time.
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(revision)
    }
}

/// The slide a page was imported from.
nonisolated struct PageBackground: Codable, Hashable {
    /// `<sha256>.pdf` in `<notebook>/sources/`.
    var source: String
    /// 0-based page in that PDF.
    var pageIndex: Int
    /// Where the slide sits on the page.
    var slideRect: CGRect

    func hash(into hasher: inout Hasher) {
        hasher.combine(source)
        hasher.combine(pageIndex)
    }
}

/// Where the writing room goes when slides are imported.
enum Margin: String, Codable, CaseIterable { case none, side, bottom }
