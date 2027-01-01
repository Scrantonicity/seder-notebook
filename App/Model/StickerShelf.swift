import Foundation
import Observation

/// A sticker: a small picture kept to be put on pages, again and again.
nonisolated struct Sticker: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    /// The picture's name in the shelf's folder.
    let file: String
    var title: String
    /// How wide it lies on a page, in the page's points. Nil: as wide as a sticker is.
    var width: Double?
    var starred: Bool?
    /// When it was last put on a page.
    var used: Date?

    var isStarred: Bool { starred == true }
}

/// A collection of stickers, in the student's order.
nonisolated struct StickerPack: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    var title: String
    var stickers: [Sticker]
}

/// What of the stickers is looked at.
nonisolated enum StickerPlace: Hashable, Sendable { case all, recent, starred, pack(UUID) }

/// The stickers, beside the notebooks: a list, and a file for each picture. A page keeps a copy
/// of its own, so a sticker can be deleted and no page changes.
@Observable
final class StickerShelf {
    private(set) var packs: [StickerPack] = []

    private let folder: URL
    private var list: URL { folder.appending(path: "stickers.json") }
    /// The names of the packs the app came with that were laid out once: one the student deleted
    /// does not come back.
    private var given: [String] = []
    /// The list is there and does not open: the stickers show with no names, and nothing of them changes.
    private(set) var isUnopened = false

    /// The first collection, where what is made goes when nothing else is said.
    nonisolated static let mine = UUID(uuidString: "5714C6E2-0000-4000-8000-000000000001")!
    nonisolated static let mineTitle = "המדבקות שלי"
    nonisolated static let nameless = "מדבקה"
    /// How many of the last used are offered.
    nonisolated static let recentCount = 24

    private struct Filed: Codable { var packs: [StickerPack], given: [String]? }

    /// `directory`: where the notebooks are. The folder's name is no notebook's id, so a search
    /// for lost notebooks passes over it.
    init(directory: URL) {
        folder = directory.appending(path: "stickers", directoryHint: .isDirectory)
        read()
    }

    func file(_ sticker: Sticker) -> URL { folder.appending(path: URL(fileURLWithPath: sticker.file).lastPathComponent) }

    // MARK: Finding

    var all: [Sticker] { packs.flatMap(\.stickers).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } }
    var starred: [Sticker] { packs.flatMap(\.stickers).filter(\.isStarred) }
    var recent: [Sticker] {
        Array(packs.flatMap(\.stickers).filter { $0.used != nil }.sorted { $0.used! > $1.used! }.prefix(Self.recentCount))
    }

    func stickers(in place: StickerPlace) -> [Sticker] {
        switch place {
        case .all: all
        case .recent: recent
        case .starred: starred
        case .pack(let id): packs.first { $0.id == id }?.stickers ?? []
        }
    }

    subscript(id: UUID) -> Sticker? { packs.lazy.flatMap(\.stickers).first { $0.id == id } }

    /// Those with `query` in their name or in their collection's.
    func search(_ query: String) -> [Sticker] {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return all }
        let packed = Set(packs.filter { $0.title.localizedCaseInsensitiveContains(query) }.flatMap(\.stickers))
        return all.filter { packed.contains($0) || $0.title.localizedCaseInsensitiveContains(query) }
    }

    // MARK: Changing

    @discardableResult
    func add(_ picture: PictureFile, title: String = "", width: Double? = nil, to pack: UUID? = nil) throws -> Sticker {
        guard !isUnopened else { throw ListNotOpened() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = Sticker(id: UUID(), file: picture.name, title: name.isEmpty ? Self.nameless : name, width: width)
        try picture.data.write(to: file(new), options: .atomic) // before the list names it
        var packs = packs
        if let at = packs.firstIndex(where: { $0.id == pack ?? Self.mine }) {
            packs[at].stickers.append(new)
        } else {
            packs.insert(StickerPack(id: Self.mine, title: Self.mineTitle, stickers: [new]), at: 0)
        }
        try write(packs)
        return new
    }

    /// A collection the app came with, laid out once. `make` draws its pictures.
    func give(_ title: String, _ make: () -> [(title: String, picture: PictureFile, width: Double)]) throws {
        guard !isUnopened, !given.contains(title) else { return } // whether it was given is not known
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var pack = StickerPack(id: UUID(), title: title, stickers: [])
        for one in make() {
            let new = Sticker(id: UUID(), file: one.picture.name, title: one.title, width: one.width)
            try one.picture.data.write(to: file(new), options: .atomic)
            pack.stickers.append(new)
        }
        given.append(title)
        do { try write(packs + [pack]) } catch {
            given.removeLast()
            throw error
        }
    }

    func rename(_ id: UUID, to title: String) throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        try change([id]) { $0.title = title }
    }

    func star(_ on: Bool, _ ids: Set<UUID>) throws { try change(ids) { $0.starred = on ? true : nil } }

    func used(_ ids: Set<UUID>, at time: Date = .now) throws { try change(ids) { $0.used = time } }

    /// Into `pack`, before `other`; without one at its end. A sticker of that pack changes its
    /// place, and one of another moves over.
    func put(_ ids: [UUID], before other: UUID? = nil, in pack: UUID) throws {
        guard packs.contains(where: { $0.id == pack }), !ids.contains(where: { $0 == other }) else { return }
        let moving = ids.compactMap { self[$0] }
        var packs = without(Set(ids))
        guard let to = packs.firstIndex(where: { $0.id == pack }) else { return }
        let at = packs[to].stickers.firstIndex { $0.id == other } ?? packs[to].stickers.count
        packs[to].stickers.insert(contentsOf: moving, at: at)
        try write(packs)
    }

    func remove(_ ids: Set<UUID>) throws {
        try write(without(ids))
        sweep()
    }

    @discardableResult
    func addPack(_ title: String) throws -> UUID {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = StickerPack(id: UUID(), title: title.isEmpty ? "אוסף חדש" : title, stickers: [])
        try write(packs + [new])
        return new.id
    }

    func renamePack(_ id: UUID, to title: String) throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        try write(packs.map { pack in
            var pack = pack
            if pack.id == id { pack.title = title }
            return pack
        })
    }

    /// The collection and all that is in it.
    func removePack(_ id: UUID) throws {
        try write(packs.filter { $0.id != id })
        sweep()
    }

    /// One place on (1) or back (-1) among the collections.
    func movePack(_ id: UUID, by step: Int) throws {
        guard let at = packs.firstIndex(where: { $0.id == id }), packs.indices.contains(at + step) else { return }
        var packs = packs
        packs.swapAt(at, at + step)
        try write(packs)
    }

    // MARK: The files

    private func change(_ ids: Set<UUID>, _ how: (inout Sticker) -> Void) throws {
        var packs = packs
        for i in packs.indices {
            for j in packs[i].stickers.indices where ids.contains(packs[i].stickers[j].id) { how(&packs[i].stickers[j]) }
        }
        if packs != self.packs { try write(packs) }
    }

    private func without(_ ids: Set<UUID>) -> [StickerPack] {
        packs.map { pack in
            var pack = pack
            pack.stickers.removeAll { ids.contains($0.id) }
            return pack
        }
    }

    private func write(_ packs: [StickerPack]) throws {
        guard !isUnopened else { throw ListNotOpened() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(Filed(packs: packs, given: given)).write(to: list, options: .atomic)
        self.packs = packs
    }

    /// Pictures no sticker names any more. Two stickers of one picture share its file.
    private func sweep() {
        let named = Set(packs.flatMap(\.stickers).map(\.file))
        for file in pictures() where !named.contains(file) { try? FileManager.default.removeItem(at: folder.appending(path: file)) }
    }

    private func pictures() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []).filter { !$0.hasPrefix(".") && !$0.hasPrefix("stickers.json") }
    }

    /// Reads the list again when it did not open. False while it does not.
    func openAgain() -> Bool {
        if isUnopened { read() }
        return !isUnopened
    }

    /// The list, and after it every picture that is here and that it does not name: a list that
    /// cannot be read is set aside, and loses names and not stickers. One that does not open stays.
    private func read() {
        (packs, given) = ([], [])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let here = Set(pictures())
        let data: Data?
        do { (data, isUnopened) = (try Data.opened(at: list), false) } catch { (data, isUnopened) = (nil, true) }
        if let data {
            if let filed = try? decoder.decode(Filed.self, from: data) {
                given = filed.given ?? []
                packs = filed.packs.map { pack in
                    var pack = pack
                    pack.stickers.removeAll { !here.contains($0.file) }
                    return pack
                }
            } else {
                try? FileManager.default.moveItem(at: list, to: folder.appending(path: "stickers.json.corrupt-\(Int(Date.now.timeIntervalSince1970))"))
            }
        }
        let lost = here.subtracting(packs.flatMap(\.stickers).map(\.file)).sorted().map { Sticker(id: UUID(), file: $0, title: Self.nameless) }
        guard !lost.isEmpty else { return }
        if let at = packs.firstIndex(where: { $0.id == Self.mine }) { packs[at].stickers += lost } else {
            packs.insert(StickerPack(id: Self.mine, title: Self.mineTitle, stickers: lost), at: 0)
        }
    }
}
