import UIKit

/// A notebook hides the system's bar and draws its own, and the system's way back went with the
/// bar: a finger drawn in from the edge where the line starts. This gives the gesture back to
/// every stack of screens in the app, with the bar still hidden.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
        // Fingers only: a pencil that starts a stroke at the page's edge is writing.
        interactivePopGestureRecognizer?.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
    }

    /// Only where there is a screen to go back to. Over an open notebook it draws in the list of
    /// notebooks, unless the student chose that it goes back there too.
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard viewControllers.count > 1 else { return false }
        guard EdgeSwipe.answered(in: view) else { return true }
        // The system takes the finger from the page for a gesture that begins. This one is answered
        // without beginning, and a page that is written on with a finger would keep a line of it.
        NotebookCanvasView.all(in: view).filter { $0.bounds.contains(gestureRecognizer.location(in: $0)) }.forEach { $0.letGoOfFinger() }
        return false
    }
}

extension NotebookCanvasView {
    static func all(in view: UIView) -> [NotebookCanvasView] {
        view.subviews.flatMap { ($0 as? NotebookCanvasView).map { [$0] } ?? all(in: $0) }
    }

    /// The tool in hand lets go of the finger, and nothing of its way stays on the page. A pencil that
    /// writes meanwhile goes on: its stroke is never cut off.
    func letGoOfFinger() {
        let gestures = paper.gestureRecognizers ?? []
        guard !gestures.contains(where: { ($0 as? RestWatcher)?.pencilDown == true }) else { return }
        for gesture in gestures where gesture.isEnabled && (gesture === paper.drawingGestureRecognizer || gesture is PageTouch) {
            // Off and on again: what is under way is cancelled, and the next touch is heard.
            gesture.isEnabled = false
            gesture.isEnabled = true
        }
    }
}
