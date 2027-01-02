import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A measure, and no part of what ships: when a held thing lifts, when the finger that holds it is heard to move,
/// and how long the main thread did not answer meanwhile. On only where a UI test names a file for it.
@MainActor enum DragProbe {
    static let file = ProcessInfo.processInfo.environment["SEDER_PROBE"]
    static let showsPlain = ProcessInfo.processInfo.environment["SEDER_PROBE_PLAIN"] != nil
    private nonisolated static let lines = DispatchQueue(label: "probe")
    private static var ear: Ear?

    nonisolated static func note(_ what: String, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard let file = ProcessInfo.processInfo.environment["SEDER_PROBE"] else { return }
        let line = Data(String(format: "%.3f %@\n", time, what).utf8)
        lines.async {
            guard let handle = FileHandle(forWritingAtPath: file) else { return }
            handle.seekToEndOfFile()
            handle.write(line)
            try? handle.close()
        }
    }

    static func start() {
        guard file != nil, ear == nil, let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        let ear = Ear(target: nil, action: nil)
        (ear.cancelsTouchesInView, ear.delaysTouchesEnded, ear.delegate) = (false, false, ear)
        window.addGestureRecognizer(ear)
        self.ear = ear
        note("probe on")
        Thread {
            while true {
                let asked = ProcessInfo.processInfo.systemUptime, done = DispatchSemaphore(value: 0)
                DispatchQueue.main.async { done.signal() }
                done.wait()
                let took = ProcessInfo.processInfo.systemUptime - asked
                if took > 0.25 { note(String(format: "main held %.2f s", took), at: asked) }
                usleep(20_000)
            }
        }.start()
    }

    /// Hears every touch and takes none.
    private final class Ear: UIGestureRecognizer, UIGestureRecognizerDelegate {
        private var said = 0.0
        private func say(_ what: String, _ touches: Set<UITouch>) {
            guard let touch = touches.first else { return }
            note(String(format: "touch %@ made at %.3f", what, touch.timestamp))
        }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { said = 0; say("down", touches) }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let touch = touches.first, touch.timestamp - said > 0.5, touch.location(in: nil) != touch.previousLocation(in: nil) else { return }
            said = touch.timestamp
            say("moves", touches)
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { say("up", touches); state = .failed }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { 
            say("taken", touches)
            state = .failed
            // The drag has just begun: a thread that stops now is what a slow machine does by itself.
            if let stall = ProcessInfo.processInfo.environment["SEDER_PROBE_STALL"].flatMap(Double.init), stall > 0 { Thread.sleep(forTimeInterval: stall) }
        }
        func gestureRecognizer(_ one: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    /// The four ways a thing can be dragged, with nothing else on the screen.
    struct Plain: View {
        var body: some View {
            HStack(spacing: 40) {
                box("drop").onDrop(of: [.text], isTargeted: Binding { false } set: { if $0 { note("over") } }) { _ in note("drop"); return true }
                VStack(spacing: 40) {
                    box("swiftui").onDrag { note("lift"); return NSItemProvider(object: "a" as NSString) }
                    box("swiftui.menu").contextMenu { menu }.onDrag { note("lift"); return NSItemProvider(object: "a" as NSString) }
                    Held(menu: false).frame(width: 200, height: 130)
                    Held(menu: true).frame(width: 200, height: 130)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(UIColor.systemBackground))
        }

        @ViewBuilder private var menu: some View { ForEach(0..<6, id: \.self) { Button("Row \($0)") {} } }

        private func box(_ name: String) -> some View {
            Button(name) {}.frame(width: 200, height: 130).background(Color.gray).contentShape(Rectangle()).accessibilityIdentifier("plain.\(name)")
        }
    }

    private struct Held: UIViewRepresentable {
        let menu: Bool
        final class Coordinator: NSObject, UIDragInteractionDelegate, UIContextMenuInteractionDelegate {
            func dragInteraction(_ one: UIDragInteraction, itemsForBeginning session: any UIDragSession) -> [UIDragItem] {
                note("lift")
                return [UIDragItem(itemProvider: NSItemProvider(object: "a" as NSString))]
            }
            func dragInteraction(_ one: UIDragInteraction, sessionWillBegin session: any UIDragSession) { note("session begins") }
            func contextMenuInteraction(_ one: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
                note("menu asked")
                return UIContextMenuConfiguration(actionProvider: { _ in UIMenu(children: (0..<6).map { UIAction(title: "Row \($0)") { _ in } }) })
            }
        }
        func makeCoordinator() -> Coordinator { Coordinator() }
        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.backgroundColor = .gray
            view.isAccessibilityElement = true
            view.accessibilityIdentifier = menu ? "plain.uikit.menu" : "plain.uikit"
            view.addInteraction(UIDragInteraction(delegate: context.coordinator))
            if menu { view.addInteraction(UIContextMenuInteraction(delegate: context.coordinator)) }
            return view
        }
        func updateUIView(_ view: UIView, context: Context) {}
    }
}
