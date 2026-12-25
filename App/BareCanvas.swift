import PencilKit
import SwiftUI

/// PROBE: PencilKit's canvas with nothing of the app's.
struct BareCanvas: UIViewRepresentable {
    final class Teller: NSObject, PKCanvasViewDelegate {
        var trail: [String] = []
        let from = Date()
        func say(_ what: String, _ canvas: PKCanvasView) {
            trail.append(String(format: "%.2f ", Date().timeIntervalSince(from)) + what)
            canvas.accessibilityLabel = trail.joined(separator: " | ")
        }
        func canvasViewDidBeginUsingTool(_ canvas: PKCanvasView) { say("BEGAN", canvas) }
        func canvasViewDidEndUsingTool(_ canvas: PKCanvasView) { say("ENDED", canvas) }
        func canvasViewDrawingDidChange(_ canvas: PKCanvasView) {
            canvas.accessibilityValue = "strokes: \(canvas.drawing.strokes.count)"
            say("CHANGE n\(canvas.drawing.strokes.count)", canvas)
        }
    }
    func makeCoordinator() -> Teller { Teller() }
    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.drawingPolicy = .anyInput
        canvas.tool = PKInkingTool(.pen, color: .black, width: 3)
        canvas.isAccessibilityElement = true
        canvas.accessibilityIdentifier = "canvas"
        canvas.accessibilityValue = "strokes: 0"
        canvas.delegate = context.coordinator
        return canvas
    }
    func updateUIView(_ canvas: PKCanvasView, context: Context) {}
}
