import UIKit

/// Blocks that are put on the page whole: code, and the graph of a function.
extension ElementLayer {
    /// An empty block of code where the student looks, ready to be typed in.
    func addCode() {
        addBlock(TextBody(code: .last, like: TextBody(string: "", size: textStyle.size)))
        type()
    }

    /// The chosen graph as it was changed, or a new one, three parts as high as it is wide.
    func putGraph(_ graph: GraphBody) {
        guard var text = chosen?.element.text, let before = text.graph else { return addBlock(TextBody(.graph(graph)), shape: 0.75) }
        guard graph != before else { return }
        text.set(.graph(graph))
        chosen?.element.kind = .text(text)
        keepChosen()
    }

    /// `text` in a box three quarters as wide as the page, clear of what lies there.
    func addBlock(_ text: TextBody, shape: CGFloat = 0) {
        guard let spot = landing() else { return }
        let page = size(of: spot.page), width = (page.sheet.width * 0.75).rounded()
        let size = CGSize(width: width, height: text.height(in: width, now: (width * shape).rounded())), centre = free(spot.at, among: elements(on: spot.page))
        let frame = CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
        put([PageElement(frame: ElementGeometry.onPage(frame, page: page), kind: .text(text))], on: spot.page)
    }
}
