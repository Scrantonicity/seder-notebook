import PDFKit
import UIKit

extension Finder {
    /// Where each of `hits`, all of them on `page`, lies: in the page's own space, a rectangle for
    /// each line it takes. Empty for one that is no longer there.
    func rects(of hits: [FindHit], on page: Page, in folder: URL) -> [[CGRect]] {
        let elements = hits.contains { $0.kind == .typed || $0.kind == .pictures }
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
            case .scan:
                guard let background = page.background, let words = words(on: background),
                      let slide = document(background.source, in: folder)?.page(at: background.pageIndex),
                      let place = background.placing(of: slide) else { return [] }
                let size = PictureWords.upright(slide) // read from the bottom left
                return words.frames(of: hit.range).map {
                    CGRect(x: $0.minX * size.width, y: (1 - $0.maxY) * size.height, width: $0.width * size.width, height: $0.height * size.height)
                        .applying(place)
                }
            case .ink: return words(writtenOn: page.id)?.frames(of: hit.range) ?? []
            case .spoken: return [] // on no page
            case .picture(let id):
                guard let element = elements.first(where: { $0.id == id }), let picture = element.picture, let words = words(in: picture) else { return [] }
                return words.frames(of: hit.range).map { ElementGeometry.box(of: $0, in: picture, of: element) }
            case .text(let id) where elements.first { $0.id == id }?.picture != nil: // the words under a picture
                return elements.first { $0.id == id }.map { [ElementGeometry.bounds(of: $0)] } ?? []
            case .text(let id):
                guard let element = elements.first(where: { $0.id == id }), let letters = element.laidLetters(),
                      let range = Self.whole(hit.range, in: element.letters?.string ?? "") else { return [] }
                if let table = element.text?.table {
                    guard let (place, range) = table.cell(of: range) else { return [] }
                    let inside = TableLayout(table).inside(place)
                    let rect = TextLayout(table[place], width: inside.width).rect(of: range)
                    return rect.isNull ? [] : [rect.offsetBy(dx: element.frame.minX + inside.minX, dy: element.frame.minY + inside.minY)]
                }
                if element.text?.graph != nil { return [element.frame] } // its letters are nowhere, its lines are all over
                let rect = letters.layout.rect(of: range)
                return rect.isNull ? [] : [rect.offsetBy(dx: letters.at.x, dy: letters.at.y)]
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
