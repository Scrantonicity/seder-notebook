import ImagePlayground
import SwiftUI

/// The system's own maker of pictures: the student says what to draw, and it is drawn on the
/// iPad. There is one from iPadOS 18.1, on an iPad that can.
struct PictureMaker: ViewModifier {
    @Binding var isPresented: Bool
    let bring: (URL) -> Void

    static var isAvailable: Bool {
        guard #available(iOS 18.1, *) else { return false }
        return ImagePlaygroundViewController.isAvailable
    }

    func body(content: Content) -> some View {
        if #available(iOS 18.1, *) {
            content.imagePlaygroundSheet(isPresented: $isPresented, onCompletion: bring)
        } else {
            content
        }
    }
}
