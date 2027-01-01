import CoreImage
import PencilKit
import UIKit
import Vision

extension ElementLayer {
    /// How a sticker is known while it is dragged from the panel to the page.
    static let stickerType = "study.seder.notebook.sticker"

    /// The one way from a page to a sticker: `elements` and `ink` as they lie on it, in its own
    /// points, become one picture in the student's first collection, and the panel opens on it.
    /// Nothing of the page changes. Nil: there was nothing to see, or no room to keep it.
    @discardableResult
    func makeSticker(of elements: [PageElement], ink: PKDrawing = PKDrawing(), named title: String = "") -> Sticker? {
        guard let made = StickerArt.picture(of: elements, ink: ink, media: underlay.media) else { return nil }
        do {
            let new = try store.stickers.add(made.picture, title: title, width: made.width)
            objects?.stickers = .pack(StickerShelf.mine)
            return new
        } catch {
            objects?.trouble = "המדבקה לא נשמרה. \(ListNotOpened.reason(error))"
            return nil
        }
    }

    /// Stickers on the page, each a picture like any other from then on, as one step to take back.
    func add(_ stickers: [Sticker], at spot: Spot? = nil) {
        guard let spot = spot.flatMap({ layout.frame(of: $0.page) == nil ? nil : $0 }) ?? landing() else { return }
        var new: [PageElement] = [], centre = spot.at
        for sticker in stickers {
            guard let picture = try? PictureFile(Data(contentsOf: store.stickers.file(sticker))), let file = try? store.addPicture(picture, notebook: notebookID) else {
                objects?.trouble = store.lastError ?? "המדבקה לא נוספה."
                store.lastError = nil
                break
            }
            centre = free(centre, among: elements(on: spot.page) + new)
            let page = size(of: spot.page)
            let width = min(sticker.width ?? StickerArt.width, page.width, page.height * picture.size.width / max(1, picture.size.height))
            let size = CGSize(width: width, height: width * picture.size.height / max(1, picture.size.width))
            let frame = CGRect(x: min(max(0, centre.x - size.width / 2), page.width - size.width),
                               y: min(max(0, centre.y - size.height / 2), page.height - size.height), width: size.width, height: size.height)
            new.append(PageElement(frame: frame, kind: .picture(PictureBody(file: file))))
        }
        guard !new.isEmpty else { return }
        put(new, on: spot.page)
        try? store.stickers.used(Set(stickers.map(\.id))) // no more than their place among the last used
    }

    /// Whether what was dropped is a sticker of the panel, which goes where it was let go.
    func drop(stickerOf session: any UIDropSession, at spot: Spot) -> Bool {
        guard let dragged = session.items.map(\.itemProvider).first(where: { $0.hasItemConformingToTypeIdentifier(Self.stickerType) }) else { return false }
        Task {
            guard let id = await Self.sticker(in: dragged), let sticker = store.stickers[id] else { return }
            add([sticker], at: spot)
        }
        return true
    }

    nonisolated private static func sticker(in dragged: NSItemProvider) async -> UUID? {
        await withCheckedContinuation { done in
            _ = dragged.loadDataRepresentation(forTypeIdentifier: "study.seder.notebook.sticker") { data, _ in
                done.resume(returning: data.flatMap { String(data: $0, encoding: .utf8) }.flatMap(UUID.init(uuidString:)))
            }
        }
    }
}

/// Pictures that become stickers, and the few collections the app comes with.
nonisolated enum StickerArt {
    /// How wide a sticker lies on a page when nothing else says.
    static let width = Double(Thing.stickerWidth)
    private static let longestSide: CGFloat = 2048

    /// What lies on a page as one picture that can be seen through where there is nothing, and how
    /// wide it was there. A picture alone that nothing was done to is its own file, so one that
    /// moves goes on moving.
    static func picture(of elements: [PageElement], ink: PKDrawing, media: URL?) -> (picture: PictureFile, width: Double)? {
        if elements.count == 1, ink.strokes.isEmpty, let one = elements.first, let body = one.picture, one.angle == 0, body.crop == nil,
           body.isMoving || body.look == nil, let media, let data = try? Data(contentsOf: media.appending(path: body.file)), let picture = try? PictureFile(data) {
            return (picture, Double(one.frame.width))
        }
        var bounds = CGRect.null
        for element in elements {
            var frame = element.frame
            frame.size.height += element.picture?.reach(in: frame) ?? 0
            let turn = CGAffineTransform(translationX: element.frame.midX, y: element.frame.midY).rotated(by: element.angle * .pi / 180)
                .translatedBy(x: -element.frame.midX, y: -element.frame.midY)
            bounds = bounds.union(frame.applying(turn))
        }
        if !ink.strokes.isEmpty { bounds = bounds.union(ink.bounds) }
        guard !bounds.isNull else { return nil }
        bounds = bounds.insetBy(dx: -2, dy: -2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(3, longestSide / max(bounds.width, bounds.height))
        let data = UIGraphicsImageRenderer(bounds: bounds, format: format).pngData { context in
            for element in PageElements.pile(elements) { PageImage.draw(element, on: .white, media: media, in: context.cgContext) }
            guard !ink.strokes.isEmpty else { return }
            // Black writing stays black, however the iPad is set.
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent { ink.image(from: bounds, scale: format.scale).draw(in: bounds) }
        }
        return (try? PictureFile(data)).map { ($0, Double(bounds.width)) }
    }

    /// The one thing a picture is of, cut out of what is behind it, on the iPad. Nil: the system
    /// found nothing that stands out, or cannot look for it here.
    @concurrent static func cutOut(_ data: Data) async -> Data? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(data: data)
        guard (try? handler.perform([request])) != nil, let found = request.results?.first, !found.allInstances.isEmpty,
              let cut = try? found.generateMaskedImage(ofInstances: found.allInstances, from: handler, croppedToInstancesExtent: true) else { return nil }
        let image = CIImage(cvPixelBuffer: cut)
        return CIContext().createCGImage(image, from: image.extent).flatMap { UIImage(cgImage: $0).pngData() }
    }

    // MARK: What the app comes with

    typealias Made = (title: String, picture: PictureFile, width: Double)

    static let labels = "סימונים ללימוד", signs = "סימנים", numbers = "מספרים"

    /// Words a page of studies is marked with, each on a coloured tag.
    static func labelPack() -> [Made] {
        ["חשוב", "למבחן", "לא הבנתי", "לחזור על זה", "הגדרה", "דוגמה", "משפט", "הוכחה", "נוסחה", "סיכום", "שאלה למרצה", "שיעורי בית"]
            .enumerated().compactMap { i, word in
                let written = NSAttributedString(string: word, attributes: [.font: letters(Thing.stickerLetters), .foregroundColor: UIColor.white])
                let size = written.size()
                let tag = CGSize(width: ceil(size.width) + 2 * Space.s4, height: ceil(size.height) + 2 * Space.s2)
                return made(word, tag) { _ in
                    colour(i).setFill()
                    UIBezierPath(roundedRect: CGRect(origin: .zero, size: tag), cornerRadius: tag.height / 2).fill()
                    written.draw(at: CGPoint(x: Space.s4, y: Space.s2))
                }
            }
    }

    static func numberPack() -> [Made] {
        (1...12).compactMap { number in round("\(number)", String(number), number - 1) }
    }

    static func signPack() -> [Made] {
        let side = Thing.stickerSide
        func line(_ title: String, _ hue: Int, _ points: [[CGPoint]]) -> Made? {
            made(title, CGSize(width: side, height: side)) { _ in
                let path = UIBezierPath()
                for run in points {
                    path.move(to: CGPoint(x: run[0].x * side, y: run[0].y * side))
                    for point in run.dropFirst() { path.addLine(to: CGPoint(x: point.x * side, y: point.y * side)) }
                }
                (path.lineWidth, path.lineCapStyle, path.lineJoinStyle) = (side / 8, .round, .round)
                colour(hue).setStroke()
                path.stroke()
            }
        }
        let star = made("כוכב", CGSize(width: side, height: side)) { _ in
            let path = UIBezierPath()
            for i in 0..<10 {
                let far = i % 2 == 0 ? side * 0.48 : side * 0.21, turn = CGFloat(i) * .pi / 5 - .pi / 2
                let point = CGPoint(x: side / 2 + far * cos(turn), y: side / 2 + far * sin(turn))
                i == 0 ? path.move(to: point) : path.addLine(to: point)
            }
            path.close()
            colour(2).setFill()
            path.fill()
        }
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        return [
            line("וי", 3, [[at(0.14, 0.54), at(0.4, 0.8), at(0.86, 0.22)]]),
            line("איקס", 0, [[at(0.2, 0.2), at(0.8, 0.8)], [at(0.8, 0.2), at(0.2, 0.8)]]),
            star,
            round("סימן שאלה", "?", 4),
            round("סימן קריאה", "!", 0),
            line("חץ שמאלה", 4, [[at(0.88, 0.5), at(0.12, 0.5)], [at(0.42, 0.2), at(0.12, 0.5), at(0.42, 0.8)]]),
            line("חץ ימינה", 4, [[at(0.12, 0.5), at(0.88, 0.5)], [at(0.58, 0.2), at(0.88, 0.5), at(0.58, 0.8)]]),
            line("חץ למטה", 4, [[at(0.5, 0.12), at(0.5, 0.88)], [at(0.2, 0.58), at(0.5, 0.88), at(0.8, 0.58)]]),
            line("חץ למעלה", 4, [[at(0.5, 0.88), at(0.5, 0.12)], [at(0.2, 0.42), at(0.5, 0.12), at(0.8, 0.42)]]),
        ].compactMap { $0 }
    }

    private static func round(_ title: String, _ sign: String, _ hue: Int) -> Made? {
        let side = Thing.stickerSide
        let written = NSAttributedString(string: sign, attributes: [.font: letters(Thing.stickerSign), .foregroundColor: UIColor.white])
        return made(title, CGSize(width: side, height: side)) { _ in
            colour(hue).setFill()
            UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: side, height: side)).fill()
            let size = written.size()
            written.draw(at: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2))
        }
    }

    private static func letters(_ size: CGFloat) -> UIFont { UIFont(name: "Assistant-SemiBold", size: size) ?? .systemFont(ofSize: size, weight: .medium) }

    /// By turn, colours white letters are read on.
    private static func colour(_ i: Int) -> UIColor { .stickers[i % UIColor.stickers.count] }

    private static func made(_ title: String, _ size: CGSize, _ draw: (CGContext) -> Void) -> Made? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 4
        return (try? PictureFile(UIGraphicsImageRenderer(size: size, format: format).pngData { draw($0.cgContext) })).map { (title, $0, size.width) }
    }
}
