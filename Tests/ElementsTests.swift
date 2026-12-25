import CoreGraphics
import Foundation
import ImageIO
import PencilKit
import Testing
import UniformTypeIdentifiers
@testable import SederNotebook

/// A picture of one colour, `width` by `height` pixels, as the bytes of a file of `type`.
nonisolated func testPicture(_ width: Int, _ height: Int, type: UTType = .png, red: CGFloat = 0.1, alpha: CGFloat = 1) throws -> Data {
    let info = alpha < 1 ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast
    let ctx = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info.rawValue))
    ctx.setFillColor(CGColor(red: red, green: 0.4, blue: 0.7, alpha: alpha))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, try #require(ctx.makeImage()), nil)
    try #require(CGImageDestinationFinalize(destination))
    return data as Data
}

/// The size in pixels of the picture in `data`.
nonisolated func pixelSize(_ data: Data) throws -> CGSize {
    let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    return CGSize(width: image.width, height: image.height)
}

/// Typed text and pictures on a page are kept as ink is: never lost by the app. They live in a
/// file of their own beside the ink, wait in the same line when a save fails, and go wherever
/// their page goes.
@MainActor
struct ElementsTests {
    let dir = tempDirectory()
    let fm = FileManager.default
    let start = Date(timeIntervalSince1970: 1_796_000_000)

    private func folder(_ notebook: UUID) -> URL { dir.appending(path: notebook.uuidString, directoryHint: .isDirectory) }
    private func names(_ notebook: UUID, _ sub: String = "") -> [String] {
        ((try? fm.contentsOfDirectory(atPath: folder(notebook).appending(path: sub).path(percentEncoded: false))) ?? []).sorted()
    }
    private func file(_ notebook: UUID, _ page: UUID, _ part: PageFiles.Part = .elements) -> URL {
        PageFiles(folder: folder(notebook), page: page).url(part)
    }
    private func lock(_ url: URL) throws { try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: url.path(percentEncoded: false)) }
    private func unlock(_ url: URL) { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path(percentEncoded: false)) }
    private func isFailed(_ state: SaveState) -> Bool { if case .failed = state { true } else { false } }

    private func text(_ string: String = "משפט הגבול המרכזי", at y: CGFloat = 120, z: Int = 0) -> PageElement {
        PageElement(frame: CGRect(x: 80, y: y, width: 400, height: 60), kind: .text(TextBody(string: string)), z: z)
    }
    private func picture(_ file: String, z: Int = 0) -> PageElement {
        PageElement(frame: CGRect(x: 100, y: 300, width: 460.8, height: 230.4), kind: .picture(PictureBody(file: file)), z: z)
    }

    // MARK: The file

    /// The file exactly as this build writes it. A later build must still read this text.
    static let fileV1 = """
    {
      "elements" : [
        {
          "frame" : [
            [
              80,
              120
            ],
            [
              400,
              60
            ]
          ],
          "id" : "0B8D4F7C-3D5E-4C0B-9E44-0F5A7A1C2D01",
          "text" : {
            "colour" : [
              0,
              0,
              0,
              1
            ],
            "rightToLeft" : true,
            "size" : 22,
            "string" : "משפט הגבול המרכזי: n ≥ 30"
          },
          "z" : 0
        },
        {
          "frame" : [
            [
              100,
              300
            ],
            [
              460.8,
              230.4
            ]
          ],
          "id" : "0B8D4F7C-3D5E-4C0B-9E44-0F5A7A1C2D02",
          "picture" : {
            "file" : "ab12.png"
          },
          "z" : 1
        }
      ],
      "version" : 1
    }
    """

    @Test func theFileIsReadAndWrittenInItsOneShape() throws {
        let elements = try #require(PageElements.decode(Data(Self.fileV1.utf8)))
        #expect(elements == [
            PageElement(id: try #require(UUID(uuidString: "0B8D4F7C-3D5E-4C0B-9E44-0F5A7A1C2D01")),
                        frame: CGRect(x: 80, y: 120, width: 400, height: 60),
                        kind: .text(TextBody(string: "משפט הגבול המרכזי: n ≥ 30", size: 22, colour: [0, 0, 0, 1], rightToLeft: true)), z: 0),
            PageElement(id: try #require(UUID(uuidString: "0B8D4F7C-3D5E-4C0B-9E44-0F5A7A1C2D02")),
                        frame: CGRect(x: 100, y: 300, width: 460.8, height: 230.4), kind: .picture(PictureBody(file: "ab12.png")), z: 1),
        ])
        #expect(String(decoding: try PageElements.encode(elements), as: UTF8.self) == Self.fileV1)
        #expect(Set(elements).count == 2) // hashed by hand, since a rectangle is not

        // Not this build's to read: another version, no JSON.
        #expect(PageElements.decode(Data(Self.fileV1.replacingOccurrences(of: "\"version\" : 1", with: "\"version\" : 2").utf8)) == nil)
        #expect(PageElements.decode(Data(count: 4096)) == nil)
        #expect(PageElements.decode(Data()) == nil)
    }

    /// An element of a kind this build does not know, on a page with others: the others are read,
    /// and it is written back word for word, wherever they were moved to.
    @Test func anElementOfAKindOfALaterBuildIsKeptAsItIs() throws {
        let file = Self.fileV1.replacingOccurrences(of: "\"picture\"", with: "\"sound\"")
        var elements = try #require(PageElements.decode(Data(file.utf8)))
        try #require(elements.count == 2 && elements[0].text != nil)
        guard case .unknown = elements[1].kind else { Issue.record("read as \(elements[1].kind)"); return }
        #expect(!elements[1].isKnown)
        #expect(ElementGeometry.element(at: CGPoint(x: 200, y: 400), in: elements) == nil) // no tap takes it
        #expect(String(decoding: try PageElements.encode(elements), as: UTF8.self) == file)
        elements[0].frame.origin.x += 40
        let after = try #require(PageElements.decode(try PageElements.encode(elements)))
        #expect(after[1] == elements[1] && after[0].frame.minX == 120)
    }

    @Test func aTextStartsAtTheSideOfItsFirstLetter() {
        #expect(TextBody(string: "שלום world").rightToLeft)
        #expect(!TextBody(string: "Hello עולם").rightToLeft)
        #expect(TextBody.startsRightToLeft("12.5% מהמדגם") == true) // digits and signs have no side
        #expect(TextBody.startsRightToLeft("(2) variance") == false)
        #expect(TextBody.startsRightToLeft("مرحبا") == true)
        #expect(TextBody.startsRightToLeft("123 + 4") == nil)
        #expect(TextBody(string: "").rightToLeft) // an empty box in this app starts at the right
        #expect(!TextBody(string: "שלום", rightToLeft: false).rightToLeft) // the student's choice stands
    }

    // MARK: The store

    @Test func textAndPicturesSurviveARelaunch() throws {
        var clock = start
        let store = NotebookStore(directory: dir, now: { clock })
        let notebook = store.create(title: "סטטיסטיקה א")
        let page = notebook.pages[0].id
        #expect(store.elements(notebook: notebook.id, page: page).isEmpty) // no file is no elements
        #expect(store.lastError == nil)
        #expect(names(notebook.id).isEmpty)
        store.save(testInk(), notebook: notebook.id, page: page)
        let ink = try Data(contentsOf: file(notebook.id, page, .ink))

        clock += 60
        let elements = [text(), picture(try store.addPicture(testPicture(40, 20), notebook: notebook.id), z: 1)]
        #expect(store.save(elements, notebook: notebook.id, page: page))
        #expect(store.elements(notebook: notebook.id, page: page) == elements)
        #expect(store.saveState == .saved(clock))
        #expect(store.lastError == nil)
        // A new file beside the ink; the ink's own file is as it was.
        #expect(names(notebook.id) == ["\(page.uuidString).drawing", "\(page.uuidString).elements.json", "media"])
        #expect(try Data(contentsOf: file(notebook.id, page, .ink)) == ink)
        // The page looks different: a new revision for its small picture, and one for its background.
        let record = try #require(store.notebook(notebook.id))
        #expect(record.pages[0].revision == 2)
        #expect(record.pages[0].elementsRevision == 1)
        #expect(record.modified == clock)

        let reopened = NotebookStore(directory: dir, now: { clock })
        #expect(reopened.lastError == nil)
        #expect(reopened.notebooks == store.notebooks)
        #expect(reopened.elements(notebook: notebook.id, page: page) == elements)
        #expect(reopened.drawing(notebook: notebook.id, page: page).strokes.count == 1)

        // Taking every element off the page is a save like any other.
        #expect(reopened.save([], notebook: notebook.id, page: page))
        #expect(NotebookStore(directory: dir).elements(notebook: notebook.id, page: page).isEmpty)
        #expect(reopened.notebook(notebook.id)?.pages[0].elementsRevision == 2)
    }

    @Test func aSaveOfInkLeavesTheElementsRevisionAlone() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        store.save(testInk(), notebook: notebook.id, page: notebook.pages[0].id)
        #expect(store.notebook(notebook.id)?.pages[0].elementsRevision == nil)
        // And a page that never had an element is written to the index as build 0.2.0 wrote it.
        let index = String(decoding: try Data(contentsOf: dir.appending(path: "notebooks.json")), as: UTF8.self)
        #expect(!index.contains("elementsRevision"))
    }

    @Test func anUnreadableElementsFileIsSetAsideBeforeAnythingIsWrittenInItsPlace() throws {
        // What a bad shutdown can leave, and what a later build may write.
        let later = Self.fileV1.replacingOccurrences(of: "\"version\" : 1", with: "\"version\" : 7")
        for damaged in [Data(count: 4096), Data(later.utf8)] {
            let dir = tempDirectory()
            let store = NotebookStore(directory: dir)
            let notebook = store.create(title: "סטטיסטיקה א")
            let page = notebook.pages[0].id
            store.save([text()], notebook: notebook.id, page: page)
            store.save(testInk(), notebook: notebook.id, page: page)
            let url = PageFiles(folder: dir.appending(path: notebook.id.uuidString), page: page).url(.elements)
            try damaged.write(to: url)
            func names() throws -> [String] { try fm.contentsOfDirectory(atPath: url.deletingLastPathComponent().path(percentEncoded: false)) }

            // A relaunch: the page shows no elements, the student is told, and the file has not moved.
            let reopened = NotebookStore(directory: dir)
            #expect(reopened.elements(notebook: notebook.id, page: page).isEmpty)
            #expect(reopened.lastError != nil)
            #expect(try Data(contentsOf: url) == damaged)
            // Writing ink on that page leaves it alone too.
            #expect(reopened.save(testInk(), notebook: notebook.id, page: page))
            #expect(try Data(contentsOf: url) == damaged)
            #expect(try !names().contains { $0.contains(".corrupt-") })

            // The student types on that page. What was there is kept beside the new file.
            #expect(reopened.save([text("חדש")], notebook: notebook.id, page: page))
            let aside = try #require(try names().first { $0.hasPrefix("\(page.uuidString).elements.json.corrupt-") })
            #expect(try Data(contentsOf: url.deletingLastPathComponent().appending(path: aside)) == damaged)
            #expect(NotebookStore(directory: dir).elements(notebook: notebook.id, page: page).count == 1)
            // Once only.
            let count = try names().count
            #expect(reopened.save([text("חדש יותר")], notebook: notebook.id, page: page))
            #expect(try names().count == count)
        }
    }

    @Test func aSaveChecksAnElementsFileItHasNotReadBeforeWritingOverIt() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let page = notebook.pages[0].id
        try fm.createDirectory(at: folder(notebook.id), withIntermediateDirectories: true)
        let damaged = Data("{\"version\": 1, \"elements\": [{\"id\"".utf8) // cut off in the middle
        try damaged.write(to: file(notebook.id, page))

        #expect(store.save([text()], notebook: notebook.id, page: page))
        let aside = try #require(names(notebook.id).first { $0.contains(".elements.json.corrupt-") })
        #expect(try Data(contentsOf: folder(notebook.id).appending(path: aside)) == damaged)
        #expect(store.elements(notebook: notebook.id, page: page).count == 1)
    }

    /// What a later build wrote on a page is not this build's to read, and never its to write
    /// over. The first write on that page keeps it whole beside the new file, also when the
    /// page was never opened here, and also when that write had to wait.
    @Test func anElementsFileOfALaterVersionIsSetAsideWholeAtTheFirstWrite() throws {
        let later = Data(Self.fileV1.replacingOccurrences(of: "\"version\" : 1", with: "\"version\" : 2").utf8)
        let store = NotebookStore(directory: dir, now: { start })
        let notebook = store.create(title: "סטטיסטיקה א")
        let page = notebook.pages[0].id
        try fm.createDirectory(at: folder(notebook.id), withIntermediateDirectories: true)
        try later.write(to: file(notebook.id, page))
        let aside = "\(page.uuidString).elements.json.corrupt-\(Int(start.timeIntervalSince1970))"

        // Not read first, and not written at once: while it waits, the later build's file is as it was.
        try lock(folder(notebook.id))
        defer { unlock(folder(notebook.id)) }
        #expect(!store.save([text()], notebook: notebook.id, page: page))
        #expect(try Data(contentsOf: file(notebook.id, page)) == later)
        #expect(names(notebook.id) == ["\(page.uuidString).elements.json"])

        unlock(folder(notebook.id))
        store.retryFailedSaves()
        #expect(!store.hasUnsaved(in: notebook.id))
        #expect(names(notebook.id) == ["\(page.uuidString).elements.json", aside])
        #expect(try Data(contentsOf: folder(notebook.id).appending(path: aside)) == later)
        #expect(NotebookStore(directory: dir).elements(notebook: notebook.id, page: page).count == 1)
        // Ink on that page never touched it, before or after.
        #expect(store.save(testInk(), notebook: notebook.id, page: page))
        #expect(try Data(contentsOf: folder(notebook.id).appending(path: aside)) == later)
    }

    // MARK: Elements that did not reach disk

    @Test func elementsThatFailedToSaveWaitInTheSameLineAsInk() throws {
        var clock = start
        let store = NotebookStore(directory: dir, now: { clock })
        let notebook = store.create(title: "סטטיסטיקה א")
        let first = notebook.pages[0].id
        let second = try #require(store.addPage(to: notebook.id))
        let other = store.create(title: "מאקרו")
        store.save([text("ישן")], notebook: notebook.id, page: first)
        let written = clock

        try lock(folder(notebook.id))
        defer { unlock(folder(notebook.id)) }
        clock += 60
        let typed = [text("ישן"), text("חדש", at: 300, z: 1)]
        #expect(!store.save(typed, notebook: notebook.id, page: first))
        #expect(isFailed(store.saveState))
        #expect(store.saveState.label == "לא נשמר · ננסה שוב")
        #expect(store.lastSaved == written)
        #expect(store.hasUnsaved(in: notebook.id))
        // The store holds them: whoever opens the page gets what the student typed, not the older file.
        #expect(store.elements(notebook: notebook.id, page: first) == typed)
        #expect(NotebookStore(directory: dir).elements(notebook: notebook.id, page: first).count == 1)
        // The page shows them, so a picture of its background from before is old; nothing is on disk yet.
        #expect(store.notebook(notebook.id)?.pages[0].elementsRevision == 2)
        #expect(store.notebook(notebook.id)?.pages[0].revision == 1)
        #expect(NotebookStore(directory: dir).notebook(notebook.id)?.pages[0].elementsRevision == 1)

        // Ink of the same notebook, saved after, waits behind them: one line, in order.
        #expect(!store.save(testInk(), notebook: notebook.id, page: second))
        #expect(store.drawing(notebook: notebook.id, page: second).strokes.count == 1)
        // Two saves of one file in a row are one; the ink of that page is another file.
        #expect(!store.save(testInk(), notebook: notebook.id, page: first))
        #expect(!store.save(typed + [text("שלישי", at: 500, z: 2)], notebook: notebook.id, page: first))
        #expect(store.elements(notebook: notebook.id, page: first).count == 3)
        // Another notebook is not held up, and its save does not hide what still waits.
        #expect(store.save([text()], notebook: other.id, page: other.pages[0].id))
        #expect(isFailed(store.saveState))
        store.inkChanged()
        store.inkSettled()
        #expect(isFailed(store.saveState))

        unlock(folder(notebook.id))
        clock += 60
        store.retryFailedSaves()
        #expect(store.saveState == .saved(clock))
        #expect(!store.hasUnsaved(in: notebook.id))
        let fresh = NotebookStore(directory: dir)
        #expect(fresh.elements(notebook: notebook.id, page: first).count == 3)
        #expect(fresh.drawing(notebook: notebook.id, page: first).strokes.count == 1)
        #expect(fresh.drawing(notebook: notebook.id, page: second).strokes.count == 1)
    }

    @Test func savingElementsDoesNotSayThatInkStillOnTheCanvasIsSaved() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        store.inkChanged() // a stroke the canvas has not handed over yet
        #expect(store.save([text()], notebook: notebook.id, page: notebook.pages[0].id))
        #expect(store.saveState == .saving)
        store.inkSettled()
        #expect(store.saveState == .saved(store.lastSaved))
    }

    // MARK: A list that cannot be kept

    /// A screen can hand over a number that is no number (a size divided by a width of zero) or
    /// a picture that has no name yet. Such a list can never be written, so it must not wait.
    @Test func aListThatCannotBeStoredIsRefusedAndHoldsNothingBack() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let first = notebook.pages[0].id
        let second = try #require(store.addPage(to: notebook.id))
        let kept = [text()]
        #expect(store.save(kept, notebook: notebook.id, page: first))
        let name = try store.addPicture(testPicture(40, 20), notebook: notebook.id)
        let before = try #require(store.notebook(notebook.id)).pages[0]

        var lists: [[PageElement]] = [CGFloat.nan, .infinity, -.infinity].map { bad in
            [PageElement(frame: CGRect(x: 0, y: 0, width: bad, height: 10), kind: .text(TextBody(string: "א")))]
        }
        lists.append([PageElement(frame: CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10), kind: .picture(PictureBody(file: name)))])
        lists.append([PageElement(frame: CGRect(x: 0, y: 0, width: 10, height: 10), kind: .text(TextBody(string: "א", size: .nan)))])
        lists.append([PageElement(frame: CGRect(x: 0, y: 0, width: 10, height: 10), kind: .text(TextBody(string: "א", colour: [0, .infinity, 0, 1])))])
        // A picture is named by a file in the notebook's `media`, and by nothing else.
        lists += ["", ".", "..", "/", "a/..", "../\(name)", "media/\(name)"].map { [picture($0)] }

        for (i, list) in lists.enumerated() {
            store.lastError = nil
            #expect(!store.save(kept + list, notebook: notebook.id, page: first), "list \(i)")
            // The student is told, in words that promise no other try: there will be none.
            #expect(isFailed(store.saveState), "list \(i)")
            #expect(store.saveState.label == "השינוי לא נשמר")
            #expect(store.lastError != nil, "list \(i)")
            // Nothing waits, and the page is what it was.
            #expect(!store.hasUnsaved(in: notebook.id), "list \(i)")
            #expect(store.elements(notebook: notebook.id, page: first) == kept)
            #expect(store.notebook(notebook.id)?.pages[0] == before)
            // Ink of that notebook, saved after, goes to disk as on any day.
            var ink = PKDrawing()
            for stroke in 0...i { ink.append(testInk(at: CGPoint(x: 100, y: 100 + 20 * CGFloat(stroke)))) }
            #expect(store.save(ink, notebook: notebook.id, page: second), "list \(i)")
            #expect(!isFailed(store.saveState), "list \(i)")
            #expect(NotebookStore(directory: dir).drawing(notebook: notebook.id, page: second).strokes.count == i + 1, "list \(i)")
        }
        // So do the text and pictures that can be kept, and the notebook can be copied.
        #expect(store.save(kept + [picture(name, z: 1)], notebook: notebook.id, page: first))
        #expect(NotebookStore(directory: dir).elements(notebook: notebook.id, page: first).count == 2)
        #expect(store.duplicateNotebook(notebook.id) != nil)
    }

    /// A file of elements that this build did not write (another build, a hand) can name a
    /// picture by anything. Deleting its page removes nothing for such a name: not the folder
    /// of pictures, not the notebook's folder, not a file elsewhere.
    @Test func deletingAPageNeverRemovesWhatIsNotAPictureOfItsNotebook() throws {
        let store = NotebookStore(directory: dir)
        let (id, pages, shared, own) = try threePages(store)
        let outside = dir.appending(path: "outside.png")
        try testPicture(40, 20).write(to: outside)
        let named = ["", ".", "..", "/", "a/..", "../../outside.png", "../\(pages[0].uuidString).drawing"]
        try PageElements.encode(named.map { picture($0) }).write(to: file(id, pages[2]))
        let root = dir.path(percentEncoded: false)
        let files = try fm.subpathsOfDirectory(atPath: root).filter { !$0.contains(pages[2].uuidString) && $0 != "notebooks.json" }.sorted()

        let reopened = NotebookStore(directory: dir)
        reopened.trashPages([pages[2]], in: id)
        reopened.deleteForever(page: pages[2], in: id)
        #expect(reopened.lastError == nil)
        #expect(reopened.notebook(id)?.pages.map(\.id) == [pages[0], pages[1]])
        #expect(try fm.subpathsOfDirectory(atPath: root).filter { $0 != "notebooks.json" }.sorted() == files)
        #expect(names(id, "media") == [shared, own].sorted())
        #expect(reopened.drawing(notebook: id, page: pages[0]).strokes.count == 1)
        // And once more from a fresh start, where the trash is looked through again.
        #expect(NotebookStore(directory: dir).lastError == nil)
        #expect(try fm.subpathsOfDirectory(atPath: root).filter { $0 != "notebooks.json" }.sorted() == files)
    }

    // MARK: Pictures

    @Test func aPictureIsKeptOnceUnderTheHashOfItsBytes() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let png = try testPicture(40, 20)
        let name = try store.addPicture(png, notebook: notebook.id)
        #expect(name.count == 64 + 4 && name.hasSuffix(".png"))
        #expect(name.dropLast(4).allSatisfy { $0.isHexDigit && !$0.isUppercase })
        #expect(names(notebook.id) == ["media"]) // nothing of a page: pictures are the notebook's
        #expect(try Data(contentsOf: store.mediaURL(notebook: notebook.id, file: name)) == png) // small enough: as it came

        // The same picture again, on any page, is the same file.
        #expect(try store.addPicture(png, notebook: notebook.id) == name)
        let jpeg = try store.addPicture(testPicture(40, 20, type: .jpeg), notebook: notebook.id)
        #expect(jpeg.hasSuffix(".jpeg") || jpeg.hasSuffix(".jpg"))
        #expect(names(notebook.id, "media") == [name, jpeg].sorted())
        #expect(store.lastError == nil)
        // A name that points out of the folder is taken by its last part only.
        #expect(store.mediaURL(notebook: notebook.id, file: "../../\(name)") == store.mediaURL(notebook: notebook.id, file: name))

        #expect(throws: PictureError.self) { try store.addPicture(Data("not a picture".utf8), notebook: notebook.id) }
        #expect(throws: (any Error).self) { try store.addPicture(png, notebook: UUID()) } // no such notebook
        #expect(names(notebook.id, "media").count == 2)
    }

    @Test func aLargePictureIsMadeSmallerOnTheWayIn() throws {
        let wide = try PictureFile(testPicture(3000, 1500, type: .jpeg))
        #expect(wide.size == CGSize(width: 2400, height: 1200))
        #expect(try pixelSize(wide.data) == CGSize(width: 2400, height: 1200))
        #expect(wide.name.hasSuffix(".jpg"))
        let tall = try PictureFile(testPicture(1000, 4000))
        #expect(try pixelSize(tall.data) == CGSize(width: 600, height: 2400))
        // One that can be seen through stays so.
        let clear = try PictureFile(testPicture(2600, 1300, alpha: 0.5))
        #expect(clear.name.hasSuffix(".png"))
        #expect(try pixelSize(clear.data) == CGSize(width: 2400, height: 1200))
        // At the limit and under it nothing is touched.
        let exact = try testPicture(2400, 100)
        #expect(try PictureFile(exact).data == exact)
        #expect(try PictureFile(exact).size == CGSize(width: 2400, height: 100))
        // The name is of the bytes as they came, so the same large picture is found again.
        #expect(try PictureFile(testPicture(3000, 1500, type: .jpeg)).name == wide.name)

        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        let name = try store.addPicture(testPicture(3000, 1500, type: .jpeg), notebook: notebook.id)
        #expect(try pixelSize(Data(contentsOf: store.mediaURL(notebook: notebook.id, file: name))) == CGSize(width: 2400, height: 1200))
        #expect(try store.addPicture(testPicture(3000, 1500, type: .jpeg), notebook: notebook.id) == name)
        #expect(names(notebook.id, "media") == [name])
    }

    @Test func aPictureThatCannotBeWrittenIsNotAddedAndTheStudentSeesIt() throws {
        let store = NotebookStore(directory: dir)
        let notebook = store.create(title: "סטטיסטיקה א")
        try fm.createDirectory(at: store.mediaFolder(notebook.id), withIntermediateDirectories: true)
        try lock(store.mediaFolder(notebook.id))
        defer { unlock(store.mediaFolder(notebook.id)) }

        #expect(throws: (any Error).self) { try store.addPicture(testPicture(40, 20), notebook: notebook.id) }
        #expect(isFailed(store.saveState))
        #expect(store.lastError?.hasPrefix("התמונה לא נוספה") == true)
        #expect(names(notebook.id, "media").isEmpty)
        // It is not tried again, and the words in the bar do not say that it will be.
        #expect(store.saveState.label == "התמונה לא נוספה")
        #expect(store.saveState.label == "התמונה לא נוספה")
        #expect(!store.hasUnsaved(in: notebook.id))
        // Whatever kept it out: the same words when there was no room for it, and the reason ends as the
        // screen knows it, for its key that leads to the settings.
        let noRoom = SaveState.failed(NotebookStore.pictureNotAdded(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))))
        #expect(noRoom.label == "התמונה לא נוספה")
        #expect(noRoom == .failed("התמונה לא נוספה. אין מספיק מקום פנוי באייפד."))
        // A page that did not reach disk is tried again, and says so.
        #expect(SaveState.failed(NotebookStore.noSpace).label == "לא נשמר · ננסה שוב")
        #expect(SaveState.failed("השמירה לא הצליחה.").label == "לא נשמר · ננסה שוב")

        // Once it can be written it is added, and the next save that goes through clears the line.
        unlock(store.mediaFolder(notebook.id))
        let name = try store.addPicture(testPicture(40, 20), notebook: notebook.id)
        #expect(store.save([picture(name)], notebook: notebook.id, page: notebook.pages[0].id))
        #expect(!isFailed(store.saveState))
    }

    @Test func aPictureLandsAtSixTenthsOfThePagesWidthAndOnThePage() {
        let page = CGSize(width: 768, height: 1086)
        let centre = CGPoint(x: 384, y: 500)
        let landed = PageElement.landing(pictureOf: CGSize(width: 2400, height: 1200), centre: centre, page: page)
        #expect(abs(landed.width - 460.8) < 0.001 && abs(landed.height - 230.4) < 0.001)
        #expect(abs(landed.midX - 384) < 0.001 && abs(landed.midY - 500) < 0.001)
        // Near an edge it is moved in, not cut.
        let corner = PageElement.landing(pictureOf: CGSize(width: 100, height: 100), centre: CGPoint(x: 760, y: 5), page: page)
        #expect(corner.maxX == 768 && corner.minY == 0 && corner.width == corner.height)
        // On a page as low as a slide, a tall picture takes the page's height.
        let low = PageElement.landing(pictureOf: CGSize(width: 600, height: 2400), centre: centre, page: CGSize(width: 768, height: 432))
        #expect(low == CGRect(x: 330, y: 0, width: 108, height: 432))
        #expect(PageElement.landing(pictureOf: .zero, centre: centre, page: page) == .zero)
    }

    // MARK: Wherever the page goes

    /// A notebook of three pages: the first with ink, a text and a picture, the second with the
    /// same picture and another, the third bare.
    private func threePages(_ store: NotebookStore) throws -> (notebook: UUID, pages: [UUID], shared: String, own: String) {
        let notebook = store.create(title: "סטטיסטיקה א")
        let pages = [notebook.pages[0].id] + (1...2).compactMap { _ in store.addPage(to: notebook.id) }
        let shared = try store.addPicture(testPicture(40, 20), notebook: notebook.id)
        let own = try store.addPicture(testPicture(40, 20, red: 0.9), notebook: notebook.id)
        store.save(testInk(), notebook: notebook.id, page: pages[0])
        store.save([text(), picture(shared, z: 1)], notebook: notebook.id, page: pages[0])
        store.save([picture(shared), picture(own, z: 1)], notebook: notebook.id, page: pages[1])
        return (notebook.id, pages, shared, own)
    }

    @Test func aCopyOfAPageHasItsTextAndPictures() throws {
        let store = NotebookStore(directory: dir)
        let (id, pages, shared, _) = try threePages(store)
        store.duplicatePages([pages[0], pages[2]], in: id)
        #expect(store.lastError == nil)
        let after = try #require(store.notebook(id)).pages.map(\.id)
        #expect(after.count == 5)
        let (copy, bare) = (after[1], after[4])
        #expect(store.elements(notebook: id, page: copy) == store.elements(notebook: id, page: pages[0]))
        #expect(store.elements(notebook: id, page: copy).compactMap(\.pictureFile) == [shared])
        #expect(store.drawing(notebook: id, page: copy).strokes.count == 1)
        #expect(store.elements(notebook: id, page: bare).isEmpty)
        #expect(!fm.fileExists(atPath: file(id, bare).path(percentEncoded: false)))

        // The copy has its own file: changing it leaves the original as it was.
        store.save([], notebook: id, page: copy)
        #expect(store.elements(notebook: id, page: pages[0]).count == 2)
        #expect(NotebookStore(directory: dir).elements(notebook: id, page: pages[0]).count == 2)
    }

    @Test func thePagesElementsStayThroughTheTrashAndGoWhenItIsDeletedForGood() throws {
        var clock = start
        let store = NotebookStore(directory: dir, now: { clock })
        let (id, pages, shared, own) = try threePages(store)
        func media() -> [String] { names(id, "media") }

        store.trashPages([pages[0]], in: id)
        #expect(fm.fileExists(atPath: file(id, pages[0]).path(percentEncoded: false)))
        let reopened = NotebookStore(directory: dir, now: { clock })
        #expect(reopened.elements(notebook: id, page: pages[0]).count == 2)
        reopened.restorePage(pages[0], in: id)
        #expect(reopened.elements(notebook: id, page: pages[0]).count == 2)
        #expect(media() == [shared, own].sorted())

        // Deleted for good: its files go. A picture another page still shows stays.
        reopened.trashPages([pages[0]], in: id)
        reopened.deleteForever(page: pages[0], in: id)
        #expect(reopened.lastError == nil)
        #expect(names(id).filter { $0.hasPrefix(pages[0].uuidString) }.isEmpty)
        #expect(media() == [shared, own].sorted())
        #expect(reopened.elements(notebook: id, page: pages[1]).count == 2)

        // A page in the trash still shows its pictures: they wait for it there.
        reopened.trashPages([pages[1]], in: id)
        reopened.trashPages([pages[2]], in: id)
        reopened.deleteForever(page: pages[2], in: id)
        #expect(media() == [shared, own].sorted())
        // After 30 days the page is purged, and the pictures only it showed go with it.
        clock += 31 * 24 * 3600
        let later = NotebookStore(directory: dir, now: { clock })
        #expect(later.notebook(id)?.pages.isEmpty == true)
        #expect(media().isEmpty)
        #expect(later.lastError == nil)
    }

    @Test func aPictureStaysWhileItIsNotKnownWhoShowsIt() throws {
        let store = NotebookStore(directory: dir)
        let (id, pages, shared, own) = try threePages(store)
        // The second page's elements cannot be read: it may show any picture.
        try Data(count: 4096).write(to: file(id, pages[1]))
        let reopened = NotebookStore(directory: dir)
        reopened.trashPages([pages[0]], in: id)
        reopened.deleteForever(page: pages[0], in: id)
        #expect(names(id, "media") == [shared, own].sorted())
        #expect(reopened.lastError == nil) // and deleting one page says nothing about another

        // A picture taken off a page is not removed either: an undo can put it back.
        let third = try store.addPicture(testPicture(40, 20, red: 0.5), notebook: id)
        reopened.save([picture(third)], notebook: id, page: pages[2])
        reopened.save([], notebook: id, page: pages[2])
        #expect(names(id, "media").contains(third))
    }

    @Test func aPageWithElementsThatStillWaitTakesItsPicturesWithIt() throws {
        let store = NotebookStore(directory: dir)
        let (id, pages, _, _) = try threePages(store)
        let waiting = try store.addPicture(testPicture(40, 20, red: 0.5), notebook: id)
        try lock(folder(id))
        #expect(!store.save([picture(waiting)], notebook: id, page: pages[2]))
        unlock(folder(id))
        // Deleted for good before the save went through: what waited goes with the page. The
        // picture it was to show stays while the app runs, and goes at the next start.
        store.trashPages([pages[2]], in: id)
        store.deleteForever(page: pages[2], in: id)
        #expect(!store.hasUnsaved(in: id))
        #expect(names(id, "media").contains(waiting))
        #expect(NotebookStore(directory: dir).lastError == nil)
        #expect(!names(id, "media").contains(waiting))
        #expect(names(id, "media").count == 2)
    }

    /// The same picture on two pages is one file. Taken off one page it can come back there with
    /// an undo, which the store cannot see coming: the file must outlive the other page too.
    @Test func aPictureOutlivesThePagesThatShowedItUntilTheNextStart() throws {
        let store = NotebookStore(directory: dir)
        let (id, pages, shared, own) = try threePages(store)
        let before = store.elements(notebook: id, page: pages[0])
        #expect(store.save([text()], notebook: id, page: pages[0])) // the picture is taken off the first page
        store.trashPages([pages[1]], in: id) // the only page that still shows it
        store.emptyTrash()
        #expect(store.lastError == nil)
        #expect(store.notebook(id)?.pages.map(\.id) == [pages[0], pages[2]])
        #expect(names(id, "media") == [shared, own].sorted())

        // Undo on the first page: the picture is back, with its file.
        #expect(store.save(before, notebook: id, page: pages[0]))
        #expect(store.elements(notebook: id, page: pages[0]).compactMap(\.pictureFile) == [shared])
        #expect(names(id, "media").contains(shared))

        // At the next start no undo is left. The picture a page names stays; the other goes.
        let next = NotebookStore(directory: dir)
        #expect(next.lastError == nil)
        #expect(names(id, "media") == [shared])
        #expect(next.elements(notebook: id, page: pages[0]) == before)
    }

    @Test func aStartRemovesOnlyPicturesThatNoPageCanBeNaming() throws {
        let store = NotebookStore(directory: dir)
        let (id, pages, shared, own) = try threePages(store)
        store.trashPages([pages[1]], in: id) // a page in the trash still names its pictures
        // What else a notebook's folder holds, none of which names a picture.
        for sub in ["thumbs", "sources"] { try fm.createDirectory(at: folder(id).appending(path: sub), withIntermediateDirectories: true) }
        try Data("{}".utf8).write(to: folder(id).appending(path: "import.json"))
        try Data(count: 4096).write(to: folder(id).appending(path: "\(pages[2].uuidString).drawing.corrupt-1796000000"))
        func spare() throws -> String { try store.addPicture(testPicture(40, 20, red: 0.5), notebook: id) } // on no page
        func start() -> [String] {
            #expect(NotebookStore(directory: dir).lastError == nil)
            return names(id, "media")
        }
        let whole = try fm.subpathsOfDirectory(atPath: dir.path(percentEncoded: false)).sorted()

        let name = try spare()
        #expect(start() == [shared, own].sorted())
        // Nothing but that picture went, and the folder of pictures is there.
        #expect(try fm.subpathsOfDirectory(atPath: dir.path(percentEncoded: false)).sorted() == whole)

        // A page whose elements cannot be read may name any picture: nothing goes.
        #expect(try spare() == name)
        let third = file(id, pages[2])
        try Data(count: 4096).write(to: third)
        #expect(start().contains(name))
        // So may an element of a kind that a later build put there.
        try Data(Self.fileV1.replacingOccurrences(of: "\"picture\"", with: "\"sound\"").utf8).write(to: third)
        #expect(start().contains(name))
        // So may its file once it was set aside,
        let aside = third.appendingPathExtension("corrupt-1796000000")
        try fm.moveItem(at: third, to: aside)
        #expect(start().contains(name))
        // a file that a later build keeps beside the pages,
        try fm.removeItem(at: aside)
        let unknown = folder(id).appending(path: "\(pages[2].uuidString).sound")
        try Data(count: 16).write(to: unknown)
        #expect(start().contains(name))
        // and a page that the index does not list.
        try fm.removeItem(at: unknown)
        let unlisted = file(id, UUID())
        try PageElements.encode([picture(name)]).write(to: unlisted)
        #expect(start() == [shared, own, name].sorted())

        try fm.removeItem(at: unlisted)
        #expect(start() == [shared, own].sorted())
        // An empty folder of pictures stays a folder.
        try fm.removeItem(at: file(id, pages[0]))
        try fm.removeItem(at: file(id, pages[1]))
        #expect(start().isEmpty)
        #expect(fm.fileExists(atPath: store.mediaFolder(id).path(percentEncoded: false)))
    }

    // MARK: A notebook the index lost

    @Test func aNotebookTheIndexLostComesBackWithItsTextAndPictures() throws {
        let made = NotebookStore(directory: dir, now: { start })
        let (id, pages, shared, own) = try threePages(made)
        // A page that holds only text, no ink.
        made.save([text("רק טקסט")], notebook: id, page: pages[2])
        // No index is left that knew it.
        for index in ["notebooks.json", "notebooks.earlier.json"] { try fm.removeItem(at: dir.appending(path: index)) }
        let root = dir.path(percentEncoded: false)
        let before = try fm.subpathsOfDirectory(atPath: root).sorted()

        let store = NotebookStore(directory: dir, now: { start.addingTimeInterval(1000) })
        #expect(store.lastError == nil)
        #expect(store.liveNotebooks.map(\.title) == ["מחברת ששוחזרה"])
        let recovered = try #require(store.notebook(id))
        #expect(Set(recovered.pages.map(\.id)) == Set(pages)) // the page without ink too
        #expect(store.elements(notebook: id, page: pages[0]).count == 2)
        #expect(store.elements(notebook: id, page: pages[1]).compactMap(\.pictureFile) == [shared, own])
        #expect(store.elements(notebook: id, page: pages[2]).count == 1)
        #expect(store.drawing(notebook: id, page: pages[0]).strokes.count == 1)
        // No file was moved, renamed or removed; the index was written.
        #expect(try fm.subpathsOfDirectory(atPath: root).sorted() == (before + ["notebooks.earlier.json", "notebooks.json"]).sorted())
        // The next launch reads it from the index, as any notebook (its dates there are whole seconds).
        #expect(NotebookStore(directory: dir).notebooks.map(\.pages) == store.notebooks.map(\.pages))
    }

    @Test func aFolderThatHoldsOnlyPicturesIsNotANotebook() throws {
        let media = dir.appending(path: "\(UUID().uuidString)/media")
        try fm.createDirectory(at: media, withIntermediateDirectories: true)
        try testPicture(40, 20).write(to: media.appending(path: "ab12.png"))
        #expect(NotebookStore(directory: dir).notebooks.isEmpty)
    }

    // MARK: Build 0.2.0 and back

    @Test func build020ReadsTheIndexAndKeepsWhatItDoesNotKnow() throws {
        let store = NotebookStore(directory: dir, now: { start })
        let (id, pages, shared, own) = try threePages(store)
        let ink = try Data(contentsOf: file(id, pages[0], .ink))
        let elements = try Data(contentsOf: file(id, pages[0]))

        // That build reads this build's index: every notebook and page, in its own shape.
        let old = try Build020.read(dir)
        #expect(old.notebooks.map(\.id) == [id])
        #expect(old.notebooks[0].pages.map(\.id) == pages)
        #expect(old.notebooks[0].pages.map(\.revision) == store.notebook(id)?.pages.map(\.revision))
        #expect(old.notebooks[0].title == "סטטיסטיקה א")

        // It changes something and writes the index back. It knows no file but the ink's, so the
        // text and the pictures lie untouched beside it.
        try Build020.rewrite(dir)
        #expect(try Data(contentsOf: file(id, pages[0], .ink)) == ink)
        #expect(try Data(contentsOf: file(id, pages[0])) == elements)
        #expect(names(id, "media") == [shared, own].sorted())

        // Back in this build everything is there. The background's own number is gone from the
        // index, which costs a picture drawn anew and nothing else.
        let back = NotebookStore(directory: dir, now: { start })
        #expect(back.lastError == nil)
        #expect(back.notebook(id)?.pages.map(\.id) == pages)
        #expect(back.notebook(id)?.pages.map(\.elementsRevision) == [nil, nil, nil])
        #expect(back.elements(notebook: id, page: pages[0]) == store.elements(notebook: id, page: pages[0]))
        #expect(back.elements(notebook: id, page: pages[1]).compactMap(\.pictureFile) == [shared, own])
        #expect(back.drawing(notebook: id, page: pages[0]).strokes.count == 1)
        #expect(back.save([], notebook: id, page: pages[0]))
        #expect(back.notebook(id)?.pages[0].elementsRevision == 1)
    }
}
