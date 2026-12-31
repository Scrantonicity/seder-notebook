import Foundation

/// Which of the pen's three feels is chosen in the settings. One that is not known here, or none: `balanced`.
nonisolated extension PenPressure.Curve {
    static let key = "input.penCurve"

    /// Where the settings' row keeps the choice: with the app's own settings. A test names a place of its own, for itself alone.
    @TaskLocal static var suite: String?
    static var settings: UserDefaults { suite.flatMap { UserDefaults(suiteName: $0) } ?? .standard }

    static func chosen(in defaults: UserDefaults = settings) -> Self {
        defaults.string(forKey: key).flatMap(Self.init) ?? .balanced
    }
}

enum PenChoiceWords {
    static let title = "תחושת העט"
    static let text = "כמה הקו משתנה עם הלחיצה, בעט הכדורי. מה שכבר כתוב לא משתנה."

    static func name(of curve: PenPressure.Curve) -> String {
        switch curve {
        case .calm: "רגוע"
        case .balanced: "מאוזן"
        case .bold: "מודגש"
        }
    }
}
