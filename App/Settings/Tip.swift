import Foundation

/// What a hand could not guess: said the first time it happens, in one line over the page, and
/// never again until the student asks for it in the settings.
nonisolated enum Tip: String, CaseIterable, Sendable {
    case text, `return`, scribble, undo

    /// `twoFingers`: a tap with two of them takes back.
    func words(twoFingers: Bool) -> String? {
        switch self {
        case .text: "הקשה על הדף פותחת שם טקסט."
        case .return: "העט חזר לבד אחרי המחיקה. אפשר לשנות את זה באפשרויות של המחק."
        case .scribble: "הקשקוש מחק את מה שמתחתיו. " + (twoFingers ? "הקשה בשתי אצבעות מחזירה." : "החץ אחורה מחזיר.")
        case .undo: twoFingers ? "אפשר לבטל גם בהקשה בשתי אצבעות על הדף." : nil
        }
    }

    private var key: String { "told.\(rawValue)" }

    /// The line, the first time it is asked for.
    func first(in defaults: UserDefaults = .standard) -> String? {
        guard !defaults.bool(forKey: key), let words = words(twoFingers: InputSettings.isOn(InputSettings.twoFingerUndo, in: defaults)) else { return nil }
        defaults.set(true, forKey: key)
        return words
    }

    static func anyTold(in defaults: UserDefaults = .standard) -> Bool { allCases.contains { defaults.bool(forKey: $0.key) } }

    static func startAgain(in defaults: UserDefaults = .standard) { for tip in allCases { defaults.removeObject(forKey: tip.key) } }
}
