import CoreGraphics
import Foundation

/// The logical page, in canvas points. Ink is stored in this space, so a page looks the same
/// on every screen size and zoom. Every page is 768 wide; `size` is the A4 page, and a slide
/// page takes its height from its slide.
nonisolated enum PageGeometry {
    static let size = CGSize(width: 768, height: 1086)

    /// The page of an imported slide: where the slide sits on it, and the page's size.
    /// `slide` is the slide's size as it is seen; only its proportions matter.
    static func slidePage(_ slide: CGSize, margin: Margin) -> (slideRect: CGRect, size: CGSize) {
        let width = size.width
        // The slide's height when it fills `across` of the page's width.
        func height(_ across: CGFloat) -> CGFloat { across * slide.height / slide.width }
        switch margin {
        case .none:
            return (CGRect(x: 0, y: 0, width: width, height: height(width)), CGSize(width: width, height: height(width)))
        case .left, .right, .both:
            // The page grows to the side: it is as high as its slide, and wider by the room. Every
            // page is as wide as the canvas counts, so the page and its slide are drawn to that width.
            let part: CGFloat = margin == .both ? 0.3 : 0.5 // of the slide's width, at each side that has room
            let across = width / (1 + (margin == .both ? 2 : 1) * part)
            return (CGRect(x: margin == .right ? 0 : margin == .left ? width - across : (width - across) / 2, y: 0, width: across, height: height(across)),
                    CGSize(width: width, height: height(across)))
        case .side:
            // The slide is at the right, where a right-to-left page starts, and the writing room
            // to its left. A wide slide would leave a strip too low to write in: 432 at least.
            let across = width * 0.62
            return (CGRect(x: width - across, y: 0, width: across, height: height(across)),
                    CGSize(width: width, height: max(height(across), 432)))
        case .bottom:
            // As much room under the slide as the slide takes.
            return (CGRect(x: 0, y: 0, width: width, height: height(width)), CGSize(width: width, height: 2 * height(width)))
        }
    }
}

/// One page of a notebook: its own paper, an optional slide behind the ink, and the fields
/// sync will need later (soft delete, revision). Its ink and what else lies on it are files
/// beside each other in the notebook's folder (`PageFiles`).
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
    /// +1 on every change to what the page shows (a save of its ink, of its text and pictures,
    /// a change of its paper).
    var revision = 0
    /// +1 on every change to the page's text and pictures (`PageElement`), which are drawn with
    /// its paper, behind the ink: a picture of the page's background is good for one value of
    /// this. Absent until the page is given a text or a picture, and in an index an earlier
    /// build wrote.
    var elementsRevision: Int?
    /// True for a page the student marked to find again. Absent for any other, and in an index
    /// an earlier build wrote.
    var bookmarked: Bool?
    /// What the student called the mark. Absent for a mark with no name of its own, and in an index
    /// an earlier build wrote.
    var bookmarkName: String?
    /// How far apart its lines are. Absent for the regular distance, and in an index an earlier
    /// build wrote.
    var spacing: LineSpacing?
    /// A ruling or a form beyond `paper` (`PaperForm`), by its name. This and the four after it are
    /// absent for a page without them, and in an index an earlier build wrote. A name from a
    /// later build is kept, and the page is shown with the paper beside it.
    var form: String?
    /// A colour beyond `paperColor` (`PaperTint`), by its name.
    var tint: String?
    /// The sheet the page is printed on, when its size does not say it (`PaperSize.isNamed`).
    var sheet: String?
    /// True for a page whose lines begin close to its edge.
    var narrow: Bool?
    /// True only for the copy of a page that the screen shows at night (`shown`): its slide is
    /// drawn with light and dark changed over. Never on a page of the store, so in no file.
    var night: Bool?

    /// True for an empty page the app put at the end by itself, for the student to go on to.
    /// The first thing saved on it makes it a page like any other. Absent for every other page,
    /// and in an index an earlier build wrote.
    var waiting: Bool?

    /// The question of the learning platform this page answers (`SederDesk.open`), by its id. A
    /// page added after it answers the same one; a copy of it does not. Absent for every other
    /// page, and in an index an earlier build wrote.
    var ask: UUID?

    var isWaiting: Bool { waiting ?? false }
    var lineSpacing: LineSpacing { spacing ?? .regular }
    var isBookmarked: Bool { bookmarked ?? false }

    /// A page like this one with an id of its own and nothing on it: the same size, paper and
    /// slide. The mark to find it again is this page's alone.
    func copy() -> Page {
        Page(id: UUID(), size: size, paper: paper, paperColor: paperColor, background: background, spacing: spacing,
             form: form, tint: tint, sheet: sheet, narrow: narrow)
    }

    /// The page as the screen shows it. At night a light page is shown on dark paper, and its ink
    /// follows as on any dark paper; the page itself, its picture and what is shared stay as they are.
    /// One the student gave dark paper, and a cover, are as they are at night too.
    func shown(night: Bool) -> Page {
        guard night, !paperColor.isDark, !isCover else { return self }
        var page = self
        (page.paperColor, page.tint, page.night) = (.dark, nil, true)
        return page
    }

    /// This page a quarter clockwise, with an id of its own, and where a point of it goes. The
    /// page stays as wide as every other, so what is on it is drawn larger or smaller.
    func turned() -> (page: Page, transform: CGAffineTransform) {
        let scale = size.width / size.height
        let transform = CGAffineTransform(a: 0, b: scale, c: -scale, d: 0, tx: size.width, ty: 0)
        var page = copy()
        page.size = CGSize(width: size.width, height: size.width * scale)
        page.background?.slideRect = background?.slideRect.applying(transform) ?? .zero
        page.background?.turn = ((background?.turn ?? 0) + 1) % 4
        (page.bookmarked, page.bookmarkName) = (bookmarked, bookmarkName)
        return (page, transform)
    }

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
    /// Quarter turns clockwise the student gave the slide. Absent for one that was not turned, and
    /// in an index an earlier build wrote.
    var turn: Int?

    /// In the same place on a page of another size, or smaller when it does not fit there.
    func fitting(_ page: CGSize) -> PageBackground {
        let part = min(1, page.height / max(1, slideRect.maxY))
        var fitted = self
        fitted.slideRect = CGRect(x: page.width - (page.width - slideRect.minX) * part, y: slideRect.minY * part,
                                  width: slideRect.width * part, height: slideRect.height * part)
        return fitted
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(source)
        hasher.combine(pageIndex)
    }
}

/// Where the writing room goes when slides are imported.
nonisolated enum Margin: String, Codable {
    case none, left, right, both
    /// The rooms of an earlier build. Only an import it did not finish asks for them.
    case side, bottom

    /// What can be chosen, from the right.
    static let choices: [Margin] = [.none, .right, .left, .both]
}
