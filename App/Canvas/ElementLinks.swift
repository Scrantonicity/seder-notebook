import UIKit

/// What the screen of a link was opened for.
nonisolated struct LinkAsk: Hashable {
    let id = UUID()
    /// What is in its field at first.
    var url: URL?
    /// Where the picture comes to lie: where a link was dropped. Nil: where the student looks.
    var spot: ElementLayer.Spot?
    /// The picture that shows the link already, and gets another part of the site.
    var changing: (page: UUID, element: PageElement)?

    static func == (one: LinkAsk, other: LinkAsk) -> Bool { one.id == other.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// A picture that leads somewhere: a part of a site, or the card of a video.
extension ElementLayer {
    /// `data` as a picture on the page that opens `url`, with `title` under it, as one step to
    /// take back.
    func add(_ data: Data, leadingTo url: URL, title: String, for ask: LinkAsk) async {
        objects?.arriving += 1
        defer { objects?.arriving -= 1 }
        do {
            let picture = try await Self.picture(data)
            let file = try store.addPicture(picture, notebook: notebookID)
            let words = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if let (page, old) = ask.changing {
                guard let now = elements(on: page).first(where: { $0.id == old.id }) else { return }
                return change(now.replaced(by: file, size: picture.size).leading(to: url, words), on: page)
            }
            guard let spot = ask.spot.flatMap({ layout.frame(of: $0.page) == nil ? nil : $0 }) ?? landing() else { return }
            let frame = PageElement.landing(pictureOf: picture.size, centre: free(spot.at, among: elements(on: spot.page)), page: size(of: spot.page))
            put([PageElement(frame: frame, kind: .picture(PictureBody(file: file, look: .ofNew(settings)))).leading(to: url, words)], on: spot.page)
        } catch {
            objects?.trouble = store.lastError ?? "התמונה של הקישור לא נשמרה, ולכן לא נוספה."
            store.lastError = nil
        }
    }

    /// Opens what a picture leads to: a video beside the page, so that writing goes on, and a
    /// site in the browser.
    func follow(_ url: URL) {
        guard WebLink.isVideo(url), let objects else { return openLink(url) }
        letGo()
        objects.watching = url
    }

    /// A link dragged from a browser asks which part of it to put here. False when there is none.
    func drop(linkOf session: any UIDropSession, at spot: Spot) -> Bool {
        guard session.canLoadObjects(ofClass: NSURL.self) else { return false }
        _ = session.loadObjects(ofClass: NSURL.self) { [weak self] links in
            guard let link = links.first as? NSURL, let url = WebLink.url(typed: link.absoluteString ?? "") else { return }
            self?.objects?.show(.link(LinkAsk(url: url, spot: spot)))
        }
        return true
    }
}

extension PageElement {
    fileprivate func leading(to url: URL, _ words: String) -> PageElement {
        var element = dressed { $0.caption = words.isEmpty ? nil : words }
        guard var picture = element.picture else { return self }
        picture.link = url.absoluteString
        element.kind = .picture(picture)
        return element
    }
}
