import UIKit

/// The strips that cover parts of the pages on screen, over the ink. Only drawn here: what they
/// are and whether they are open is on the pages.
final class TapeLayer: UIView {
    private var strips: [UUID: (page: UUID, view: LiftedElement)] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    /// The strips of the pages on screen; those of other pages are let go.
    func show(_ tapes: [(page: UUID, paper: PaperColor, element: PageElement)]) {
        let now = Set(tapes.map(\.element.id))
        for (id, strip) in strips where !now.contains(id) {
            strip.view.removeFromSuperview()
            strips[id] = nil
        }
        for tape in tapes {
            if let strip = strips[tape.element.id] {
                strip.view.show(tape.element)
            } else {
                let view = LiftedElement(tape.element, paper: tape.paper, media: nil)
                strips[tape.element.id] = (tape.page, view)
                addSubview(view)
            }
        }
    }

    /// Each strip where its page now is.
    func place(zoom: CGFloat, at onScreen: (CGPoint, UUID) -> CGPoint) {
        for (page, view) in strips.values {
            view.place(at: onScreen(ElementGeometry.centre(of: view.element.frame), page), zoom: zoom, scale: max(1, traitCollection.displayScale))
        }
    }
}
