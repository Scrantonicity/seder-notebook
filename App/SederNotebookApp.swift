import AppIntents
import PencilKit
import SwiftUI

@main
struct SederNotebookApp: App {
    @UIApplicationDelegateAdaptor private var scenes: SceneChooser
    @State private var store: NotebookStore
    @State private var thumbnails: Thumbnails
    @State private var sound: SoundDesk
    @State private var copies: CopyDesk
    @State private var lessons: LessonDesk
    /// Nil in a build that was given no address of the learning platform.
    @State private var seder: SederDesk?
    @State private var doorway: Doorway
    /// There was nothing in the library when the app began, and the opening was not gone through.
    @State private var isNew: Bool
    @Environment(\.scenePhase) private var phase

    init() {
        Launch.prepareSample()
        // Before the store, which may find something to note as it opens.
        if Launch.isOrdinary {
            Troubles.shared.keep(in: URL.applicationSupportDirectory.appending(path: "troubles.json"))
            CrashWatch.shared.start()
        }
        let store = NotebookStore(directory: Launch.directory)
        _store = State(initialValue: store)
        _isNew = State(initialValue: Launch.opens(store))
        _thumbnails = State(initialValue: Thumbnails(store: store))
        let sound = Launch.soundDesk(store: store), doorway = Doorway()
        _sound = State(initialValue: sound)
        _doorway = State(initialValue: doorway)
        _copies = State(initialValue: CopyDesk(store: store, defaults: Launch.toolDefaults, own: Launch.cloudPlace()))
        let lessons = LessonDesk(store: store, source: Launch.lessonSource(), bell: Launch.isOrdinary ? .ofDevice() : .silent, settings: Launch.toolDefaults)
        _lessons = State(initialValue: lessons)
        let seder = Launch.sederDesk(store: store, lessons: lessons)
        _seder = State(initialValue: seder)
        if let seder { Task { await seder.refresh() } }
        // A tap on a reminder opens the lesson's notebook, or the library when it has none yet.
        if Launch.isOrdinary { ReminderTap.shared.follow { doorway.asked = lessons.notebook(named: $0)?.id } }
        // What Shortcuts and Siri ask is done by the same store the screens show.
        AppDependencyManager.shared.add { store }
        AppDependencyManager.shared.add { sound }
        AppDependencyManager.shared.add { doorway }
    }

    var body: some Scene {
        WindowGroup(for: WindowStart.self) { start in
            Group {
                if ProcessInfo.processInfo.arguments.contains("-plainCanvas") { PlainCanvas().ignoresSafeArea() } else {
                    LibraryView(start: start.wrappedValue, isNew: isNew && start.wrappedValue == nil && !Launch.toolDefaults.bool(forKey: OpeningAnswers.done))
                }
            }
                .modifier(RecordingArrival(desk: sound))
                .modifier(KeepsCopy(desk: copies))
                .modifier(SaysFileOpens())
                .modifier(WearsLook())
                .modifier(ClosesLocks(locks: store.locks, desk: sound))
                .environment(store)
                .environment(thumbnails)
                .environment(sound)
                .environment(copies)
                .environment(lessons)
                .environment(seder)
                .environment(doorway)
                .onChange(of: phase) {
                    if phase == .active {
                        lessons.refresh()
                        if let seder { Task { await seder.refresh() } }
                        Task { await Self.tellFaults() }
                    } else if phase == .background {
                        beforeLeaving("faults") { await Self.tellFaults() }
                    }
                }
                // Hebrew, right to left, whatever language the iPad is set to.
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "he"))
        }
        .commands { AppKeys() }
    }

    /// Only from a build that was given somewhere to send to (`project.yml`), and if the student did not say no.
    private static func tellFaults() async {
        guard Launch.isOrdinary, UserDefaults.standard.object(forKey: Troubles.sendsKey) as? Bool ?? true,
              let key = Bundle.main.object(forInfoDictionaryKey: "FaultsKey") as? String else { return }
        await Troubles.shared.tell(key: key, model: AboutScreen.model, system: UIDevice.current.systemVersion)
    }
}

/// PencilKit alone, with nothing of the app's.
private struct PlainCanvas: UIViewRepresentable {
    final class Told: NSObject, PKCanvasViewDelegate {
        let label = UILabel()
        /// The four inks, each in its three widths, twice: across and down.
        let tools: [PKInkingTool] = [ToolKind.fountainPen, .calligraphy, .pencil, .highlighter].flatMap { kind in kind.widths.map { width in
            PKInkingTool(kind.inkType!, color: kind == .highlighter ? UIColor(red: 1, green: 0.9, blue: 0.1, alpha: 1) : .black, width: width)
        } }
        var all: [String] = []
        var rows = ProcessInfo.processInfo.arguments.contains("-plainRows")
        func canvasViewDrawingDidChange(_ canvas: PKCanvasView) {
            guard let path = canvas.drawing.strokes.last?.path, let a = path.first, let b = path.last else { return }
            if rows {
                guard canvas.drawing.strokes.count > all.count, let tool = canvas.tool as? PKInkingTool else { return }
                let m = path[path.count / 2]
                all.append("\(all.count) \(tool.inkType.rawValue) \(tool.width): \(m.size.width) x \(m.size.height) force \(m.force) azimuth \(m.azimuth) altitude \(m.altitude) opacity \(m.opacity)")
                label.text = all.joined(separator: "|")
                canvas.tool = tools[all.count % tools.count]
                return
            }
            label.text = "\(path.count) points; first size \(a.size) azimuth \(a.azimuth) altitude \(a.altitude) opacity \(a.opacity) force \(a.force); last size \(b.size) azimuth \(b.azimuth)"
        }
    }
    func makeCoordinator() -> Told { Told() }
    func makeUIView(context: Context) -> UIView {
        let all = UIView(), canvas = PKCanvasView(), label = context.coordinator.label
        all.backgroundColor = .white
        canvas.frame = all.bounds
        canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        canvas.overrideUserInterfaceStyle = .light
        canvas.drawingPolicy = .anyInput
        canvas.tool = PKInkingTool(.marker, color: UIColor(red: 1, green: 0.9, blue: 0.1, alpha: 1), width: 20)
        if context.coordinator.rows { (canvas.tool, label.textColor) = (context.coordinator.tools[0], .clear) }
        canvas.delegate = context.coordinator
        if ProcessInfo.processInfo.arguments.contains("-plainZoom") { (canvas.contentSize, canvas.minimumZoomScale, canvas.maximumZoomScale) = (CGSize(width: 2000, height: 3000), 0.5, 4); canvas.zoomScale = 1.4 }
        canvas.accessibilityIdentifier = "canvas"
        canvas.isAccessibilityElement = true
        label.frame = CGRect(x: 20, y: 40, width: 900, height: 60)
        label.numberOfLines = 0
        label.accessibilityIdentifier = "plain.told"
        all.addSubview(canvas)
        all.addSubview(label)
        return all
    }
    func updateUIView(_ view: UIView, context: Context) {}
}
