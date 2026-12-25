import Foundation

/// What a new window opens on: a notebook, on a page of it or where it was left, or the library.
/// Each is another one, so asking twice for the same notebook makes two windows.
nonisolated struct WindowStart: Codable, Hashable, Sendable {
    var id = UUID()
    var notebook: UUID?
    var page: UUID?
}
