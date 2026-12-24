import Observation
import SwiftUI
import UIKit

/// Two fingers drawn over the notebooks of the library choose them, as they do in the system's
/// own lists. SwiftUI counts no fingers, so behind each notebook there is a plain view that says
/// where it is and whose it is, and the list they are all in takes one more gesture.
/// ponytail: the list does not roll when the fingers reach its edge; add it if a choice longer
/// than a screen is wanted.
@Observable
final class LibrarySweep: NSObject {
    /// While the fingers are down. What stands over the notebooks waits with its going until they
    /// are up, so that nothing moves under them.
    private(set) var isOn = false

    @ObservationIgnored fileprivate var order: [UUID] = []
    @ObservationIgnored fileprivate var chosen: Binding<Set<UUID>?>?
    @ObservationIgnored fileprivate let places = NSHashTable<Place>.weakObjects()
    @ObservationIgnored private weak var list: UIScrollView?
    /// The notebook the fingers came down on, and what was chosen before.
    @ObservationIgnored private var from: (notebook: UUID, chosen: Set<UUID>)?
    @ObservationIgnored private lazy var fingers: UIPanGestureRecognizer = {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(drawn))
        (pan.minimumNumberOfTouches, pan.maximumNumberOfTouches) = (2, 2)
        pan.allowedTouchTypes = [UITouch.TouchType.direct.rawValue as NSNumber]
        return pan
    }()

    /// Another shelf is another list.
    fileprivate func follow(_ list: UIScrollView) {
        guard self.list !== list else { return }
        self.list = list
        list.addGestureRecognizer(fingers) // and so it leaves the one before
        list.panGestureRecognizer.maximumNumberOfTouches = 1
    }

    @objc private func drawn(_ pan: UIPanGestureRecognizer) {
        guard let list, let chosen else { return }
        switch pan.state {
        case .began, .changed:
            let point = pan.location(in: list), way = pan.translation(in: list)
            if from == nil, let first = notebook(at: CGPoint(x: point.x - way.x, y: point.y - way.y)) {
                (from, isOn) = ((first, chosen.wrappedValue ?? []), true)
            }
            guard let from, let last = notebook(at: point) else { return }
            let now = Library.swept(from: from.notebook, to: last, order: order, chosen: from.chosen)
            guard chosen.wrappedValue != now else { return }
            chosen.wrappedValue = now
            UISelectionFeedbackGenerator().selectionChanged()
        default:
            from = nil
            // The notebook under the fingers hears that they are up in this same moment, and does
            // not take it for a tap.
            Task { isOn = false }
        }
    }

    private func notebook(at point: CGPoint) -> UUID? {
        places.allObjects.first { place in
            place.window != nil && place.convert(place.bounds, to: list).contains(point) && order.contains(place.notebook)
        }?.notebook
    }

    final class Place: UIView {
        var notebook = UUID()
        weak var sweep: LibrarySweep?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var above = superview
            while let view = above, !(view is UIScrollView) { above = view.superview }
            if let list = above as? UIScrollView { sweep?.follow(list) }
        }
    }

    /// Goes behind each notebook.
    struct Mark: UIViewRepresentable {
        let notebook: UUID
        let order: [UUID]
        let sweep: LibrarySweep
        @Binding var chosen: Set<UUID>?

        func makeUIView(context: Context) -> Place {
            let place = Place()
            place.isUserInteractionEnabled = false
            place.sweep = sweep
            sweep.places.add(place)
            return place
        }

        func updateUIView(_ place: Place, context: Context) {
            place.notebook = notebook
            (sweep.order, sweep.chosen) = (order, $chosen)
        }
    }
}
