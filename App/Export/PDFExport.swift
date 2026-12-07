import PencilKit
import UIKit

enum PDFExport {
    /// Renders every live page (paper + ink) into a PDF in the temporary directory and returns its URL.
    /// ponytail: ink is drawn as a 2x image, not vectors; switch to stroke paths when
    /// export quality or file size matters (submissions, printing).
    static func write(_ notebook: Notebook, store: NotebookStore) throws -> URL {
        let name = notebook.title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined()
        let url = FileManager.default.temporaryDirectory.appending(path: "\(name.isEmpty ? "מחברת" : name).pdf")

        try UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: PageGeometry.size)).writePDF(to: url) { context in
            for page in notebook.livePages {
                let pageRect = CGRect(origin: .zero, size: page.size)
                context.beginPage(withBounds: pageRect, pageInfo: [:])
                PaperRenderer.draw(page.paper, color: page.paperColor, in: context.cgContext, size: page.size)
                let drawing = store.drawing(notebook: notebook.id, page: page.id)
                let traits = UITraitCollection(userInterfaceStyle: page.paperColor.isDark ? .dark : .light)
                var ink = UIImage()
                traits.performAsCurrent { ink = drawing.image(from: pageRect, scale: 2) }
                ink.draw(in: pageRect)
            }
        }
        return url
    }
}
