import SwiftUI

@main
struct SederNotebookApp: App {
    @State private var store: NotebookStore
    @State private var thumbnails: Thumbnails
    @State private var sound: SoundDesk

    init() {
        Launch.prepareSample()
        let store = NotebookStore(directory: Launch.directory)
        _store = State(initialValue: store)
        _thumbnails = State(initialValue: Thumbnails(store: store))
        _sound = State(initialValue: Launch.soundDesk(store: store))
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .modifier(RecordingArrival(desk: sound))
                .environment(store)
                .environment(thumbnails)
                .environment(sound)
                // Hebrew, right to left, whatever language the iPad is set to.
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "he"))
                .task { Launch.turnIfAsked() }
        }
    }
}
