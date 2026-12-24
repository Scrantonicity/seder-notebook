import Foundation

/// Where letters lead when it is not out of the app: a notebook, or one page of it. It is kept as
/// the address of any other link, so a build that does not know it shows a link and keeps it.
nonisolated struct NotebookLink: Hashable, Sendable {
    static let scheme = "seder-notebook"

    let notebook: UUID
    var page: UUID?

    init(notebook: UUID, page: UUID? = nil) { (self.notebook, self.page) = (notebook, page) }

    init?(_ url: URL) {
        guard url.scheme?.lowercased() == Self.scheme, let notebook = url.host().flatMap(UUID.init(uuidString:)) else { return nil }
        self.init(notebook: notebook, page: url.pathComponents.last.flatMap(UUID.init(uuidString:)))
    }

    var address: String { "\(Self.scheme)://\(notebook.uuidString)" + (page.map { "/\($0.uuidString)" } ?? "") }

    /// Why there is nowhere to go, in the words the student is shown. Nil: it is there.
    func trouble(among notebooks: [Notebook]) -> String? {
        guard let there = notebooks.first(where: { $0.id == notebook }) else { return "המחברת שהקישור מוביל אליה נמחקה." }
        return page == nil || there.livePages.contains { $0.id == page } ? nil : "העמוד שהקישור מוביל אליו נמחק."
    }
}
