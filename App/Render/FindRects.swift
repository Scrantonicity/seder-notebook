import PDFKit
import UIKit

extension Finder {
    /// Where each of `hits`, all of them on `page`, lies: in the page's own space, a rectangle for
    /// each line it takes. Empty for one that is no longer there.
    func rects(of hits: [FindHit], on page: Page, in folder: URL) -> [[CGRect]] {
        let elements = hits.contains { $0.piece != .slide }
            ? PageElements.read(PageFiles(folder: folder, page: page.id).url(.elements)) : []
        return hits.map { hit in
            switch hit.piece {
            case .slide:
                guard let background = page.background,
                      let slide = document(background.source, in: folder)?.page(at: background.pageIndex),
                      let range = Self.whole(hit.range, in: slide.string ?? ""),
                      let selection = slide.selection(for: range),
                      let place = background.placing(of: slide) else { return [] }
                // The text is where the file has it, before the file's own turn and crop.
                let onPage = slide.transform(for: .cropBox).concatenating(place)
                return selection.selectionsByLine().map { $0.bounds(for: slide).applying(onPage) }.filter { !$0.isEmpty }
            case .text(let id):
                guard let element = elements.first(where: { $0.id == id }), case .text(let body) = element.kind,
                      let range = Self.whole(hit.range, in: body.string) else { return [] }
                if let table = body.table {
                    guard let (place, range) = table.cell(of: range) else { return [] }
                    let inside = TableLayout(table).inside(place)
                    let rect = TextLayout(table[place], width: inside.width).rect(of: range)
                    return rect.isNull ? [] : [rect.offsetBy(dx: element.frame.minX + inside.minX, dy: element.frame.minY + inside.minY)]
                }
                if body.graph != nil { return [element.frame] } // its letters are nowhere, its lines are all over
                let rect = TextLayout(body, width: element.frame.width - 2 * body.padding).rect(of: range)
                return rect.isNull ? [] : [rect.offsetBy(dx: element.frame.minX + body.padding, dy: element.frame.minY + body.padding)]
            }
        }
    }

    /// The range with the marks that belong to its letters; nil when the text is shorter by now.
    private static func whole(_ range: NSRange, in text: String) -> NSRange? {
        let text = text as NSString
        guard NSMaxRange(range) <= text.length else { return nil }
        return text.rangeOfComposedCharacterSequences(for: range)
    }
}
