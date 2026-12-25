import PencilKit
import UIKit

/// With the text tool in hand the pencil writes anywhere on the page, and what the iPad reads goes
/// where the caret is, or, with no text open, where the writing began. In a text that is open the
/// text itself hears the pencil (`ElementTextView`).
extension ElementLayer: @MainActor UIIndirectScribbleInteractionDelegate {
    /// The pencil writes words now, and draws no box.
    var pencilWrites: Bool {
        let keyboard = (openText?.textInputMode ?? textInputMode ?? UITextInputMode.activeInputModes.first)?.primaryLanguage
        return mode == .text && !isHand && TextStyle.pencilTypes && TextStyle.readsPencil(in: "", keyboard: keyboard)
    }

    func indirectScribbleInteraction(_ interaction: any UIInteraction, requestElementsIn rect: CGRect, completion: @escaping ([String]) -> Void) {
        let isInText = openText.map { $0.convert($0.bounds, to: canvas).contains(rect) } ?? false
        completion(pencilWrites && !isInText ? ["page"] : [])
    }

    func indirectScribbleInteraction(_ interaction: any UIInteraction, isElementFocused elementIdentifier: String) -> Bool {
        openText?.isFirstResponder == true
    }

    func indirectScribbleInteraction(_ interaction: any UIInteraction, frameForElement elementIdentifier: String) -> CGRect { canvas.bounds }

    func indirectScribbleInteraction(_ interaction: any UIInteraction, focusElementIfNeeded elementIdentifier: String, referencePoint focusReferencePoint: CGPoint,
                                     completion: @escaping ((any UIResponder & UITextInput)?) -> Void) {
        if openText == nil { tap(at: convert(focusReferencePoint, from: canvas)) }
        completion(openText)
    }
}
