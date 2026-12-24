import ImageIO
import PencilKit
import SwiftUI
import UniformTypeIdentifiers

/// The page of the pictures of pictures: a few with their looks, one that plays, the card of a
/// video, notes with grounds of their own, and ink that lies on one of them.
extension Launch {
    static func seedMedia(_ store: NotebookStore) -> UUID? {
        let title = "ביולוגיה של התא · תמונות"
        if let made = store.liveNotebooks.first(where: { $0.title == title }) { return made.id }
        let notebook = store.create(title: title)
        let page = notebook.pages[0].id
        guard let still = cell().pngData(), let photo = try? store.addPicture(PictureFile(still), notebook: notebook.id),
              let moments = film(), let moving = try? store.addPicture(PictureFile(moments), notebook: notebook.id) else { return notebook.id }
        func picture(_ frame: CGRect, _ file: String, z: Int, link: String? = nil, _ look: (inout PictureLook) -> Void = { _ in }) -> PageElement {
            PageElement(frame: frame, kind: .picture(PictureBody(file: file, link: link)), z: z).dressed(look)
        }
        func note(_ frame: CGRect, _ words: String, _ colour: TextBody.Note, _ pattern: TextBody.Ground.Pattern?, z: Int) -> PageElement {
            var text = TextBody(string: words, size: 18, note: colour)
            if let pattern { text.ground = TextBody.Ground(pattern: pattern) }
            return PageElement(frame: frame, kind: .text(text), z: z)
        }
        store.save([
            picture(CGRect(x: 60, y: 60, width: 300, height: 210), photo, z: 0) {
                ($0.corner, $0.caption) = (18, "תא של בעל חיים")
                $0.border = .init(colour: ToolKind.penColours[1], width: 3)
            },
            picture(CGRect(x: 400, y: 60, width: 300, height: 210), photo, z: 1) { ($0.filter, $0.mirrored, $0.contrast) = (.mono, true, 0.4) },
            picture(CGRect(x: 60, y: 340, width: 240, height: 168), moving, z: 2) { $0.caption = "התא מתחלק" },
            picture(CGRect(x: 340, y: 340, width: 240, height: 168), photo, z: 3, link: "https://example.com/cell.mp4") {
                ($0.filter, $0.caption) = (.warm, "הרצאה: מבנה התא")
            },
            note(CGRect(x: 60, y: 580, width: 190, height: 130), "לחזור על המיטוכונדריה", .turquoise, .lines, z: 4),
            note(CGRect(x: 280, y: 580, width: 190, height: 130), "שאלה למרצה", .orange, .grid, z: 5),
            note(CGRect(x: 500, y: 580, width: 190, height: 130), "למבחן", .purple, .dots, z: 6),
        ], notebook: notebook.id, page: page)
        store.addPage(to: notebook.id)
        if let second = store.notebook(notebook.id)?.livePages.last?.id, second != page {
            let words = Array(repeating: "התא הוא יחידת המבנה והתפקוד הבסיסית של כל יצור חי. בגרעין שלו נמצא החומר התורשתי.", count: 9).joined(separator: " ")
            store.save(PageElements.flowed([
                PageElement(frame: CGRect(x: 60, y: 60, width: 640, height: 40), kind: .text(TextBody(string: words, size: 20))),
                picture(CGRect(x: 60, y: 120, width: 300, height: 210), photo, z: 1) { ($0.wraps, $0.caption) = (true, "תא של בעל חיים") },
            ]), notebook: notebook.id, page: second)
        }
        store.save(PKDrawing(strokes: writing("CELL", at: CGPoint(x: 120, y: 110)) + writing("DNA", at: CGPoint(x: 80, y: 800))),
                   notebook: notebook.id, page: page)
        return notebook.id
    }

    /// The screen a picture of the app is about, opened as the student opens it.
    static func showMedia(_ screen: String, _ view: NotebookCanvasView, _ objects: PageObjects, on page: UUID) {
        let first = view.things.elements(on: page).first { $0.picture != nil }
        switch screen {
        case "media-chosen", "media-half": if let first { view.things.choose(first, on: page) }
        case "media-look":
            guard let first else { return }
            view.things.choose(first, on: page)
            view.things.perform(.style)
        case "media-ink":
            guard let first else { return }
            view.things.choose(first, on: page)
            view.things.perform(.toInk)
        case "media-order":
            let photo = cell()
            objects.show(.order(PictureTray((0..<3).map { _ in { photo.pngData() ?? Data() } })))
        case "media-link": objects.show(.link(LinkAsk()))
        case "media-stickers", "media-stickers-half":
            _ = view.things.makeSticker(of: first.map { [$0] } ?? [], named: "תא")
            objects.openStickers()
        case "media-flow": if let second = view.things.store.notebook(view.things.notebookID)?.livePages.dropFirst().first { view.scroll(to: second.id, animated: false) }
        case "media-sticker": objects.show(.sticker(StickerDraft(data: cell().pngData() ?? Data(), title: "תא")))
        default: break
        }
    }

    /// A cell that becomes two, in eight moments.
    private static func film() -> Data? {
        let data = NSMutableData(), size = CGSize(width: 480, height: 336), count = 8
        guard let file = CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, count, nil) else { return nil }
        CGImageDestinationSetProperties(file, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for moment in 0..<count {
            let apart = CGFloat(moment) / CGFloat(count - 1) * 90
            let image = UIGraphicsImageRenderer(size: size).image { context in
                UIColor(red: 0.93, green: 0.95, blue: 0.96, alpha: 1).setFill()
                context.fill(CGRect(origin: .zero, size: size))
                for side in [-apart, apart] {
                    UIColor(red: 0.84, green: 0.91, blue: 0.86, alpha: 1).setFill()
                    context.cgContext.fillEllipse(in: CGRect(x: 240 + side - 100, y: 68, width: 200, height: 200))
                }
                for side in [-apart, apart] {
                    UIColor(red: 0.45, green: 0.52, blue: 0.68, alpha: 1).setFill()
                    context.cgContext.fillEllipse(in: CGRect(x: 240 + side - 35, y: 133, width: 70, height: 70))
                }
            }
            guard let still = image.cgImage else { return nil }
            CGImageDestinationAddImage(file, still, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.2]] as CFDictionary)
        }
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }
}
