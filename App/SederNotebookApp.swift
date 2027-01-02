import AppIntents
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
        QuickInk.afterLaunch()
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
            LibraryView(start: start.wrappedValue, isNew: isNew && start.wrappedValue == nil && !Launch.toolDefaults.bool(forKey: OpeningAnswers.done))
                .modifier(AsksCome(desk: seder))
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
                .overlay { if DragProbe.showsPlain { DragProbe.Plain() } }
                .task { try? await Task.sleep(for: .seconds(1)); DragProbe.start() }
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
