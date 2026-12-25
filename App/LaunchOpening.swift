import Foundation

/// The first opening in a launch: whether it may come, and in a picture the answers it stands on.
extension Launch {
    /// `-uiTestOpening`, in a UI test: the first launch, as on an iPad this app was never on. With
    /// "platform" after it the build has an address, and signing in there is closed at once; with
    /// "keep" what the last launch left is kept, as when the app is closed in the middle.
    private static let openingTest: String? = {
        guard isUITest, ProcessInfo.processInfo.arguments.contains("-uiTestOpening") else { return nil }
        return value(after: "-uiTestOpening") ?? ""
    }()

    static let isOpening = sample?.hasPrefix("opening-") == true || sample == "platform-opening" || sample == "platform-opened"
    static let showsOpening = isOrdinary || openingTest != nil || isOpening

    /// The made-up platform has no student yet.
    static let isSignedOut = sample == "platform-off" || sample == "platform-opening" || openingTest == "platform"

    /// "opening-third-start" and the like, in a picture: a window a third of an iPad wide.
    static let openingWidth: CGFloat? = sample?.hasPrefix("opening-third") == true ? 375 : nil

    static func prepareOpening() {
        guard isOpening || openingTest != nil, openingTest != "keep" else { return }
        for key in OpeningAnswers.keys { toolDefaults.removeObject(forKey: key) }
    }

    /// Where a student signs in; nil for the real page.
    static let browser: SederConnection.Browser? = openingTest == nil && !isOpening ? nil : { _ in throw CancellationError() }

    /// The answers a picture opens on; nil to begin at the beginning.
    static var openingAnswers: OpeningAnswers? {
        guard isOpening, let screen = sample?.split(separator: "-").last else { return nil }
        var answers = OpeningAnswers()
        guard screen != "start", screen != "opening", screen != "opened" else { return nil }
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
