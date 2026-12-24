import Foundation
import Observation

/// One thing the app keeps in a file of its own, read whole and written whole: the recordings of a
/// notebook, the stickers, the templates, the timetable, the locks.
///
/// The rule it keeps: there is no file only when the system says that there is none. Whatever else keeps
/// one from opening, as on an iPad that was turned on and not unlocked yet, says nothing of what is in it.
/// Taken for an empty one it would be written over by the next change, and what the student had would be
/// gone. So it stays where it is, and is tried again by itself and before every change. It is moved aside
/// (`<name>.corrupt-<time>`) only when it still does not open and there is something to write. One that
/// opens and cannot be read is moved aside at once, and one that cannot be moved is not written over.
@Observable
final class KeptFile<Value: Codable & Equatable> {
    /// What came of the file when it was last looked for.
    nonisolated enum Found {
        /// There is none.
        case none
        /// `value` is what it holds.
        case read
        /// It opened and could not be read. `value` is what could be made without it.
        case damaged
        /// It is there and did not open. `value` is empty, and that says nothing of what is in it.
        case unopened
    }

    private(set) var value: Value
    private(set) var found = Found.none
    /// Told when a file that had not opened has, by itself or for a change, and then after the change.
    @ObservationIgnored var opened: (() -> Void)?

    private let url: URL
    private let empty: Value
    private let isoDates: Bool
    private let now: () -> Date
    private let every: Duration
    private let mend: (Value) throws -> Value
    /// Something is there that `value` does not hold. It is moved aside before anything is written.
    @ObservationIgnored private var isInTheWay = false
    /// `value` holds a change that did not reach the disk. The next one writes it.
    @ObservationIgnored private var isUnwritten = false

    /// `mend` makes what was read fit what else is there, and throws when it is nothing this build knows.
    init(_ url: URL, empty: Value, isoDates: Bool = false, now: @escaping () -> Date = Date.init, every: Duration = .seconds(5),
         mend: @escaping (Value) throws -> Value = { $0 }) {
        (self.url, self.empty, self.isoDates, self.now, self.every, self.mend) = (url, empty, isoDates, now, every, mend)
        value = empty
        read()
        if found == .unopened { keepTrying() }
    }

    /// Changes it and writes it, when there is something to write. What did not open is tried again first,
    /// so `how` is given what the file holds: whatever depends on the list is looked at in there.
    /// A write that fails throws and leaves `value` as it was, or with the change in it when `keeping`.
    func change(keeping: Bool = false, _ how: (inout Value) throws -> Void) throws {
        let isLate = lookAgain()
        defer { if isLate { opened?() } }
        let before = found == .unopened && !isUnwritten ? mended : value
        var next = before
        try how(&next)
        guard next != before || isUnwritten else { return }
        do { try write(next) } catch {
            if keeping { (value, isUnwritten) = (next, true) }
            throw error
        }
        (value, found, isUnwritten) = (next, .read, false)
    }

    /// No file, and nothing kept. One that never opened is moved aside and not removed.
    func clear() throws {
        if isInTheWay { try setAside() } else {
            do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {}
        }
        (value, found, isUnwritten) = (empty, .none, false)
    }

    /// What can be made without the file.
    private var mended: Value { (try? mend(empty)) ?? empty }

    private func read() {
        let data: Data?
        do { data = try FileManager.default.data(at: url) } catch {
            guard found != .unopened else { return } // told once
            Troubles.shared.note(.listUnopened, error)
            (value, found, isInTheWay) = (empty, .unopened, true)
            return
        }
        guard let data else {
            (value, found, isInTheWay) = (mended, .none, false)
            return
        }
        let decoder = JSONDecoder()
        if isoDates { decoder.dateDecodingStrategy = .iso8601 }
        do {
            (value, found, isInTheWay) = (try mend(decoder.decode(Value.self, from: data)), .read, false)
        } catch {
            (value, found, isInTheWay) = (mended, .damaged, true)
            try? setAside() // else before anything is written
        }
    }

    /// Whether what had not opened opens now. A change that waits to be written is not read over.
    private func lookAgain() -> Bool {
        guard found == .unopened, !isUnwritten else { return false }
        read()
        return found != .unopened
    }

    private func keepTrying() {
        Task { [weak self, every] in
            while (try? await Task.sleep(for: every)) != nil, let self, self.found == .unopened {
                if self.lookAgain() { self.opened?() }
            }
        }
    }

    /// What is in the way is moved only when the new file is whole on the disk: a full one moves nothing.
    private func write(_ next: Value) throws {
        let encoder = JSONEncoder()
        if isoDates { encoder.dateEncodingStrategy = .iso8601 }
        let data = try encoder.encode(next), fm = FileManager.default
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard isInTheWay else { return try data.write(to: url, options: options) }
        let part = url.appendingPathExtension("part")
        defer { try? fm.removeItem(at: part) }
        try data.write(to: part, options: options)
        try setAside()
        try fm.moveItem(at: part, to: url)
    }

    private func setAside() throws {
        let aside = url.appendingPathExtension("corrupt-\(Int(now().timeIntervalSince1970))")
        do { try FileManager.default.moveItem(at: url, to: aside) } catch CocoaError.fileNoSuchFile {} // gone since
        isInTheWay = false
    }
}
