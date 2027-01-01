// swift-tools-version: 6.2
// Local test harness only. This Mac has no Xcode, so `ci/test-local.sh` runs the tests of the
// UIKit-free files on macOS. The app is built from project.yml, and CI stays the gate.
import PackageDescription

let settings: [SwiftSetting] = [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "SederNotebook",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "DrawingReader", path: "App/Guarded", publicHeadersPath: "."),
        // `sources`: add a folder or file once nothing in it needs UIKit or SwiftUI
        // (guard the rest with `#if canImport(UIKit)`).
        .target(name: "SederNotebook", dependencies: ["DrawingReader"], path: "App", sources: ["CloudPlace.swift", "Model", "Import", "Settings", "Tools", "Connect", "Canvas/NotebookLayout.swift", "Canvas/StrokeSplitter.swift", "Canvas/BackgroundCache.swift", "Canvas/WritingWindowFrame.swift", "Audio/RecordingBook.swift", "Audio/RecordingStars.swift", "Audio/SoundTone.swift", "Audio/SpokenWords.swift"], swiftSettings: settings),
        // `exclude`: tests of the app's own screens. CI runs them.
        .testTarget(name: "SederNotebookTests", dependencies: ["SederNotebook"], path: "Tests", exclude: ["CopiesTests.swift", "CoverTests.swift", "InkFillTests.swift", "LessonsTests.swift", "NightTests.swift", "PageShapeTests.swift", "ShowingTests.swift", "TroublesTests.swift", "TurnedInkTests.swift", "WaitingPageTests.swift"], swiftSettings: settings),
    ]
)
