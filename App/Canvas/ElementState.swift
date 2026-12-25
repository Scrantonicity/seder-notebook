import CoreGraphics
import Foundation
import Observation

/// What a touch on the page does. In `ink` the pencil writes, and a finger chooses what lies on
/// the page; in `text` a tap puts a text there; in `objects` any touch chooses and moves.
enum PageMode { case ink, text, objects }

/// Everything that can be put on a page.
enum Insertion: Hashable {
    case text, note(TextBody.Note, TextBody.Ground.Pattern? = nil), photos, camera, file, paste
    case table(rows: Int, columns: Int, header: Bool)
    case code
    /// In the text being typed, and else in one of its own.
    case formula(String)
    /// In place of the chosen graph, and else a new one.
    case graph(GraphBody)
}

/// A screen over the page that makes a block of a text, or changes one.
enum BlockSheet: Hashable, Identifiable {
    case table
    /// What was typed for the formula; empty for a new one.
    case formula(String)
    /// As it is now; one with nothing in it is new.
    case graph(GraphBody)
    /// What is written on the page, read as letters.
    case handwriting

    var id: Self { self }
}

/// What can be done with the chosen element.
enum ElementAction: CaseIterable {
    case edit, crop, style, write, points, box, copy, duplicate, cut, forwards, backwards, lock, unlock, delete, whole, done
    /// Behind the key of more (`more(for:)`).
    case more, fit, mirror, flip, front, back, replace, open, relink, sticker, toInk

    /// The keys over an element, in their order. A locked one is only unlocked: so nothing is
    /// moved or deleted by mistake.
    static func keys(for element: PageElement, cropping: Bool = false, pointing: Bool = false) -> [ElementAction] {
        if cropping { return [.whole, .done] }
        if element.locked { return [.unlock] }
        let first: [ElementAction] = switch element.kind {
        case .text: [.edit]
        case .picture(let picture): (picture.url == nil ? [] : [.open]) + [.crop, .style]
        case .shape: [.style, .write] + (element.pointGrips == nil ? [] : [pointing ? .box : .points])
        case .tape, .unknown: []
        }
        return first + [.copy, .duplicate, .cut, .forwards, .backwards, .lock, .delete] + (more(for: element).isEmpty ? [] : [.more])
    }
}

/// The text, the pictures and the notes of an open notebook, as the screen around the canvas
/// reaches them: the mode the page is in, the one way to put something on it, and what is
/// chosen. The layer over the canvas (`ElementLayer`) does the work and tells it here.
@Observable
final class PageObjects {
    /// What the student does with the chosen element; nothing is chosen in `nothing`.
    enum Doing { case nothing, chosen, typing, cropping }

    /// How the text is where the caret stands.
    struct Caret: Equatable {
        var bold = false
        var underlined = false
        var list: TextList?
        /// All the letters there have, all their line has, and how large they are drawn.
        var look = TextBody.Look()
        var line = TextBody.Line()
        var size = TextBody.size
    }

    /// Where a picture comes from, when a screen has to ask for it.
    enum Source { case photos, camera, file }

    var mode: PageMode = .ink {
        didSet { if mode != oldValue { layer?.modeChanged() } }
    }
    /// Set by the layer, and read by the bars.
    var doing: Doing = .nothing
    var chosen: PageElement?
    /// A chosen figure is changed by its points, and not by its box.
    var pointing = false
    var caret = Caret()
    /// The screen that asks for a picture, while it is open.
    var asking: Source?
    /// How many pictures are on their way to the page.
    var arriving = 0
    /// Whether something the chosen one touches lies over it, and under it.
    var rises = false
    var sinks = false
    /// A screen over the page asks something about the text being typed, which stays open meanwhile.
    var asksOfText = false
    /// The screen that makes a block, or changes one, while it is open (`BlockSheets`).
    var sheet: BlockSheet?
    /// The screen of pictures and what is like them, while it is open (`MediaSheets`).
    var media: MediaSheet?
    /// The video that plays beside the page.
    var watching: URL?
    /// What the panel of stickers shows, while it is open beside the page.
    var stickers: StickerPlace?
    /// What went wrong, in the words the student is shown.
    var trouble: String?
    @ObservationIgnored weak var layer: ElementLayer?
    /// Goes to a notebook or a page that letters lead to: the screen of the notebook knows how.
    @ObservationIgnored var goTo: (NotebookLink) -> Void = { _ in }

    /// The cell being typed in, and what it holds.
    var cell: Cell?
    struct Cell: Equatable { var place: TableBody.Place, text: TextBody }

    /// The text the bar speaks of: that of the cell, in a table, and the letters in a figure.
    var text: TextBody? { cell?.text ?? chosen?.letters }
    var table: TableBody? { chosen?.text?.table }

    /// The one way to put something on the page. A text waits for a tap that says where; a picture
    /// that a screen has to ask for comes through the layer's `bring`; the rest lands where the
    /// student looks.
    func insert(_ what: Insertion) {
        switch what {
        case .text: layer?.askForText()
        case .note(let colour, let pattern): layer?.addNote(colour, pattern)
        case .paste: layer?.paste()
        case .photos: ask(.photos)
        case .camera: ask(.camera)
        case .file: ask(.file)
        case .table(let rows, let columns, let header): layer?.addTable(rows: rows, columns: columns, header: header)
        case .code: layer?.addCode()
        case .graph(let graph): layer?.putGraph(graph)
        case .formula(let latex): doing == .typing ? write { $0.putFormula(latex) } : layer?.addFormula(latex)
        }
    }

    private func ask(_ source: Source) {
        layer?.letGo()
        asking = source
    }

    /// The text being typed stays open under the screen.
    func ask(_ sheet: BlockSheet) {
        if doing == .typing { asksOfText = true } else { layer?.letGo() }
        self.sheet = sheet
    }

    func show(_ screen: MediaSheet) {
        layer?.letGo()
        media = screen
    }

    func perform(_ action: ElementAction) { layer?.perform(action) }

    func perform(_ action: TableAction) { layer?.perform(action) }

    /// Changes the text being typed.
    func write(_ change: (ElementTextView) -> Void) { layer?.write(change) }
}
