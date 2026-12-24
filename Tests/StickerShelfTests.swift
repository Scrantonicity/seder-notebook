import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import SederNotebook

@MainActor
struct StickerShelfTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

    /// A square of one grey, so that each is another file.
    private func picture(_ grey: UInt8) throws -> PictureFile {
        let ctx = try #require(CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16, space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(red: CGFloat(grey) / 255, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        let data = NSMutableData()
        let to = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(to, try #require(ctx.makeImage()), nil)
        #expect(CGImageDestinationFinalize(to))
        return try PictureFile(data as Data)
    }

    @Test func stickersAreKeptFoundAndPutInOrder() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = StickerShelf(directory: folder)
        let tree = try shelf.add(picture(10), title: "עץ", width: 90)
        let bird = try shelf.add(picture(20), title: "ציפור")
        let boat = try shelf.add(picture(30), title: " ")
        #expect(boat.title == StickerShelf.nameless)
        #expect(shelf.stickers(in: .pack(StickerShelf.mine)).map(\.id) == [tree.id, bird.id, boat.id])

        try shelf.put([boat.id], before: tree.id, in: StickerShelf.mine)
        try shelf.rename(boat.id, to: "סירה")
        let trips = try shelf.addPack("טיולים")
        try shelf.put([tree.id], in: trips)
        try shelf.star(true, [bird.id])
        try shelf.used([bird.id], at: .init(timeIntervalSince1970: 1))
        try shelf.used([tree.id], at: .init(timeIntervalSince1970: 2))

        // As the next launch reads it.
        let again = StickerShelf(directory: folder)
        #expect(again.packs.map { $0.stickers.map(\.title) } == [["סירה", "ציפור"], ["עץ"]])
        #expect(again.starred.map(\.id) == [bird.id] && again.recent.map(\.id) == [tree.id, bird.id])
        #expect(again.all.map(\.title) == ["סירה", "עץ", "ציפור"])
        #expect(again.search("טיול").map(\.id) == [tree.id] && again.search("ציפ").map(\.id) == [bird.id])
        #expect(again[tree.id]?.width == 90)

        try again.remove([bird.id])
        #expect(!FileManager.default.fileExists(atPath: again.file(bird).path(percentEncoded: false)))
        #expect(FileManager.default.fileExists(atPath: again.file(tree).path(percentEncoded: false)))
        try again.removePack(trips)
        #expect(again.packs.map(\.id) == [StickerShelf.mine] && again.all.map(\.title) == ["סירה"])
    }

    @Test func aPackTheStudentDeletedDoesNotComeBack() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = StickerShelf(directory: folder)
        try shelf.give("סימנים") { [("וי", try! picture(1), 40)] }
        try shelf.give("סימנים") { [("וי", try! picture(1), 40)] }
        #expect(shelf.packs.map(\.title) == ["סימנים"])
        try shelf.removePack(try #require(shelf.packs.first?.id))
        let again = StickerShelf(directory: folder)
        try again.give("סימנים") { [("וי", try! picture(1), 40)] }
        #expect(again.packs.isEmpty)
    }

    @Test func aListThatCannotBeReadLosesNamesAndNotStickers() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try StickerShelf(directory: folder).add(picture(5), title: "עץ")
        let list = folder.appending(path: "stickers/stickers.json")
        try Data("{".utf8).write(to: list)
        let again = StickerShelf(directory: folder)
        #expect(again.all.map(\.title) == [StickerShelf.nameless])
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "stickers").path(percentEncoded: false))
        #expect(files.contains { $0.hasPrefix("stickers.json.corrupt-") })
    }

    /// A list that is there and does not open says nothing of what is in it, and is not begun anew.
    @Test func aListThatDoesNotOpenOnceLosesNothing() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let stickers = folder.appending(path: "stickers", directoryHint: .isDirectory), list = stickers.appending(path: "stickers.json")
        let tree = try picture(10)
        try FileManager.default.createDirectory(at: stickers, withIntermediateDirectories: true)
        try tree.data.write(to: stickers.appending(path: tree.name))
        try Data("""
            {"packs":[{"id":"\(UUID())","title":"טיולים","stickers":[{"id":"\(UUID())","file":"\(tree.name)","title":"עץ",
            "width":90,"starred":true,"used":"2026-12-01T08:00:00Z"}]}],"given":["סימנים"]}
            """.utf8).write(to: list)
        try doesNotOpen(list)
        let shelf = StickerShelf(directory: folder)
        try opensAgain(list)
        try shelf.give("סימנים") { [("וי", try! picture(1), 40)] } // was laid out before
        try shelf.add(picture(20), title: "ציפור")

        let next = StickerShelf(directory: folder)
        #expect(next.packs.map(\.title) == [StickerShelf.mineTitle, "טיולים"])
        #expect(next.all.map(\.title) == ["עץ", "ציפור"])
        let kept = next.search("עץ").first
        #expect(kept?.width == 90 && kept?.isStarred == true && kept?.used != nil)
    }

    /// A folder that cannot be listed says nothing of the pictures that are in it.
    @Test func aFolderThatCannotBeListedLosesNoStickerAndNoPicture() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = StickerShelf(directory: folder), stickers = folder.appending(path: "stickers", directoryHint: .isDirectory)
        let tree = try first.add(picture(10), title: "עץ"), bird = try first.add(picture(20), title: "ציפור")
        try cannotBeListed(stickers)
        let shelf = StickerShelf(directory: folder)
        try opensAgain(stickers)
        #expect(shelf.all == first.all)
        try shelf.remove([bird.id])
        #expect(StickerShelf(directory: folder).all.map(\.id) == [tree.id])

        // Nor when the list is broken as well, and something is deleted later.
        try Data("{".utf8).write(to: stickers.appending(path: "stickers.json"))
        try cannotBeListed(stickers)
        let bare = StickerShelf(directory: folder)
        try opensAgain(stickers)
        try bare.remove([bare.add(picture(30)).id])
        #expect(StickerShelf(directory: folder).all.map(\.file) == [tree.file])
    }
}
