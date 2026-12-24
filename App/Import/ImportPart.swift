import Foundation
import PDFKit

/// One file on its way in: what opens it, and which of its pages are wanted.
nonisolated struct ImportPart: Sendable {
    var url: URL
    var password: String?
    /// The pages by their places from 0. Nil for all of them.
    var places: [Int]?

    /// The wanted pages of all the parts, in order, as one PDF that opens without a password.
    /// One whole file that opens for everyone is handed back as it is, not written again;
    /// anything else is a new file, which the caller deletes.
    @concurrent static func file(of parts: [ImportPart]) async throws -> URL {
        if parts.count == 1, parts[0].password == nil, parts[0].places == nil { return parts[0].url }
        let joined = PDFDocument()
        for part in parts {
            guard let document = PDFDocument(url: part.url),
                  !document.isLocked || document.unlock(withPassword: part.password ?? "") else { throw ImportError.unreadable }
            for place in part.places ?? Array(0..<document.pageCount) {
                try Task.checkCancellation()
                guard let page = document.page(at: place)?.copy() as? PDFPage else { throw ImportError.unreadable }
                joined.insert(page, at: joined.pageCount)
            }
        }
        let url = FileManager.default.temporaryDirectory.appending(path: "import-\(UUID().uuidString).pdf")
        guard joined.pageCount > 0, joined.write(to: url) else {
            try? FileManager.default.removeItem(at: url)
            throw ImportError.notPrepared
        }
        return url
    }
}
