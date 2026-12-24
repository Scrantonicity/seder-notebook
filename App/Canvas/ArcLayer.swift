import SwiftUI
import UIKit

/// The arc around the pencil's tip, over the page. Only its keys take a touch: the page is written
/// on beside it and under it for as long as it is open.
final class ArcLayer: UIView {
    /// What stands open in it.
    @Observable
    final class Shown {
        /// The key whose choices took the arc's place.
        var look: ArcLook?
    }

    let plan: ArcPlan
    private let room: CGRect, shown = Shown(), close: () -> Void

    init(tools: ToolState, canvas: CanvasHandle?, around tip: CGPoint, in room: CGRect, close: @escaping () -> Void) {
        plan = ArcPlan(count: PencilArc.own.count + 3, linesAfter: [0, PencilArc.own.count], around: tip, in: room)
        (self.room, self.close) = (room, close)
        super.init(frame: .zero)
        let arc = PencilArcView(tools: tools, canvas: canvas, plan: plan, panel: plan.panel(ArcLook.size, in: room), shown: shown, close: close)
        let view = UIHostingConfiguration { arc }.margins(.all, 0).makeContentView()
        view.backgroundColor = .clear
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        shown.look == nil ? plan.takes(point) : plan.panel(ArcLook.size, in: room).contains(point)
    }

    override func accessibilityPerformEscape() -> Bool {
        close()
        return true
    }
}
