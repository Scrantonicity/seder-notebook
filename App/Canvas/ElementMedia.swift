import UIKit

/// A screen over the page about pictures and what is like them (`MediaSheets`).
enum MediaSheet: Hashable, Identifiable {
    /// How the chosen picture looks.
    case look
    /// Another picture in its place.
    case replace
    /// Several pictures before they go in, in their order.
    case order(PictureTray)
    /// A paper before the camera.
    case scan
    /// A picture made from what the student says is in it.
    case draw
    /// A site or a video, by its address.
    case link(LinkAsk)
    /// A picture on its way to be a sticker.
    case sticker(StickerDraft)

    var id: Self { self }
}

extension ElementAction {
    /// What lies behind the key of more, in the menu's order.
    static func more(for element: PageElement) -> [ElementAction] {
        switch element.kind {
        case .picture(let picture): [.fit, .mirror, .flip, .front, .back, .replace] + (picture.url == nil ? [] : [.relink]) + (picture.isMoving ? [] : [.toInk]) + [.sticker]
        case .text, .shape: [.front, .back, .sticker]
        case .tape, .unknown: []
        }
    }
}

extension PageObjects {
    /// Shown once the screen that is closing has gone: two cannot stand over the page at once.
    func next(_ sheet: MediaSheet) {
        Task {
            for _ in 0..<40 where layer?.window?.rootViewController?.presentedViewController != nil { try? await Task.sleep(for: .milliseconds(50)) }
            media = sheet
        }
    }
}

/// What is done with a chosen picture beyond moving and cutting it.
extension ElementLayer {
    func performMedia(_ action: ElementAction, on chosen: Chosen) {
        let element = chosen.element, page = chosen.page
        switch action {
        case .fit:
            let new = element.fitted(to: size(of: page))
            if !withInk(element, to: new, on: page) { change(new, on: page) }
        case .mirror: change(element.dressed { $0.mirrored.toggle() }, on: page)
        case .flip: change(element.dressed { $0.flipped.toggle() }, on: page)
        case .front, .back:
            guard let piled = PageElements.ordered(element.id, up: action == .front, far: true, in: elements(on: page)) else { return }
            set(piled, on: page)
            refreshChosen()
        case .replace:
            replacing = (page, element.id)
            objects?.media = .replace
        case .toInk: trace(element, on: page)
        case .open: if let url = element.picture?.url { follow(url) }
        case .relink: objects?.media = .link(LinkAsk(url: element.picture?.url, changing: (page, element)))
        case .sticker: keepAsSticker(element)
        default: break
        }
    }

    /// The element as it is now takes the place of what the page has under its name, as one step
    /// to take back, and is the chosen one.
    func change(_ element: PageElement, on page: UUID) {
        let all = elements(on: page)
        guard let old = all.first(where: { $0.id == element.id }), old != element else { return }
        set(all.map { $0.id == element.id ? element : $0 }, on: page)
        choose(element, on: page)
    }

    /// Another picture in the place of the one that was asked about, once it is read.
    func replace(with read: @escaping () async throws -> Data) {
        guard let (page, id) = replacing else { return }
        replacing = nil
        objects?.arriving += 1
        Task {
            defer { objects?.arriving -= 1 }
            do {
                let picture = try await Self.picture(read())
                let file = try store.addPicture(picture, notebook: notebookID)
                guard let old = elements(on: page).first(where: { $0.id == id }) else { return }
                change(old.replaced(by: file, size: picture.size), on: page)
            } catch {
                objects?.trouble = store.lastError ?? "התמונה לא נפתחה, ולכן לא הוחלפה."
                store.lastError = nil
            }
        }
    }
}
