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
    @AppStorage(InputSettings.statusBar) private var statusBar = true

    var body: some View {
        Menu("תצוגה", systemImage: "rectangle.portrait.on.rectangle.portrait") {
            Picker("תצוגה", selection: Binding(get: { notebook.onePage ?? onePage },
                                               set: { store.setOnePage($0, in: notebook.id) })) {
                Label("גלילה רציפה", systemImage: "arrow.up.and.down").tag(false)
                Label("עמוד אחד בכל פעם", systemImage: "arrow.left.and.right").tag(true)
            }
            .pickerStyle(.inline)
            .labelsHidden()
            Menu("זום", systemImage: "plus.magnifyingglass") {
                ForEach(NotebookCanvasView.zooms, id: \.self) { zoom in
                    Button("\(Int(zoom * 100))%") { canvas.view?.zoom(to: zoom) }
                }
            }
            Toggle("מצב לילה", systemImage: "moon", isOn: $night)
            Toggle("שעון וסוללה", systemImage: "battery.75percent", isOn: $statusBar)
            Button("רק הדף", systemImage: "arrow.up.left.and.arrow.down.right", action: onFocus)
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
    @AppStorage(InputSettings.statusBar) private var statusBar = true

    func body(content: Content) -> some View {
        content
            .statusBarHidden(!statusBar)
            .onChange(of: stayAwake, initial: true) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}
