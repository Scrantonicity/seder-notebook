import ImageIO
import UIKit
import UniformTypeIdentifiers

extension UIPasteboard {
    /// `hasImages` knows a few forms only: of a photo that is there as HEIC alone it says no.
    var holdsPicture: Bool {
        hasImages || types(forItemSet: nil)?.joined().contains { UTType($0)?.conforms(to: .image) == true } == true
    }
}

/// Elements and pictures that come from elsewhere: copied, dragged from another app, chosen
/// from the photos, taken with the camera, or opened as files.
extension ElementLayer: UIDropInteractionDelegate {
    /// An element of this app on the clipboard, and the file of its picture. Beside them lies
    /// what any other app can paste: the picture as it is seen, or the letters.
    private static let element = "study.seder.notebook.element"
    private static let media = "study.seder.notebook.media"

    // MARK: Copy and paste

    /// False when the picture's file is not there to copy: a cut then deletes nothing.
    @discardableResult
    func copy(_ element: PageElement) -> Bool {
        guard let item = item(of: element) else { return false }
        pasteboard.setItems([item])
        return true
    }

    /// The element as this app reads it back, and beside it what any other app can take.
    func item(of element: PageElement) -> [String: Any]? {
        guard let data = try? PageElements.encode([element]) else { return nil }
        var item: [String: Any] = [Self.element: data]
        switch element.kind {
        case .text(let text): item[UTType.utf8PlainText.identifier] = text.plain
        case .picture(let picture):
            guard let media = try? Data(contentsOf: store.mediaURL(notebook: notebookID, file: picture.file)) else {
                objects?.trouble = "קובץ התמונה לא נמצא, ולכן היא לא הועתקה"
                return nil
            }
            item[Self.media] = media
            if let seen = seen(element) { item[UTType.png.identifier] = seen }
        case .shape, .tape:
            if let seen = seen(element) { item[UTType.png.identifier] = seen }
        case .unknown: break
        }
        return item
    }

    /// The picture as it is cropped, for another app.
    private func seen(_ element: PageElement) -> Data? {
        var upright = element
        (upright.angle, upright.frame.origin) = (0, .zero)
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(2, LiftedElement.longestSide / max(element.frame.width, element.frame.height, 1))
        return UIGraphicsImageRenderer(size: element.frame.size, format: format).pngData {
            PageImage.draw(upright, on: .white, media: store.mediaFolder(notebookID), in: $0.cgContext)
        }
    }

    /// What was copied, here or in another app, where the student looks, or at the place they chose.
    func paste(at spot: Spot? = nil) {
        guard !isReading else { return }
        aim = spot
        defer { aim = nil }
        if pasteFirst() { return }
        if let data = pasteboard.data(forPasteboardType: Self.element), let element = PageElements.decode(data)?.first {
            paste(element, media: pasteboard.data(forPasteboardType: Self.media))
        } else if pasteboard.holdsPicture {
            let board = pasteboard
            bring(board.itemProviders.enumerated().filter { Self.isPicture($0.element) }.map { place, provider in
                Self.reading(provider) { board.data(forPasteboardType: $0, inItemSet: IndexSet(integer: place))?.first }
            })
        } else if let text = TextBody(from: pasteboard), !Self.isBlank(text.string) {
            addText(text.string, dressed: text)
        } else if let string = pasteboard.string, !Self.isBlank(string) {
            addText(string)
        } else {
            objects?.trouble = "אין מה להדביק. אפשר להעתיק טקסט או תמונה ולנסות שוב."
        }
    }

    /// `spot`: where it was let go; nil for where the student looks.
    private func paste(_ copied: PageElement, media: Data?, at spot: Spot? = nil) {
        let dropped = spot
        guard let spot = spot ?? landing() else { return }
        var new = PageElement(frame: copied.frame, kind: copied.kind, angle: copied.angle)
        if case .picture(var picture) = copied.kind {
            // The other notebook's file becomes this one's.
            guard let media, let file = try? store.addPicture(media, notebook: notebookID) else {
                objects?.trouble = store.lastError ?? PictureError.unreadable.localizedDescription
                store.lastError = nil
                return
            }
            picture.file = file
            new.kind = .picture(picture)
        }
        let centre = dropped?.at ?? free(spot.at, among: elements(on: spot.page))
        let from = ElementGeometry.centre(of: new.frame)
        new = ElementGeometry.moved(new, by: CGPoint(x: centre.x - from.x, y: centre.y - from.y), page: size(of: spot.page), reach: 0).element
        put([new], on: spot.page)
    }

    // MARK: Pictures on their way

    /// Puts pictures on the page once they are read, one after the other so that a dozen large
    /// ones are never in memory together, around the place the student looked at when they asked.
    func bring(_ sources: [() async throws -> Data], at spot: Spot? = nil) {
        guard !sources.isEmpty else { return }
        let spot = spot ?? landing()
        objects?.arriving += sources.count
        Task {
            var pictures: [PictureFile] = [], absent = 0
            for read in sources {
                do { try await pictures.append(Self.picture(read())) } catch PictureError.absent { absent += 1 } catch {}
                objects?.arriving -= 1
            }
            if !pictures.isEmpty { add(pictures, at: spot) }
            let missing = sources.count - pictures.count
            if missing > 0, absent == missing {
                objects?.trouble = missing == 1 ? "התמונה לא הגיעה ולא נוספה. אפשר להעתיק אותה שוב ולנסות." : "\(missing) תמונות לא הגיעו ולא נוספו. אפשר לנסות שוב."
            } else if missing > 0 {
                objects?.trouble = missing == 1 ? "תמונה אחת לא נפתחה ולא נוספה" : "\(missing) תמונות לא נפתחו ולא נוספו"
            }
        }
    }

    /// Away from the main thread: a large photo is made smaller here.
    @concurrent static func picture(_ data: Data) async throws -> PictureFile { try PictureFile(data) }

    private static func isPicture(_ provider: NSItemProvider) -> Bool { provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) }

    /// A picture may be there in several forms, and not each of them can be opened, or comes at all.
    /// `held`: where it may lie at hand. The providers of a clipboard may refuse what it itself gives.
    static func reading(_ provider: NSItemProvider, held: @escaping (String) -> Data? = { _ in nil }) -> () async throws -> Data {
        {
            let from = ContinuousClock.now
            for type in forms(provider.registeredTypeIdentifiers) {
                var found = held(type)
                if found == nil { found = await data(type, of: provider) }
                if let found, opens(found) { return found }
                // It is not coming (a clipboard of another device): the others would be waited for as long.
                if ContinuousClock.now - from > .seconds(15) { throw PictureError.absent }
            }
            guard provider.canLoadObject(ofClass: UIImage.self) else { throw PictureError.absent }
            return try await withCheckedThrowingContinuation { done in
                _ = provider.loadObject(ofClass: UIImage.self) { image, _ in
                    done.resume(with: (image as? UIImage)?.pngData().map(Result.success) ?? .failure(PictureError.absent))
                }
            }
        }
    }

    /// The forms of a picture among `types`, in the order to ask for them. Those that are as large as
    /// all its pixels are last: a Mac's clipboard has one first, and it takes long to come from there.
    nonisolated static func forms(_ types: [String]) -> [String] {
        let pictures = types.filter { UTType($0)?.conforms(to: .image) == true }
        let large = [UTType.tiff, .bmp].map(\.identifier)
        return pictures.filter { !large.contains($0) } + pictures.filter(large.contains)
    }

    nonisolated private static func opens(_ data: Data) -> Bool {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] }?[kCGImagePropertyPixelWidth] != nil
    }

    // MARK: Dragged from another app, or from the notebook beside this one

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
        let held = session.items.map(\.itemProvider)
        // A notebook that is dragged here opens beside this one: the screen around the page takes it.
        return !isReading && !NotebookDrag.holds(held) && (Self.element(in: held) != nil
            || session.hasItemsConforming(toTypeIdentifiers: [UTType.image.identifier, UTType.plainText.identifier, UTType.url.identifier]))
    }

    private static func element(in held: [NSItemProvider]) -> NSItemProvider? {
        held.first { $0.registeredTypeIdentifiers.contains(element) }
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: spot(session.location(in: self)) == nil ? .cancel : .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        guard let spot = spot(session.location(in: self)) else { return }
        guard !drop(stickerOf: session, at: spot) else { return }
        let held = session.items.map(\.itemProvider)
        if PageDrag.holds(held) {
            // A page of the notebook beside this one goes after the page it was let go over.
            _ = PageDrag.take(held) { [weak self] pages, other in
                guard let self, other != notebookID else { return }
                store.bringPages(pages, from: other, after: spot.page, in: notebookID)
            }
            return
        }
        if let thing = Self.element(in: held) {
            Task { [weak self] in
                guard let data = await Self.data(Self.element, of: thing), let element = PageElements.decode(data)?.first else { return }
                self?.paste(element, media: await Self.data(Self.media, of: thing), at: spot)
            }
            return
        }
        let pictures = session.items.map(\.itemProvider).filter(Self.isPicture)
        guard pictures.isEmpty else { return bring(pictures.map { Self.reading($0) }, at: spot) }
        guard !drop(linkOf: session, at: spot) else { return }
        _ = session.loadObjects(ofClass: NSAttributedString.self) { [weak self] texts in
            guard let self, let text = (texts.first as? NSAttributedString).map(TextBody.init(styled:)), !Self.isBlank(text.string) else { return }
            addText(at: spot, text.string, dressed: text)
        }
    }

    private static func data(_ type: String, of provider: NSItemProvider) async -> Data? {
        guard provider.registeredTypeIdentifiers.contains(type) else { return nil }
        return await withCheckedContinuation { done in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in done.resume(returning: data) }
        }
    }
}

// MARK: Dragged from here

/// The chosen thing, held and then dragged, goes to the notebook beside this one or to another
/// app. It is copied there and stays here: a thing is never on its way with no page that has it.
extension ElementLayer: UIDragInteractionDelegate {
    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: any UIDragSession) -> [UIDragItem] {
        guard let chosen, doing == .chosen, holdsChosen(at: session.location(in: self)), let item = item(of: chosen.element) else { return [] }
        let provider = NSItemProvider()
        for (type, value) in item {
            guard let data = value as? Data ?? (value as? String).map({ Data($0.utf8) }) else { continue }
            provider.registerDataRepresentation(forTypeIdentifier: type, visibility: type.hasPrefix("study.") ? .ownProcess : .all) { done in
                done(data, nil)
                return nil
            }
        }
        return [UIDragItem(itemProvider: provider)]
    }

    func dragInteraction(_ interaction: UIDragInteraction, previewForLifting item: UIDragItem, session: any UIDragSession) -> UITargetedDragPreview? {
        guard let chosen, let picture = seen(chosen.element).flatMap(UIImage.init) else { return nil }
        let view = UIImageView(image: picture)
        view.frame.size = CGSize(width: chosen.element.frame.width * zoom, height: chosen.element.frame.height * zoom)
        let parameters = UIDragPreviewParameters()
        parameters.backgroundColor = .clear
        return UITargetedDragPreview(view: view, parameters: parameters, target: UIDragPreviewTarget(container: self, center: session.location(in: self)))
    }
}
