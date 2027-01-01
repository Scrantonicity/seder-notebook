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
        NotebookCanvasView.letGoOfFingers(in: view)
        return !EdgeSwipe.answered(in: view)
    }
}
