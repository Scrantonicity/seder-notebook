import Foundation

enum PDFExport {
    /// Writes the notebook's live pages, or those of them in `pages`, in the notebook's order, to
    /// a PDF in the temporary directory and returns its URL. Each PDF page has its page's size.
    /// A slide stays a PDF page inside it and typed text stays text; each stroke of the pens is a
    /// shape of its own (see `PageImage.draw`). Everything is read from the store: a canvas that shows the notebook
    /// saves first. For a screen that waits for its file; `ExportJob.files` does not hold it up.
    static func write(_ notebook: Notebook, pages: [UUID]? = nil, store: NotebookStore) throws -> URL {
        let made = try ExportJob([notebook], pages: pages, store: store).write()
        if !made.unread.isEmpty { store.lastError = Words.unread(made.unread, ofOne: true) }
        return made.urls[0]
    }
}
