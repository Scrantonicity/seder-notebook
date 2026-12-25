import Foundation

/// An address of a site or a video, as a student types or pastes it.
nonisolated enum WebLink {
    /// Nil when it is no address. One without `https` gets it, and so does an old `http`, which
    /// the system does not open inside an app.
    static func url(typed: String) -> URL? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        guard var parts = URLComponents(string: text.contains("://") ? text : "https://" + text) else { return nil }
        guard ["http", "https"].contains(parts.scheme?.lowercased()) else { return nil }
        parts.scheme = "https"
        guard let host = parts.host, host.contains("."), !host.hasPrefix("."), !host.hasSuffix("."), parts.user == nil else { return nil }
        return parts.url
    }

    /// Whether it leads to a video, as far as its address tells.
    static func isVideo(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        if ["mp4", "mov", "m4v", "m3u8"].contains(url.pathExtension.lowercased()) { return true }
        return ["youtube.com", "youtu.be", "vimeo.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }
}
