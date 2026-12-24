import SwiftUI
import UIKit

/// The arc around the pencil's tip, over the page. Only its band takes a touch: the page is written
/// on beside it and under it for as long as it is open. It springs open from the tip, and goes back
/// into it.
final class ArcLayer: UIView {
    /// What stands open in it.
    @Observable
    final class Shown {
        /// The key whose choices took the arc's place.
        var look: ArcLook?
        /// The pages of colours are open in it.
        var picks = false
    }

    let plan: ArcPlan
    private let room: CGRect, shown = Shown(), close: () -> Void

    init(tools: ToolState, canvas: CanvasHandle?, around tip: CGPoint, in room: CGRect, close: @escaping () -> Void) {
        plan = ArcPlan(count: PencilArc.own.count + 3, linesAfter: [0, PencilArc.own.count], around: tip, in: room)
        (self.room, self.close) = (room, close)
        super.init(frame: .zero)
        // For the pictures: its panel open, and the pages of colours in it.
        if Launch.sample?.hasPrefix("tools-palette-") == true { (shown.look, shown.picks) = (.width, Launch.sample == "tools-palette-colours") }
        let arc = PencilArcView(tools: tools, canvas: canvas, plan: plan, room: room, shown: shown, close: close)
        let view = UIHostingConfiguration { arc }.margins(.all, 0).makeContentView()
        view.backgroundColor = .clear
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        shown.look == nil ? plan.takes(point) : plan.panel(ArcLook.size(picks: shown.picks), in: room).contains(point)
    }

    /// Back into the pencil's tip, and gone. From here on it takes no touch.
    func leave() {
        isUserInteractionEnabled = false
        let tip = CGPoint(x: plan.centre.x - bounds.midX, y: plan.centre.y - bounds.midY), small = Motion.seed
        // From where it is on its way open.
        UIView.animate(springDuration: 0.18, bounce: 0) {
            self.alpha = 0
            // Around the tip, and not around the middle of the page.
            self.transform = CGAffineTransform(translationX: tip.x, y: tip.y).scaledBy(x: small, y: small).translatedBy(x: -tip.x, y: -tip.y)
        } completion: { _ in self.removeFromSuperview() }
    }

    override func accessibilityPerformEscape() -> Bool {
        close()
        return true
    }
}
