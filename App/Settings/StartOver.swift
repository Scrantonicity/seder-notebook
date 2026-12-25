import Foundation

/// Every choice of the student back to how the app came. What is the student's own is not a
/// choice and stays: the notebooks, the password, the folder of the backup, the calendar, and
/// which notebook was open last.
nonisolated enum StartOver {
    /// How the keys of the choices begin, or a whole key.
    static let choices = ["input.", "view.", "tools.", "window.", "new.notebook", "library.sort", "library.layout", "told.",
                          "export.", "import.", "text.", "transcript.", "playRate", "voiceBoost", "soundTone", "picture.corner", "note.pattern"]

    static func clear(_ defaults: UserDefaults) {
        for key in defaults.dictionaryRepresentation().keys where choices.contains(where: { key.hasPrefix($0) }) {
            defaults.removeObject(forKey: key)
        }
    }
}
