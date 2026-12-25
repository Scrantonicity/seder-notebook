import CoreGraphics
import Foundation
import PencilKit
import Testing
@testable import SederNotebook

/// Earlier versions of a notebook: what is kept, for how long, and what a restore leaves behind.
@MainActor
struct HistoryTests {
    let directory = tempDirectory()

    /// A notebook with ink on each of its pages.
    private func written(pages count: Int) -> (NotebookStore, UUID) {
        let store = NotebookStore(directory: directory)
        let id = store.create(title: "סטטיסטיקה").id
        for _ in 1..<count { store.addPage(to: id) }
        for (i, page) in store.notebook(id)!.livePages.enumerated() {
            #expect(store.save(testInk(at: CGPoint(x: 100, y: 100 + i * 50)), notebook: id, page: page.id))
        }
        return (store, id)
    }

    private func files(_ store: NotebookStore, _ id: UUID) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: History.files(store.folder(id)).path(percentEncoded: false))) ?? []
    }

    @Test func aVersionIsKeptOnlyWhenSomethingChanged() async throws {
        let (store, id) = written(pages: 3)
        let first = try await store.keepVersion(of: id)
        #expect(try await store.keepVersion(of: id) == first)
        #expect(await History.shared.versions(in: store.folder(id)).count == 1)

        let page = store.notebook(id)!.livePages[1].id
        #expect(store.save(testInk(at: CGPoint(x: 300, y: 300)), notebook: id, page: page))
        let second = try #require(try await store.keepVersion(of: id))
        #expect(second != first)
        // The two pages that did not change are kept once.
        #expect(files(store, id).count == 4)
    }

    @Test func anEmptyNotebookHasNoVersion() async throws {
        let store = NotebookStore(directory: directory)
        let id = store.create(title: "ריקה").id
        #expect(try await store.keepVersion(of: id) == nil)
    }

    @Test func aRestoreBringsTheVersionAndKeepsWhatWasThere() async throws {
        let (store, id) = written(pages: 2)
        let old = try #require(try await store.keepVersion(of: id))
        let before = store.notebook(id)!.livePages.map(\.id)
        let oldInk = store.drawing(notebook: id, page: before[0]).dataRepresentation()

        let newInk = testInk(at: CGPoint(x: 400, y: 700))
        #expect(store.save(newInk, notebook: id, page: before[0]))
        store.trashPages([before[1]], in: id)
        let added = try #require(store.addPage(to: id))
        #expect(store.save(testInk(at: CGPoint(x: 10, y: 10)), notebook: id, page: added))
        let present = store.notebook(id)!.livePages.map(\.id)

        try await store.putBack(old, in: id)
        let live = store.notebook(id)!.livePages
        #expect(live.count == 2)
        #expect(store.drawing(notebook: id, page: live[0].id).dataRepresentation() == oldInk)
        // What was there is a version, and its pages are in the trash as they were.
        let versions = await History.shared.versions(in: store.folder(id))
        #expect(versions.first { $0.beforeRestore == true }?.pages.map(\.id) == present)
        #expect(store.drawing(notebook: id, page: before[0]).strokes.count == newInk.strokes.count)

        store.undoTrash()
        #expect(store.notebook(id)!.livePages.map(\.id) == present)
    }

    @Test func onePageComesBackAndTheOthersStay() async throws {
        let (store, id) = written(pages: 3)
        let old = try #require(try await store.keepVersion(of: id))
        let pages = store.notebook(id)!.livePages.map(\.id)
        for page in pages { #expect(store.save(testInk(at: CGPoint(x: 500, y: 500)), notebook: id, page: page)) }

        try await store.putBack(old, page: pages[1], in: id)
        let live = store.notebook(id)!.livePages.map(\.id)
        #expect(live[0] == pages[0] && live[2] == pages[2] && live[1] != pages[1])
        store.undoTrash()
        #expect(store.notebook(id)!.livePages.map(\.id) == pages)

        // A page that was deleted for good comes back to its place.
        store.trashPages([pages[0]], in: id)
        store.deleteForever(page: pages[0], in: id)
        try await store.putBack(old, page: pages[0], in: id)
        #expect(store.notebook(id)!.livePages.count == 3)
        #expect(store.notebook(id)!.livePages[1].id == pages[1])
    }

    @Test func aVersionOpensAsANotebookOfItsOwn() async throws {
        let (store, id) = written(pages: 2)
        let old = try #require(try await store.keepVersion(of: id))
        let copy = try #require(try await store.takeOut(old, of: id))
        #expect(store.notebook(copy)?.livePages.count == 2)
        #expect(store.notebook(id)?.livePages.count == 2)
        #expect(store.isWritten(store.notebook(copy)!.livePages[0].id, in: copy))
        store.undoTrash()
        #expect(store.notebook(copy)?.deletedAt != nil)
    }

    /// A picture leaves the notebook at the next start once no page has it. A version still shows it.
    @Test func aPictureOfAVersionOutlivesThePage() async throws {
        let store = NotebookStore(directory: directory)
        let id = store.create(title: "תמונות").id
        let page = store.notebook(id)!.livePages[0].id
        let media = store.mediaFolder(id), name = String(repeating: "a", count: 64) + ".png"
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: media.appending(path: name))
        #expect(store.save([PageElement(frame: CGRect(x: 0, y: 0, width: 50, height: 50), kind: .picture(PictureBody(file: name)))], notebook: id, page: page))
        let version = try #require(try await store.keepVersion(of: id))
        #expect(store.save([] as [PageElement], notebook: id, page: page))

        let again = NotebookStore(directory: directory)
        #expect(!FileManager.default.fileExists(atPath: media.appending(path: name).path(percentEncoded: false)))
        try await again.putBack(version, in: id)
        #expect(FileManager.default.fileExists(atPath: media.appending(path: name).path(percentEncoded: false)))
        #expect(again.elements(notebook: id, page: again.notebook(id)!.livePages[0].id).first?.pictureFile == name)
    }

    #if canImport(UIKit)
    /// What a loop takes from an old page is what the lasso would have copied there, after the
    /// page itself lost it.
    @Test func aPartOfAnOldPageIsCopied() async throws {
        let store = NotebookStore(directory: directory)
        let id = store.create(title: "טיוטה").id, page = store.notebook(id)!.livePages[0].id
        try FileManager.default.createDirectory(at: store.mediaFolder(id), withIntermediateDirectories: true)
        let name = String(repeating: "a", count: 64) + ".png"
        try Data([1, 2, 3]).write(to: store.mediaFolder(id).appending(path: name))
        let low = testInk(at: CGPoint(x: 100, y: 800)), high = testInk(at: CGPoint(x: 100, y: 100))
        #expect(store.save(PKDrawing(strokes: high.strokes + low.strokes), notebook: id, page: page))
        #expect(store.save([PageElement(frame: CGRect(x: 100, y: 200, width: 80, height: 50), kind: .picture(PictureBody(file: name))),
                            PageElement(frame: CGRect(x: 100, y: 300, width: 200, height: 40), kind: .text(TextBody(string: "ממוצע"))),
                            PageElement(frame: CGRect(x: 100, y: 900, width: 200, height: 40), kind: .text(TextBody(string: "שונות")))], notebook: id, page: page))
        let version = try #require(try await store.keepVersion(of: id)), leaf = try #require(version.pages.first)
        #expect(store.save(PKDrawing(), notebook: id, page: page))

        let loop = [CGPoint(x: 50, y: 50), CGPoint(x: 500, y: 50), CGPoint(x: 500, y: 500), CGPoint(x: 50, y: 500)]
        let item = try #require(VersionPart(in: loop, of: leaf, folder: store.folder(id))?.item)
        let copied = try PropertyListDecoder().decode(LassoLayer.Copied.self, from: try #require(item[LassoLayer.Copied.type] as? Data))
        #expect(try PKDrawing(data: copied.ink).strokes.map(\.renderBounds.midY).allSatisfy { $0 < 200 })
        #expect(try PKDrawing(data: copied.ink).strokes.count == 1)
        #expect(PageElements.decode(copied.things)?.count == 2)
        #expect(copied.media == [name: Data([1, 2, 3])])
        #expect(item["public.utf8-plain-text"] as? String == "ממוצע" && item["public.png"] is Data)
        #expect(VersionPart(in: loop.map { CGPoint(x: $0.x / 100, y: $0.y) }, of: leaf, folder: store.folder(id)) == nil)
    }

    /// The picture of an old board is of the part that is written on, and a loop is drawn on the picture.
    @Test func aPartOfAnOldBoardIsWhereItIsSeen() async throws {
        let store = NotebookStore(directory: directory)
        let board = store.createBoard(title: "מפה"), page = try #require(board.pages.first)
        #expect(store.save(testInk(at: CGPoint(x: -9000, y: -4000)), notebook: board.id, page: page.id))
        let version = try #require(try await store.keepVersion(of: board.id)), leaf = try #require(version.pages.first)
        let (w, h) = (page.size.width, page.size.height)
        let middle = [CGPoint(x: 0, y: h * 0.4), CGPoint(x: w, y: h * 0.4), CGPoint(x: w, y: h * 0.6), CGPoint(x: 0, y: h * 0.6)]
        #expect(VersionPart(in: middle, of: leaf, folder: store.folder(board.id)) != nil)
        #expect(VersionPart(in: middle.map { CGPoint(x: $0.x, y: $0.y - h * 0.4) }, of: leaf, folder: store.folder(board.id)) == nil)
    }
    #endif

    @Test func oldVersionsThinOutAndGo() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func version(_ days: Double, restore: Bool = false) -> Version {
            Version(id: UUID(), date: now.addingTimeInterval(-days * 24 * 3600), title: "", pages: [], beforeRestore: restore ? true : nil)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let noon = 8.0 / 24 // the time of `now` is eight in the morning
        let today = [version(0), version(0.01), version(1)]
        let day = [version(10 + noon - 0.5), version(10 + noon - 0.4), version(10 + noon - 0.3, restore: true)]
        let old = [version(91)]
        #expect(History.past(today + day + old, now: now, calendar: calendar) == [day[1].id, old[0].id])
        // The newest stays, however old it is.
        #expect(History.past(old, now: now, calendar: calendar).isEmpty)
    }

    @Test func theOldestGoWhenTheyWeighTooMuch() async throws {
        let (store, id) = written(pages: 1)
        let history = History(weight: 1), page = store.notebook(id)!.livePages[0]
        for x in 1...3 {
            #expect(store.save(testInk(at: CGPoint(x: x * 100, y: 200)), notebook: id, page: page.id))
            try await history.keep(title: "", pages: [page], in: store.folder(id), at: Date(timeIntervalSince1970: Double(1_800_000_000 + x)))
        }
        #expect(await history.versions(in: store.folder(id)).map(\.date) == [Date(timeIntervalSince1970: 1_800_000_003)])
        #expect(files(store, id).count == 1)
    }
}
