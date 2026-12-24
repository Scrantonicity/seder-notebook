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
    var packs: [StickerPack] { list.value.packs }

    private let folder: URL
    private let list: KeptFile<Filed>

    /// The first collection, where what is made goes when nothing else is said.
    nonisolated static let mine = UUID(uuidString: "5714C6E2-0000-4000-8000-000000000001")!
    nonisolated static let mineTitle = "המדבקות שלי"
    nonisolated static let nameless = "מדבקה"
    /// How many of the last used are offered.
    nonisolated static let recentCount = 24

    private nonisolated struct Filed: Codable, Equatable {
        var packs: [StickerPack] = []
        /// The names of the packs the app came with that were laid out once: one the student deleted
        /// does not come back. Not there in a list of an earlier build.
        var given: [String]? = []
    }

    /// `directory`: where the notebooks are. The folder's name is no notebook's id, so a search
    /// for lost notebooks passes over it.
    init(directory: URL) {
        let folder = directory.appending(path: "stickers", directoryHint: .isDirectory)
        self.folder = folder
        list = KeptFile(folder.appending(path: "stickers.json"), empty: Filed(), isoDates: true,
                        mend: { StickerShelf.mended($0, in: folder) })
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
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = Sticker(id: UUID(), file: picture.name, title: name.isEmpty ? Self.nameless : name, width: width)
        try list.change { filed in
            try keep(picture)
            Self.lay([new], in: pack ?? Self.mine, of: &filed.packs)
        }
        return new
    }

    /// A collection the app came with, laid out once. `make` draws its pictures.
    func give(_ title: String, _ make: () -> [(title: String, picture: PictureFile, width: Double)]) throws {
        try list.change { filed in
            // Whether it was laid out is not known of a list that does not open: it is offered again another time.
            guard list.found != .unopened, !(filed.given ?? []).contains(title) else { return }
            var pack = StickerPack(id: UUID(), title: title, stickers: [])
            for one in make() {
                try keep(one.picture)
                pack.stickers.append(Sticker(id: UUID(), file: one.picture.name, title: one.title, width: one.width))
            }
            filed.packs.append(pack)
            filed.given = (filed.given ?? []) + [title]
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
        try list.change { filed in
            guard let to = filed.packs.firstIndex(where: { $0.id == pack }), !ids.contains(where: { $0 == other }) else { return }
            let there = filed.packs.flatMap(\.stickers), moving = ids.compactMap { id in there.first { $0.id == id } }
            Self.take(Set(ids), from: &filed.packs)
            let at = filed.packs[to].stickers.firstIndex { $0.id == other } ?? filed.packs[to].stickers.count
            filed.packs[to].stickers.insert(contentsOf: moving, at: at)
        }
    }

    func remove(_ ids: Set<UUID>) throws { try takeOut { Self.take(ids, from: &$0) } }

    @discardableResult
    func addPack(_ title: String) throws -> UUID {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = StickerPack(id: UUID(), title: title.isEmpty ? "אוסף חדש" : title, stickers: [])
        try list.change { $0.packs.append(new) }
        return new.id
    }

    func renamePack(_ id: UUID, to title: String) throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        try list.change { filed in
            for i in filed.packs.indices where filed.packs[i].id == id { filed.packs[i].title = title }
        }
    }

    /// The collection and all that is in it.
    func removePack(_ id: UUID) throws { try takeOut { $0.removeAll { $0.id == id } } }

    /// One place on (1) or back (-1) among the collections.
    func movePack(_ id: UUID, by step: Int) throws {
        try list.change { filed in
            guard let at = filed.packs.firstIndex(where: { $0.id == id }), filed.packs.indices.contains(at + step) else { return }
            filed.packs.swapAt(at, at + step)
        }
    }

    private func change(_ ids: Set<UUID>, _ how: (inout Sticker) -> Void) throws {
        try list.change { filed in
            for i in filed.packs.indices {
                for j in filed.packs[i].stickers.indices where ids.contains(filed.packs[i].stickers[j].id) { how(&filed.packs[i].stickers[j]) }
            }
        }
    }

    private static func take(_ ids: Set<UUID>, from packs: inout [StickerPack]) {
        for i in packs.indices { packs[i].stickers.removeAll { ids.contains($0.id) } }
    }

    /// Into `pack`, and when it is not there into the first collection, which is made when it has to be.
    private static func lay(_ new: [Sticker], in pack: UUID, of packs: inout [StickerPack]) {
        guard !new.isEmpty else { return }
        if let at = packs.firstIndex(where: { $0.id == pack }) ?? packs.firstIndex(where: { $0.id == mine }) {
            packs[at].stickers += new
        } else {
            packs.insert(StickerPack(id: mine, title: mineTitle, stickers: new), at: 0)
        }
    }

    // MARK: The files

    /// Before the list names it, and after the list was read: a picture that no sticker names is taken for a lost one.
    private func keep(_ picture: PictureFile) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try picture.data.write(to: folder.appending(path: picture.name), options: .atomic)
    }

    /// Takes stickers out, and the pictures of those that are gone. Two stickers of one picture share its file.
    /// A picture that no sticker names is left: it may be of a list that did not open.
    private func takeOut(_ how: (inout [StickerPack]) -> Void) throws {
        var gone: [Sticker] = []
        try list.change { filed in
            let were = filed.packs.flatMap(\.stickers)
            how(&filed.packs)
            let named = Set(filed.packs.flatMap(\.stickers).map(\.file))
            gone = were.filter { !named.contains($0.file) }
        }
        for one in gone { try? FileManager.default.removeItem(at: file(one)) }
    }

    /// The list, without stickers whose pictures are gone, and with every picture that is here and that it does
    /// not name: a list that cannot be read loses names and not stickers. A folder that does not say what is in
    /// it changes nothing.
    private static func mended(_ filed: Filed, in folder: URL) -> Filed {
        guard let names = try? FileManager.default.names(in: folder) else { return filed }
        let here = Set(names.filter { !$0.hasPrefix(".") && !$0.hasPrefix("stickers.json") })
        var filed = filed
        for i in filed.packs.indices { filed.packs[i].stickers.removeAll { !here.contains($0.file) } }
        let lost = here.subtracting(filed.packs.flatMap(\.stickers).map(\.file)).sorted()
        lay(lost.map { Sticker(id: UUID(), file: $0, title: nameless) }, in: mine, of: &filed.packs)
        return filed
    }
}
