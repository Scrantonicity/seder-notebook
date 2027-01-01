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

    private(set) var kept: Kept?
    /// What was opened since the app was last on the screen.
    private(set) var opened: Set<UUID> = []
    /// Said once, when the file could not be read and nothing is locked any more.
    private(set) var trouble: String?
    /// The file is there and does not open: what is locked is not known, so everything is, until it opens.
    private(set) var isUnopened = false

    private let url: URL
    private let now: () -> Date
    /// How long it takes to try one password on the iPad: some tenths of a second.
    private let rounds: Int
    /// Wrong passwords that are answered at once.
    nonisolated static let free = 5

    init(directory: URL, now: @escaping () -> Date = Date.init, rounds: Int = 300_000) {
        (url, self.now, self.rounds) = (directory.appending(path: "locks.json"), now, rounds)
        read()
        if isUnopened { trouble = "הנעילות לא נפתחו כרגע, ולכן כל המחברות נעולות. האפליקציה מנסה שוב." }
    }

    /// Reads the locks again when they did not open. False while they do not.
    func openAgain() -> Bool {
        if isUnopened { read() }
        return !isUnopened
    }

    private func read() {
        let data: Data?
        do { (data, isUnopened) = (try Data.opened(at: url), false) } catch { (data, isUnopened) = (nil, true) }
        guard let data else { return }
        kept = try? JSONDecoder().decode(Kept.self, from: data)
        if kept == nil {
            // It is set aside and the notebooks open: what was written comes before who may see it.
            try? setAside()
            trouble = "הנעילות לא נקראו, ולכן המחברות פתוחות. אפשר לקבוע סיסמה חדשה בהגדרות."
        }
    }

    private func setAside() throws {
        try FileManager.default.moveItem(at: url, to: url.appendingPathExtension("corrupt-\(Int(now().timeIntervalSince1970))"))
    }

    var hasPassword: Bool { kept != nil || isUnopened }

    func isOn(_ id: UUID) -> Bool { isUnopened || (kept.map { $0.notebooks.contains(id) || $0.subjects.contains(id) } ?? false) }

    // MARK: The password

    /// The first password, or another in place of the one there is. What is locked stays so. Where the file
    /// does not open it is asked of whoever knows the iPad's passcode: that file is set aside, and with it
    /// what was locked.
    func setPassword(_ password: String, hint: String, face: Bool) throws {
        if !openAgain() { try setAside(); isUnopened = false }
        let salt = Data((0..<16).map { _ in UInt8.random(in: .min ... .max) })
        var next = kept ?? Kept(salt: salt, rounds: rounds, hash: Data())
        (next.salt, next.rounds, next.hash) = (salt, rounds, Self.hash(password, salt: salt, rounds: rounds))
        let hint = hint.trimmingCharacters(in: .whitespacesAndNewlines)
        (next.hint, next.face, next.wrong, next.until) = (hint.isEmpty ? nil : hint, face, 0, nil)
        try write(next)
    }

    func setFace(_ face: Bool) throws {
        guard var next = try known() else { return }
        next.face = face
        try write(next)
    }

    /// No password, and nothing locked.
    func remove() throws {
        _ = try known()
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { try FileManager.default.removeItem(at: url) }
        (kept, opened) = (nil, [])
    }

    /// How long until a password is taken again. Nil: now.
    var wait: TimeInterval? {
        guard let left = kept?.until?.timeIntervalSince(now()), left > 0 else { return nil }
        // A clock that was moved does not keep anybody out for longer than the longest wait.
        return min(left, 900)
    }

    /// Whether this is the password. After some wrong ones it takes longer each time.
    func check(_ password: String) -> Bool {
        guard var next = kept, wait == nil else { return false }
        let right = Self.hash(password, salt: next.salt, rounds: next.rounds) == next.hash
        next.wrong = right ? 0 : next.wrong + 1
        next.until = next.wrong < Self.free ? nil : now().addingTimeInterval(min(30 * pow(2, Double(next.wrong - Self.free)), 900))
        if next != kept { kept = next; try? write(next) }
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
        guard var next = try known() else { return }
        next.notebooks.formUnion(notebooks)
        next.subjects.formUnion(subjects)
        try write(next)
        opened.subtract(notebooks.union(subjects))
    }

    func unlock(_ id: UUID) throws {
        guard var next = try known(), isOn(id) else { return }
        next.notebooks.remove(id)
        next.subjects.remove(id)
        try write(next)
    }

    /// A copy of a notebook that is locked by itself is locked too, and open if that one is.
    func carry(from id: UUID, to copy: UUID) {
        guard var next = kept, next.notebooks.contains(id) else { return }
        next.notebooks.insert(copy)
        do { try write(next) } catch { kept = next } // locked for this run of the app at the least
        if opened.contains(id) { opened.insert(copy) }
    }

    func open(_ ids: some Sequence<UUID>) { opened.formUnion(ids) }

    /// Everything that was opened is closed again, but for what is in use in the background.
    func closeAll(except busy: Set<UUID> = []) { opened.formIntersection(busy) }

    /// What is kept, to change it.
    private func known() throws -> Kept? {
        guard !isUnopened else { throw ListNotOpened() }
        return kept
    }

    private func write(_ next: Kept) throws {
        try JSONEncoder().encode(next).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        kept = next
    }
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
