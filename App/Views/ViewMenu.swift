import SwiftUI
import UIKit

/// How the notebook on screen is shown: one scroll or one page at a time, how close, and
/// whether anything but the page is there. The settings hold what every notebook starts with;
/// what is chosen here is this notebook's own.
struct ViewMenu: View {
    @Environment(NotebookStore.self) private var store
    let notebook: Notebook
    let canvas: CanvasHandle
    /// Whether the notebook's light pages are shown dark.
    @Binding var night: Bool
    let onFocus: () -> Void
    @AppStorage(InputSettings.onePage) private var onePage = false
    @AppStorage(InputSettings.statusBar) private var statusBar = false

    /// The ways the pages are laid on the screen.
    private enum Flow { case scroll, single, text }

    private var flow: Binding<Flow> {
        Binding {
            notebook.textOnly == true ? .text : notebook.onePage ?? onePage ? .single : .scroll
        } set: { flow in
            store.setTextOnly(flow == .text, in: notebook.id)
            // The typed text alone is over the pages, which stay as they were laid.
            if flow != .text { store.setOnePage(flow == .single, in: notebook.id) }
        }
    }

    var body: some View {
        Menu("תצוגה", icon: "rectangle.portrait.on.rectangle.portrait") {
            Picker("תצוגה", selection: flow) {
                Label("גלילה רציפה", icon: "arrow.up.and.down").tag(Flow.scroll)
                Label("עמוד אחד בכל פעם", icon: "arrow.left.and.right").tag(Flow.single)
                Label("רק טקסט", icon: "text.alignright").tag(Flow.text)
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Menu("זום", icon: "plus.magnifyingglass") {
                ForEach(NotebookCanvasView.zooms, id: \.self) { zoom in
                    Button("\(Int(zoom * 100))%") { canvas.view?.zoom(to: zoom) }
                }
            }
            Toggle("קריאה בלבד", icon: "book", isOn: Binding(get: { notebook.readOnly == true },
                                                                    set: { store.setReadOnly($0, in: notebook.id) }))
            Toggle("מצב לילה", icon: "moon", isOn: $night)
            Toggle("שעון וסוללה", icon: "battery.75percent", isOn: $statusBar)
            Button("רק הדף", icon: "arrow.up.left.and.arrow.down.right", action: onFocus)
        }
    }
}

/// The app is dark or light as the student chose, whatever the iPad is.
struct WearsLook: ViewModifier {
    @AppStorage(AppLook.key) private var look = AppLook.system
    @AppStorage(AppLook.from) private var from = AppLook.usual.from
    @AppStorage(AppLook.to) private var to = AppLook.usual.to
    @State private var minute = AppLook.minute(of: .now)

    func body(content: Content) -> some View {
        content
            .preferredColorScheme(look.isDark(at: minute, from: from, to: to).map { $0 ? .dark : .light })
            // Only a choice of hours needs the time.
            .task(id: look) {
                while look == .hours, !Task.isCancelled {
                    minute = AppLook.minute(of: .now)
                    try? await Task.sleep(for: .seconds(20))
                }
            }
    }
}

/// What the settings ask of the screen while a notebook is open: that it stays awake, and
/// that it shows the time or not.
struct WhileOpen: ViewModifier {
    @AppStorage(InputSettings.stayAwake) private var stayAwake = false
    @AppStorage(InputSettings.statusBar) private var statusBar = false

    func body(content: Content) -> some View {
        content
            // The room the status bar had is given back only when the opening has ended. A bar that
            // counted it would start lower, and jump up a moment after the notebook is on the screen.
            .ignoresSafeArea(.container, edges: Self.isTopFree(on: Self.scene, statusBar: statusBar) ? .top : [])
            .statusBarHidden(!statusBar)
            .onChange(of: stayAwake, initial: true) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    /// A notebook that fills the screen, with no status bar, starts at the very top. In a window the
    /// system says what stands there: its own keys may.
    static func isTopFree(on scene: UIWindowScene?, statusBar: Bool = UserDefaults.standard.bool(forKey: InputSettings.statusBar)) -> Bool {
        !statusBar && scene?.isFullScreen != false
    }

    /// Of several windows, one that does not fill the screen.
    private static var scene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.filter { $0.activationState != .background }
        return scenes.first { !$0.isFullScreen } ?? scenes.first
    }
}
