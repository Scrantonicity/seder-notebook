import Foundation

/// Which curve the pen writes with, to compare them by hand. Only a build that is still on trial asks; in every
/// other one it is `new`. Once one is chosen this file goes, with its row in the settings, its tests and the
/// curves that were not chosen.
nonisolated extension PenPressure.Curve {
    static let key = "input.penCurve"

    /// A build from Xcode, for the simulator or from TestFlight.
    static let isAsked: Bool = {
        #if DEBUG || targetEnvironment(simulator)
        true
        #else
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }()

    /// Where the settings' row keeps the choice: with the app's own settings. A test names a place of its own, for itself alone.
    @TaskLocal static var suite: String?
    static var settings: UserDefaults { suite.flatMap { UserDefaults(suiteName: $0) } ?? .standard }

    static func chosen(in defaults: UserDefaults = settings, isAsked: Bool = isAsked) -> Self {
        isAsked ? defaults.string(forKey: key).flatMap(Self.init) ?? .new : .new
    }
}

enum PenChoiceWords {
    static let title = "השוואת עטים"
    static let text = "בוחרים כמה הקו משתנה עם הלחיצה, וכותבים בעט הכדורי. מה שכבר כתוב לא משתנה."

    static func name(of curve: PenPressure.Curve) -> String {
        switch curve {
        case .last: "כמו בגרסה הקודמת"
        case .new: "חדש"
        case .strong: "חזק יותר"
        }
    }
}
