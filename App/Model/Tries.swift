import Foundation

/// The three things to try on the first page after the opening, one at a time: writing, taking a
/// line back, and the pen held still. Each is over once it was done, and "לדלג" ends them all.
nonisolated enum Tries {
    /// Which of them the student is at, from 1; nothing when there are none.
    static let key = "opening.try"
    static let count = 3

    static func start(in defaults: UserDefaults) { defaults.set(1, forKey: key) }

    /// The one after it, and 0 after the last.
    static func after(_ at: Int) -> Int { at < count ? at + 1 : 0 }

    /// What stands here for this student: by the settings, and by what they write with.
    struct Hand: Equatable, Sendable {
        var twoFingers = true
        var threeFingers = true
        var tapsTwice = false
        /// A pencil wrote here, and a line that is held at its end straightens. The third try is
        /// that one; without it, the tools.
        var holds = true

        init(twoFingers: Bool = true, threeFingers: Bool = true, tapsTwice: Bool = false, holds: Bool = true) {
            (self.twoFingers, self.threeFingers, self.tapsTwice, self.holds) = (twoFingers, threeFingers, tapsTwice, holds)
        }

        @MainActor init(snaps: Bool, defaults: UserDefaults = .standard) {
            self.init(twoFingers: InputSettings.isOn(InputSettings.twoFingerUndo, in: defaults), threeFingers: InputSettings.isOn(InputSettings.threeFingerRedo, in: defaults),
                      tapsTwice: InputSettings.isOn(InputSettings.tapsTwice, in: defaults), holds: snaps && defaults.bool(forKey: InputSettings.pencilSeen))
        }
    }

    static func words(_ at: Int, done: Bool, _ hand: Hand) -> (title: String, line: String) {
        let taps = hand.tapsTwice ? "הקשה כפולה בשלוש אצבעות מחזירה אותו." : "שלוש אצבעות מחזירות אותו."
        return switch (at, done) {
        case (1, false): ("כותבים משהו על הדף", "איפה שרוצים.")
        case (1, true): ("הקו על הדף", "הוא נשמר לבד.")
        case (2, false) where !hand.twoFingers: ("נוגעים בחץ אחורה, למעלה", "והקו האחרון נעלם.")
        case (2, false): (hand.tapsTwice ? "מקישים פעמיים בשתי אצבעות" : "נוגעים בדף בשתי אצבעות", "והקו האחרון נעלם.")
        case (2, true): ("הקו נעלם", hand.threeFingers ? taps : "")
        case (_, false) where !hand.holds: ("בוחרים כלי אחר", "העטים, המרקר והמחק נמצאים בסרגל הכלים.")
        case (_, true) where !hand.holds: ("הכלי הוחלף", "הקשה נוספת עליו פותחת את האפשרויות שלו.")
        case (_, false): ("מושכים קו ועוצרים בסופו", "בלי להרים את העט, והקו מתיישר.")
        case (_, true): ("הקו התיישר", "גם עיגולים וחצים הופכים לצורה.")
        }
    }
}
