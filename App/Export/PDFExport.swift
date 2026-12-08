import PDFKit
import UIKit

enum PDFExport {
    /// Writes the notebook's live pages, or those of them in `pages`, in the notebook's order, to
    /// a PDF in the temporary directory and returns its URL. Each PDF page has its page's size.
    /// A slide stays a PDF page inside it and typed text stays text; the ink is a picture (see
    /// `PageImage.draw`). Everything is read from the store: a canvas that shows the notebook
    /// saves first.
    static func write(_ notebook: Notebook, pages: [UUID]? = nil, store: NotebookStore) throws -> URL {
        let chosen = notebook.livePages.filter { pages?.contains($0.id) ?? true }
        // Without a page the renderer writes a file that is no PDF.
        guard !chosen.isEmpty else { throw CocoaError(.fileWriteUnknown) }
        let name = notebook.title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>")).joined()
        let url = FileManager.default.temporaryDirectory.appending(path: "\(name.isEmpty ? "מחברת" : name).pdf")

        try UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: PageGeometry.size)).writePDF(to: url) { context in
            for page in chosen {
                // A page's ink is drawn as a picture of some megabytes: let go of it before the next page.
                autoreleasepool {
                    context.beginPage(withBounds: CGRect(origin: .zero, size: page.size), pageInfo: [:])
                    PageImage.draw(page, ink: store.drawing(notebook: notebook.id, page: page.id),
                                   source: page.background.flatMap { store.sourceDocument(notebook: notebook.id, source: $0.source) },
                                   elements: store.elements(notebook: notebook.id, page: page.id),
                                   media: store.mediaFolder(notebook.id), in: context.cgContext)
                }
            }
        }
        return url
    }
}
