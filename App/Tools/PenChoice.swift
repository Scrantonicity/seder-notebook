import Foundation

/// Which pen writes under the pencil, to compare them by hand. Only a build that is still on trial asks;
/// in every other one it is `now`.
nonisolated enum PenChoice: String, CaseIterable, Sendable {
    /// The app's pen as it was: its line goes on to where the pencil was lost, and is drawn as far ahead as the system guesses.
    case before
    /// The app's pen: `PenPressure`, "The end of a line", and `PressureLine`, "Frames".
    case now
    /// PencilKit's own.
    case system

    static let key = "input.penChoice"

    /// A build from Xcode, for the simulator or from TestFlight.
    static let isAsked: Bool = {
        #if DEBUG || targetEnvironment(simulator)
        true
        #else
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }()

    static func chosen(in defaults: UserDefaults, isAsked: Bool = isAsked) -> PenChoice {
        isAsked ? defaults.string(forKey: key).flatMap(Self.init) ?? .now : .now
    }
}

enum PenChoiceWords {
    static let title = "השוואת עטים"
    static let text = "בוחרים איזה עט כותב, וכותבים בעט הכדורי. מה שכבר כתוב לא משתנה."

    static func name(of choice: PenChoice) -> String {
        switch choice {
        case .before: "כמו היום"
        case .now: "חדש"
        case .system: "העט של אפל"
        }
    }
}
