import SwiftUI

@main
struct SederNotebookApp: App {
    @State private var store: NotebookStore
    @State private var thumbnails: Thumbnails
    @State private var sound: SoundDesk
    @State private var copies: CopyDesk
    @State private var lessons: LessonDesk
    @Environment(\.scenePhase) private var phase

    init() {
        Launch.prepareSample()
        let store = NotebookStore(directory: Launch.directory)
        _store = State(initialValue: store)
        _thumbnails = State(initialValue: Thumbnails(store: store))
        _sound = State(initialValue: Launch.soundDesk(store: store))
        _copies = State(initialValue: CopyDesk(store: store, defaults: Launch.toolDefaults))
        _lessons = State(initialValue: LessonDesk(store: store, source: Launch.lessonSource(), settings: Launch.toolDefaults))
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .modifier(RecordingArrival(desk: sound))
                .modifier(KeepsCopy(desk: copies))
                .modifier(ClosesLocks(locks: store.locks, desk: sound))
                .environment(store)
                .environment(thumbnails)
                .environment(sound)
                .environment(copies)
                .environment(lessons)
                .onChange(of: phase) { if phase == .active { lessons.refresh() } }
                // Hebrew, right to left, whatever language the iPad is set to.
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "he"))
        }
        .commands { AppKeys() }
    }
}
