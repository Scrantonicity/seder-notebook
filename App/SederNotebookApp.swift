import SwiftUI

@main
struct SederNotebookApp: App {
    @State private var store: NotebookStore
    @State private var thumbnails: Thumbnails

    init() {
        Launch.prepareSample()
        let store = NotebookStore(directory: Launch.directory)
        _store = State(initialValue: store)
        _thumbnails = State(initialValue: Thumbnails(store: store))
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environment(store)
                .environment(thumbnails)
                // Hebrew, right to left, whatever language the iPad is set to.
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "he"))
                .task { Launch.turnIfAsked() }
        }
        .commands { AppKeys() }
    }
}
