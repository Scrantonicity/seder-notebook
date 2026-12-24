import CommonCrypto
import Foundation
import Observation

/// The notebooks and subjects that open only with a password, on this iPad.
///
/// It is the screen that is locked, not the files: they are encrypted as every file on the iPad
/// is, and the password is no part of that. So a password that was forgotten can never cost what
/// was written: whoever knows the iPad's own passcode can set another. The password itself is
/// kept nowhere, only what tells whether a typed one is it (`locks.json`, beside the index).
@Observable
final class Locks {
    /// What is on disk. Every field that was added later is optional.
    nonisolated struct Kept: Codable, Equatable, Sendable {
        var salt: Data
        var rounds: Int
        var hash: Data
        var hint: String?
        /// Face ID or Touch ID opens too.
        var face = true
        var notebooks: Set<UUID> = []
        var subjects: Set<UUID> = []
        /// Wrong passwords in a row, and until when none is taken.
        var wrong = 0
        var until: Date?
    }

    var kept: Kept? { file.value }
    /// What was opened since the app was last on the screen.
    private(set) var opened: Set<UUID> = []
    /// Said once, when the file could not be read or did not open, and nothing is locked.
    let trouble: String?

    private let file: KeptFile<Kept?>
    private let now: () -> Date
    /// How long it takes to try one password on the iPad: some tenths of a second.
    private let rounds: Int
    /// Wrong passwords that are answered at once.
    nonisolated static let free = 5

    init(directory: URL, now: @escaping () -> Date = Date.init, rounds: Int = 300_000) {
        let file = KeptFile<Kept?>(directory.appending(path: "locks.json"), empty: nil, now: now)
        (self.file, self.now, self.rounds) = (file, now, rounds)
        // The notebooks open: what was written comes before who may see it.
        trouble = switch file.found {
        case .none, .read: nil
        case .damaged: "הנעילות לא נקראו, ולכן המחברות פתוחות. אפשר לקבוע סיסמה חדשה בהגדרות."
        case .unopened: "הנעילות לא נפתחו עכשיו, ולכן המחברות פתוחות. כדאי לסגור את האפליקציה ולפתוח אותה שוב."
        }
    }

    var hasPassword: Bool { kept != nil }

    func isOn(_ id: UUID) -> Bool { kept.map { $0.notebooks.contains(id) || $0.subjects.contains(id) } ?? false }

    // MARK: The password

    /// The first password, or another in place of the one there is. What is locked stays so.
    func setPassword(_ password: String, hint: String, face: Bool) throws {
        let salt = Data((0..<16).map { _ in UInt8.random(in: .min ... .max) })
        let hash = Self.hash(password, salt: salt, rounds: rounds)
        let hint = hint.trimmingCharacters(in: .whitespacesAndNewlines)
        try file.change { kept in
            var next = kept ?? Kept(salt: salt, rounds: rounds, hash: hash)
            (next.salt, next.rounds, next.hash) = (salt, rounds, hash)
            (next.hint, next.face, next.wrong, next.until) = (hint.isEmpty ? nil : hint, face, 0, nil)
            kept = next
        }
    }

    func setFace(_ face: Bool) throws { try file.change { $0?.face = face } }

    /// No password, and nothing locked.
    func remove() throws {
        try file.clear()
        opened = []
    }

    /// How long until a password is taken again. Nil: now.
    var wait: TimeInterval? {
        guard let left = kept?.until?.timeIntervalSince(now()), left > 0 else { return nil }
        // A clock that was moved does not keep anybody out for longer than the longest wait.
        return min(left, 900)
    }

    /// Whether this is the password. After some wrong ones it takes longer each time.
    func check(_ password: String) -> Bool {
        guard let there = kept, wait == nil else { return false }
        let right = Self.hash(password, salt: there.salt, rounds: there.rounds) == there.hash
        try? file.change(keeping: true) { kept in
            guard var next = kept else { return }
            next.wrong = right ? 0 : next.wrong + 1
            next.until = next.wrong < Self.free ? nil : now().addingTimeInterval(min(30 * pow(2, Double(next.wrong - Self.free)), 900))
            kept = next
        }
        return right
    }

    private nonisolated static func hash(_ password: String, salt: Data, rounds: Int) -> Data {
        // One text in two spellings is one password.
        let password = Array(password.precomposedStringWithCanonicalMapping.utf8).map { CChar(bitPattern: $0) }
        var out = [UInt8](repeating: 0, count: 32)
        CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.count, Array(salt), salt.count,
                             CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds), &out, 32)
        return Data(out)
    }

    // MARK: What is locked

    func lock(notebooks: Set<UUID> = [], subjects: Set<UUID> = []) throws {
        try file.change { kept in
            kept?.notebooks.formUnion(notebooks)
            kept?.subjects.formUnion(subjects)
        }
        opened.subtract(notebooks.union(subjects))
    }

    func unlock(_ id: UUID) throws {
        try file.change { kept in
            kept?.notebooks.remove(id)
            kept?.subjects.remove(id)
        }
    }

    /// A copy of a notebook that is locked by itself is locked too, and open if that one is.
    func carry(from id: UUID, to copy: UUID) {
        // When it cannot be written it is locked for this run of the app at the least.
        try? file.change(keeping: true) { kept in
            if kept?.notebooks.contains(id) == true { kept?.notebooks.insert(copy) }
        }
        if isOn(copy), opened.contains(id) { opened.insert(copy) }
    }

    func open(_ ids: some Sequence<UUID>) { opened.formUnion(ids) }

    /// Everything that was opened is closed again, but for what is in use in the background.
    func closeAll(except busy: Set<UUID> = []) { opened.formIntersection(busy) }
}

extension NotebookStore {
    /// The locks a notebook is behind and that were not opened: its own, and those of its
    /// subject and of the subjects that one is in.
    func closed(_ notebook: Notebook) -> [UUID] {
        guard locks.hasPassword else { return [] }
        return ([notebook.id] + chain(to: notebook.subject).map(\.id)).filter { locks.isOn($0) && !locks.opened.contains($0) }
    }

    /// Nothing of what is in the notebook is shown.
    func isLocked(_ notebook: Notebook) -> Bool { !closed(notebook).isEmpty }
    func isLocked(_ id: UUID) -> Bool { locks.hasPassword && (notebook(id).map { isLocked($0) } ?? false) }

    /// Whether it asks for a password at all, also while it is open.
    func hasLock(_ notebook: Notebook) -> Bool {
        locks.hasPassword && ([notebook.id] + chain(to: notebook.subject).map(\.id)).contains(where: locks.isOn)
    }

    /// The locks to open before something is done to these notebooks and subjects.
    func closed(notebooks: [UUID], subjects: [UUID] = []) -> [UUID] {
        Array(Set(notebooks.compactMap { notebook($0) }.flatMap { closed($0) } + subjects.flatMap { chain(to: $0) }.map(\.id).filter { locks.isOn($0) && !locks.opened.contains($0) }))
    }
}
