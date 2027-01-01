import CryptoKit
import Foundation

/// A course site: the address its pages are under, and what is known of the ways through it.
/// Nothing here goes to the network.
nonisolated struct CourseSite: Equatable, Sendable {
    /// Without a slash at its end. The site can be under a folder of its host.
    let base: String

    init(base: String) { self.base = base }

    /// The site any address on it is of: a safe address only, a real host name, no name or password
    /// in it, cut at the site's own folders and at any page: what follows a page can be a key.
    init?(typed: String) {
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty, var parts = URLComponents(string: typed.contains("://") ? typed : "https://\(typed)"),
              parts.scheme?.lowercased() == "https", parts.user == nil, parts.password == nil,
              let host = parts.host?.lowercased(), host.contains("."), !host.hasSuffix("."), !host.contains(":"),
              !host.allSatisfy({ $0.isNumber || $0 == "." }), !host.hasSuffix(".localhost") else { return nil }
        let own = /\/(?:(?:my|course|mod|login|user|calendar|grade|message|admin|blocks|local|auth|enrol|badges|report|question|theme|lib|webservice|rss)(?:\/.*)?|[^\/]+\.php(?:\/.*)?)$/
        (parts.scheme, parts.host, parts.query, parts.fragment) = ("https", host, nil, nil)
        parts.path = parts.path.replacing(own, with: "")
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        guard let base = parts.string else { return nil }
        self.base = base
    }

    var host: String { URL(string: base)?.host() ?? base }
    var signIn: URL? { URL(string: "\(base)/login/index.php") }
    var home: URL? { URL(string: "\(base)/my/") }
    var service: URL? { URL(string: "\(base)/webservice/rest/server.php") }

    /// Where the site gives a key to who has just signed in. `pass` comes back signed in the answer.
    func keyPage(pass: String) -> URL? {
        URL(string: "\(base)/admin/tool/mobile/launch.php?service=moodle_mobile_app&passport=\(pass)&urlscheme=\(Self.scheme)")
    }

    /// The path of an address on this site, from its base on and without what was asked; nil elsewhere.
    func path(of url: URL) -> String? {
        let plain = url.absoluteString.prefix { $0 != "?" && $0 != "#" }
        guard plain == base || plain.hasPrefix("\(base)/") else { return nil }
        return String(plain.dropFirst(base.count))
    }

    /// The pages a sign-in ends on. A site can give a key only until one of them was shown.
    func isLanding(_ url: URL) -> Bool { path(of: url).map { ["", "/", "/index.php", "/my", "/my/", "/my/index.php"].contains($0) } ?? false }

    /// A page of the site that only who is signed in gets to: any that is not of the sign-in itself.
    func isInside(_ url: URL) -> Bool {
        path(of: url).map { path in !["/login/", "/auth/", "/admin/tool/"].contains { path.hasPrefix($0) } } ?? false
    }

    func isKeyPage(_ url: URL) -> Bool { path(of: url) == "/admin/tool/mobile/launch.php" }

    /// A file is asked for with the key only at the site's own address for files.
    func holds(file url: URL) -> Bool { path(of: url)?.hasPrefix("/webservice/pluginfile.php/") ?? false }

    // MARK: The key

    static let scheme = "moodlemobile"

    struct Key: Equatable, Sendable {
        let secret: Secret
        /// The answer is to what this visit asked, on this site.
        let isSigned: Bool
    }

    /// The key in the address the site answers with. A third part of the answer opens the site
    /// itself as the student: it is not read, not kept and not told of.
    func key(in url: URL, pass: String) -> Key? {
        let head = "\(Self.scheme)://token="
        guard url.absoluteString.hasPrefix(head) else { return nil }
        var packed = String(url.absoluteString.dropFirst(head.count)).removingPercentEncoding ?? ""
        packed = packed.replacing("-", with: "+").replacing("_", with: "/")
        while packed.hasSuffix("=") { packed.removeLast() }
        packed += String(repeating: "=", count: (4 - packed.count % 4) % 4)
        guard let data = Data(base64Encoded: packed) else { return nil }
        let parts = String(decoding: data, as: UTF8.self).components(separatedBy: ":::")
        guard parts.count >= 2, parts[0].wholeMatch(of: /[0-9a-fA-F]{32}/) != nil, parts[1].wholeMatch(of: /[0-9a-fA-F]{32}/) != nil else { return nil }
        let signature = Insecure.MD5.hash(data: Data((base + pass).utf8)).map { String(format: "%02x", $0) }.joined()
        return Key(secret: Secret(parts[1]), isSigned: parts[0].lowercased() == signature)
    }

    // MARK: What is told

    /// An address as it can be told to someone else: the host, and on the site itself the page too.
    /// Never what was asked of it, a file's name, or a path elsewhere: they can say who it is.
    func told(_ url: URL) -> String {
        let host = url.host() ?? url.scheme ?? ""
        guard let path = path(of: url) else { return host }
        guard let end = path.range(of: ".php") else { return path.count > 1 && isLanding(url) ? "\(host)\(path)" : host }
        return "\(host)\(path[..<end.upperBound])"
    }
}
