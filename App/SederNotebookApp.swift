import SwiftUI

@main
struct SederNotebookApp: App {
    @State private var store = NotebookStore(directory: NotebookStore.defaultDirectory)

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environment(store)
                // Hebrew, right to left, whatever language the iPad is set to.
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "he"))
        }
    }
}
