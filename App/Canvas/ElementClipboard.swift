import UIKit
import UniformTypeIdentifiers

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
        guard let data = try? PageElements.encode([element]) else { return false }
        var item: [String: Any] = [Self.element: data]
        switch element.kind {
        case .text(let text): item[UTType.utf8PlainText.identifier] = text.plain
        case .picture(let picture):
            guard let media = try? Data(contentsOf: store.mediaURL(notebook: notebookID, file: picture.file)) else {
                objects?.trouble = "קובץ התמונה לא נמצא, ולכן היא לא הועתקה"
                return false
            }
            item[Self.media] = media
            if let seen = seen(element) { item[UTType.png.identifier] = seen }
        case .shape, .tape:
            if let seen = seen(element) { item[UTType.png.identifier] = seen }
        case .unknown: break
        }
        pasteboard.setItems([item])
        return true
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
        aim = spot
        defer { aim = nil }
        if pasteFirst() { return }
        if let data = pasteboard.data(forPasteboardType: Self.element), let element = PageElements.decode(data)?.first {
            paste(element, media: pasteboard.data(forPasteboardType: Self.media))
        } else if pasteboard.hasImages {
            bring(pasteboard.itemProviders.filter(Self.isPicture).map(Self.reading))
        } else if let text = TextBody(from: pasteboard), !Self.isBlank(text.string) {
            addText(text.string, dressed: text)
        } else if let string = pasteboard.string, !Self.isBlank(string) {
            addText(string)
        } else {
            objects?.trouble = "אין מה להדביק. אפשר להעתיק טקסט או תמונה ולנסות שוב."
        }
    }

    private func paste(_ copied: PageElement, media: Data?) {
        guard let spot = landing() else { return }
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
        let centre = free(spot.at, among: elements(on: spot.page))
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
            var pictures: [PictureFile] = []
            for read in sources {
                if let picture = try? await Self.picture(read()) { pictures.append(picture) }
                objects?.arriving -= 1
            }
            if !pictures.isEmpty { add(pictures, at: spot) }
            let missing = sources.count - pictures.count
            if missing > 0 {
                objects?.trouble = missing == 1 ? "תמונה אחת לא נפתחה ולא נוספה" : "\(missing) תמונות לא נפתחו ולא נוספו"
            }
        }
    }

    /// Away from the main thread: a large photo is made smaller here.
    @concurrent static func picture(_ data: Data) async throws -> PictureFile { try PictureFile(data) }

    private static func isPicture(_ provider: NSItemProvider) -> Bool { provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) }

    private static func reading(_ provider: NSItemProvider) -> () async throws -> Data {
        {
            try await withCheckedThrowingContinuation { done in
                _ = provider.loadDataRepresentation(for: .image) { data, error in
                    done.resume(with: data.map(Result.success) ?? .failure(error ?? CocoaError(.fileReadUnknown)))
                }
            }
        }
    }

    // MARK: Dragged from another app

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
        session.hasItemsConforming(toTypeIdentifiers: [UTType.image.identifier, UTType.plainText.identifier, UTType.url.identifier])
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: spot(session.location(in: self)) == nil ? .cancel : .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        guard let spot = spot(session.location(in: self)) else { return }
        guard !drop(stickerOf: session, at: spot) else { return }
        let pictures = session.items.map(\.itemProvider).filter(Self.isPicture)
        guard pictures.isEmpty else { return bring(pictures.map(Self.reading), at: spot) }
        guard !drop(linkOf: session, at: spot) else { return }
        _ = session.loadObjects(ofClass: NSAttributedString.self) { [weak self] texts in
            guard let self, let text = (texts.first as? NSAttributedString).map(TextBody.init(styled:)), !Self.isBlank(text.string) else { return }
            addText(at: spot, text.string, dressed: text)
        }
    }
}
