import Foundation

/// The first opening in a launch: whether it may come, and in a picture the answers it stands on.
extension Launch {
    /// `-uiTestOpening`, in a UI test: the first launch, as on an iPad this app was never on. With
    /// "platform" after it the build has an address, and signing in there is closed at once, or
    /// with "stranger" it finds no account, and with "account" one of the notebook alone; with
    /// "keep" what the last launch left is kept, as when the app is closed in the middle.
    private static let openingTest: String? = {
        guard isUITest, ProcessInfo.processInfo.arguments.contains("-uiTestOpening") else { return nil }
        return value(after: "-uiTestOpening") ?? ""
    }()

    static let isOpening = sample?.hasPrefix("opening-") == true || sample == "platform-opening" || sample == "platform-opened"
    static let showsOpening = isOrdinary || openingTest != nil || isOpening

    /// Whether the opening comes by itself over this library. "platform-opened" shows what comes of
    /// signing in, and "opening-home" the first screen of whoever went by the questions.
    static func opens(_ store: NotebookStore) -> Bool {
        if sample == "opening-home" { _ = store.createForToday() }
        return sample == "platform-opened" || showsOpening && OpeningAnswers.isDue(store, defaults: toolDefaults)
    }

    /// The made-up platform has no student yet.
    static let isSignedOut = sample == "platform-off" || sample == "platform-erased" || sample?.hasPrefix("platform-account") == true || sample == "platform-opening" || ["platform", "stranger", "account"].contains(openingTest)

    /// "opening-third-start" and the like, in a picture: a window a third of an iPad wide.
    static let openingWidth: CGFloat? = sample?.hasPrefix("opening-third") == true ? 375 : nil

    /// A test that is not of the opening has none of it either, also right after one that is.
    static func prepareOpening() {
        guard isOpening || isUITest, openingTest != "keep" else { return }
        for key in OpeningAnswers.keys { toolDefaults.removeObject(forKey: key) }
    }

    /// Where a student signs in; nil for the real page.
    static let browser: SederConnection.Browser? = openingTest == nil && !isOpening ? nil : { page in
        guard openingTest == "stranger" || openingTest == "account", let state = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "state" })?.value,
              let back = URL(string: "seder-notebook://connected?\(openingTest == "account" ? "code=made-up" : "error=no_account")&state=\(state)") else { throw CancellationError() }
        return back
    }

    /// What the made-up platform is asked through: in the test with "account" it answers, and nothing leaves the iPad.
    static var platformSession: URLSession {
        guard openingTest == "account" else { return PenAPI.ownSession }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MadeUpAnswers.self]
        return URLSession(configuration: configuration)
    }

    /// The answers a picture opens on; nil to begin at the beginning.
    static var openingAnswers: OpeningAnswers? {
        guard isOpening, let screen = sample?.split(separator: "-").last else { return nil }
        var answers = OpeningAnswers()
        guard !["start", "opening", "opened", "home"].contains(screen) else { return nil }
        answers.begin()
        answers.choose(screen == "school" ? .high : .degree)
        guard screen != "place" else { return answers }
        answers.next(from: .place)
        for name in ["כלכלה ומנהל עסקים", "פסיכולוגיה"] where answers.step == .fields { answers.toggle(field: name) }
        if screen == "long" {
            answers.add(field: "Science, Technology and Society")
            answers.add(field: "לימודי מזרח אסיה והמזרח התיכון")
        }
        guard screen != "fields" else { return answers }
        answers.next(from: .fields)
        let chosen = screen == "many" ? answers.offered : answers.offered.enumerated().filter { [0, 1, 3, 4].contains($0.offset) }.map(\.element)
        for name in chosen { answers.toggle(course: name) }
        if screen == "long" {
            answers.add(course: "מבוא לסטטיסטיקה לפסיכולוגים ולמדעי ההתנהגות")
            answers.add(course: "Introduction to Machine Learning, 2027")
        }
        if screen == "ready" || screen == "many" || screen == "none" { answers.next(from: .courses) }
        return answers
    }
}

/// A platform that gives everyone who signs in an account of the notebook alone.
private nonisolated final class MadeUpAnswers: URLProtocol {
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let answer = HTTPURLResponse(url: url, statusCode: request.httpMethod == "DELETE" ? 204 : 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"]) else { return }
        client?.urlProtocol(self, didReceive: answer, cacheStoragePolicy: .notAllowed)
        if request.httpMethod != "DELETE" {
            client?.urlProtocol(self, didLoad: Data((request.httpMethod == "POST" ? #"{"token":"snb_made-up","kind":"notebook"}"# : #"{"name":"שם לדוגמה","address":"student@example.com","seder":"none"}"#).utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}
