import Foundation

/// What a course site says of a student's courses, asked with their key straight from this iPad.
nonisolated struct CourseSiteReader: Sendable {
    let site: CourseSite
    let key: Secret
    var session = PenAPI.ownSession

    struct Me: Decodable, Sendable { let userid: Int }
    struct Course: Decodable, Identifiable, Sendable { let id: Int; let fullname: String }

    struct File: Decodable, Identifiable, Sendable {
        let filename: String
        let fileurl: URL
        var id: URL { fileurl }
    }

    enum Trouble: Error, Equatable {
        case offline
        /// Held back by the site: it is not asked again by itself.
        case busy
        /// The site's own word for why it did not answer, which names no one.
        case refused(String)
        case unreadable

        /// For the list of what happened.
        var told: String {
            switch self {
            case .offline: "אין תשובה מהרשת"
            case .busy: "האתר עמוס"
            case .refused(let why): "האתר סירב: \(why)"
            case .unreadable: "תשובה שלא נקראת"
            }
        }
    }

    func me() async throws -> Me { try await ask("core_webservice_get_site_info") }

    func courses(of me: Me) async throws -> [Course] { try await ask("core_enrol_get_users_courses", ["userid": "\(me.userid)"]) }

    /// The files of a course, in the order of its page.
    func files(of course: Course) async throws -> [File] {
        struct Part: Decodable {
            struct Module: Decodable { let contents: [Content]? }
            struct Content: Decodable { let type: String; let filename: String?; let fileurl: String? }
            let modules: [Module]
        }
        let parts: [Part] = try await ask("core_course_get_contents", ["courseid": "\(course.id)"])
        return parts.flatMap(\.modules).flatMap { $0.contents ?? [] }.compactMap { content in
            guard content.type == "file", let name = content.filename, let url = content.fileurl.flatMap(URL.init(string:)), site.holds(file: url) else { return nil }
            return File(filename: name, fileurl: url)
        }
    }

    /// A file of a course, in a folder of its own that is the caller's to remove.
    func download(_ file: File) async throws -> URL {
        guard site.holds(file: file.fileurl) else { throw Trouble.unreadable }
        let data = try await post(file.fileurl, ["token": key.value])
        // A refusal comes as words where the file should be.
        if let refusal = try? JSONDecoder().decode(Refusal.self, from: data) { throw Trouble.refused(refusal.errorcode) }
        let place = try Self.place(for: file.filename)
        try data.write(to: place)
        return place
    }

    /// Where a file that arrives is put, under the name it came with and in no folder that name asks for.
    static func place(for name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "site-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = name.split(separator: "/").last.map(String.init) ?? ""
        return folder.appending(path: name.isEmpty || name == "." || name == ".." ? "file" : name)
    }

    private struct Refusal: Decodable { let errorcode: String }

    private func ask<Answer: Decodable>(_ what: String, _ about: [String: String] = [:]) async throws -> Answer {
        guard let service = site.service else { throw Trouble.unreadable }
        let data = try await post(service, about.merging(["wstoken": key.value, "wsfunction": what, "moodlewsrestformat": "json"]) { $1 })
        if let refusal = try? JSONDecoder().decode(Refusal.self, from: data) { throw Trouble.refused(refusal.errorcode) }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw Trouble.unreadable }
        return answer
    }

    /// The key goes in the body: an address is kept in the logs of whatever it passes through.
    private func post(_ url: URL, _ fields: [String: String]) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Seder/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(fields.map { "\($0)=\(PenAPI.escaped($1))" }.joined(separator: "&").utf8)
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request, delegate: PenAPI.NoRedirect.one) } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw Trouble.offline
        }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return data
        case 429, 503: throw Trouble.busy
        case let status: throw Trouble.refused("\(status)")
        }
    }
}
