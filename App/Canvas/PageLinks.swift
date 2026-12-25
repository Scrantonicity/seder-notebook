import PencilKit
import UIKit

/// The links of a diary's page. A finger's tap follows one; the pencil is never asked, so it
/// writes over a link as over any paper. Where fingers write too, only a finger that comes down
/// on a link waits until it is known to be no tap, and any other writes at once.
final class PageLinks: NSObject, UIGestureRecognizerDelegate {
    private weak var canvas: PKCanvasView?
    private let things: ElementLayer
    private let store: NotebookStore
    private let notebookID: UUID
    private let tap = UITapGestureRecognizer()
    /// Goes to a page of the notebook.
    private let go: (UUID) -> Void
    /// Opens a page outside the app.
    var open: (URL) -> Void = { UIApplication.shared.open($0) }

    init(on canvas: PKCanvasView, things: ElementLayer, store: NotebookStore, notebookID: UUID, go: @escaping (UUID) -> Void) {
        (self.canvas, self.things, self.store, self.notebookID, self.go) = (canvas, things, store, notebookID, go)
        super.init()
        tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        tap.addTarget(self, action: #selector(tapped))
        tap.delegate = self
        canvas.addGestureRecognizer(tap)
    }

    /// The link under `point`, a point of the screen's canvas, and the diary it is in.
    func link(at point: CGPoint) -> (target: DiaryLink.Target, diary: Diary)? {
        // A picture or a text that lies on the link is what the finger means.
        guard !things.windowIsOpen(), !things.wantsTap(at: point), let spot = things.spot(point),
              let page = store.notebook(notebookID)?.pages.first(where: { $0.id == spot.page }), let shown = page.diary else { return nil }
        return shown.links(page.size).first { $0.rect.contains(spot.at) }.map { ($0.target, shown.diary) }
    }

    /// Follows the link at `point`. False when there is none, or its page is gone.
    @discardableResult
    func follow(at point: CGPoint) -> Bool {
        guard let (target, diary) = link(at: point) else { return false }
        if let web = target.web {
            open(web)
        } else if let page = store.notebook(notebookID)?.page(for: target, on: diary) {
            go(page)
        } else {
            return false
        }
        return true
    }

    @objc private func tapped() { follow(at: tap.location(in: things)) }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !things.isPalm(touch) && link(at: touch.location(in: things)) != nil
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other === canvas?.drawingGestureRecognizer && canvas?.drawingPolicy == .anyInput
    }
}
