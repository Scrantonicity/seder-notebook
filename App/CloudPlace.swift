import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// The app's own place in the student's iCloud. It is there without a folder being chosen, shows in the
/// Files app as "מחברת סדר", and stays when the app is deleted.
nonisolated struct CloudPlace: Sendable {
    /// The folder of this iPad in it. Two iPads of one student never write over each other's copies.
    let mine: String
    /// The place itself. Nil while the iPad is not signed in to iCloud, or iCloud Drive is off for the app.
    let root: @Sendable () async -> URL?

#if canImport(UIKit)
    @MainActor static func ofDevice() -> CloudPlace {
        CloudPlace(mine: "גיבוי iPad \(UIDevice.current.identifierForVendor?.uuidString.prefix(8) ?? "")".trimmingCharacters(in: .whitespaces)) { await find() }
    }
#endif

    /// Not on the main thread: the first time, the system makes the place while this waits.
    @concurrent private static func find() async -> URL? {
        FileManager.default.url(forUbiquityContainerIdentifier: "iCloud.study.seder.notebook")?.appending(path: "Documents", directoryHint: .isDirectory)
    }
}
