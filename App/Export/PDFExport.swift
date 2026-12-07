import PencilKit
import UIKit

enum PDFExport {
    /// Renders every page (paper + ink) into a PDF in the temporary directory and returns its URL.
    /// ponytail: ink is drawn as a 2x image, not vectors; switch to stroke paths when
    /// export quality or file size matters (submissions, printing).
    static func write(_ notebook: Notebook, store: NotebookStore) throws -> URL {
        let pageRect = CGRect(origin: .zero, size: PageGeometry.size)
        let name = notebook.title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined()
        let url = FileManager.default.temporaryDirectory.appending(path: "\(name.isEmpty ? "מחברת" : name).pdf")
        let traits = UITraitCollection(userInterfaceStyle: notebook.paperColor.isDark ? .dark : .light)

        try UIGraphicsPDFRenderer(bounds: pageRect).writePDF(to: url) { context in
            for page in notebook.pages {
                context.beginPage()
                PaperRenderer.draw(notebook.paper, color: notebook.paperColor, in: context.cgContext)
                let drawing = store.drawing(notebook: notebook.id, page: page)
                var ink = UIImage()
                traits.performAsCurrent { ink = drawing.image(from: pageRect, scale: 2) }
                ink.draw(in: pageRect)
            }
        }
        return url
    }
}
