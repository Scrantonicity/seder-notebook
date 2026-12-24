import Foundation
import Testing
#if canImport(UIKit)
import SwiftUI
import UIKit
#endif
@testable import SederNotebook

/// The library with as many notebooks as a whole degree makes.
@MainActor struct LibrarySpeedTests {
    static let subjects = ["מבוא לסטטיסטיקה", "כלכלה התנהגותית", "Machine Learning", "משפט חוקתי", "חשבון אינפיניטסימלי", "סמינר"]
        .enumerated().map { Subject(id: UUID(), name: $1, colour: Subject.palette[$0 % Subject.palette.count], created: .distantPast) }

    static let notebooks: [Notebook] = (0..<500).map { i in
        let day = Date(timeIntervalSince1970: 1_700_000_000 + Double(i * 7919 % 500) * 3600)
        let pages = (0..<(1 + i % 40)).map { _ in Page(id: UUID(), paper: .lined, paperColor: .white) }
        var notebook = Notebook(id: UUID(), title: "הרצאה \(i) · סיכום השיעור", created: day, modified: day, pages: pages)
        notebook.subject = i % 7 == 6 ? nil : subjects[i % 7 % subjects.count].id
        return notebook
    }

    /// The shortest of several runs: what the work takes, without what else the machine was doing.
    static func milliseconds(_ work: () -> Void) -> Double {
        let clock = ContinuousClock()
        return (0..<8).map { _ in clock.measure(work) / .milliseconds(1) }.min() ?? .infinity
    }

    @Test(arguments: Library.Sort.allCases, ["", "סטטיסטיקה 12"])
    func fiveHundredNotebooksAreFoundAndOrderedWithinAFrame(sort: Library.Sort, query: String) {
        #expect(!Library.shown(Self.notebooks, subjects: Self.subjects, query: query, sort: sort).isEmpty)
        let took = Self.milliseconds {
            _ = Library.shown(Self.notebooks, subjects: Self.subjects, query: query, sort: sort)
        }
        print("library, 500 notebooks, \(sort), “\(query)”: \(took) ms")
        #expect(took < 16)
    }

    @Test func theSideBarIsCountedWithinAFrame() {
        let took = Self.milliseconds { _ = Library.sidebar(Self.notebooks, subjects: Self.subjects) }
        print("side bar, 500 notebooks: \(took) ms")
        #expect(took < 4)
    }

    #if canImport(UIKit)
    /// The whole screen, drawn off screen: opened, then scrolled a row at a time to its end.
    @Test(arguments: Library.Layout.allCases)
    func theLibraryOpensAndScrolls(layout: Library.Layout) async throws {
        let directory = tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.index().write(to: directory.appending(path: "notebooks.json"))
        let clock = ContinuousClock()
        var store: NotebookStore!
        let read = clock.measure { store = NotebookStore(directory: directory) } / .milliseconds(1)
        try #require(store.liveNotebooks.count == 500)

        let settings = try #require(UserDefaults(suiteName: "library.speed"))
        settings.set(layout.rawValue, forKey: Library.layoutKey)
        defer { settings.removePersistentDomain(forName: "library.speed") }
        let screen = UIHostingController(rootView: LibraryView().presented(with: store, Thumbnails(store: store)).defaultAppStorage(settings))
        // In a window: an iPad lays out no list out of one. The local check on a Mac has no app to
        // make a window for, and lays it out without.
        #if !targetEnvironment(macCatalyst)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1180, height: 820))
        window.rootViewController = screen
        defer { window.isHidden = true }
        #endif
        let opened = clock.measure {
            #if !targetEnvironment(macCatalyst)
            window.isHidden = false
            #endif
            screen.view.frame = CGRect(x: 0, y: 0, width: 1180, height: 820)
            screen.view.layoutIfNeeded()
        } / .milliseconds(1)
        let list = try #require(Self.scrollViews(in: screen.view).max { $0.contentSize.height < $1.contentSize.height })
        try #require(list.contentSize.height > 5000)

        var steps: [Double] = []
        while list.contentOffset.y + list.bounds.height < list.contentSize.height, steps.count < 400 {
            steps.append(clock.measure {
                list.contentOffset.y += 60
                screen.view.layoutIfNeeded()
            } / .milliseconds(1))
            await Task.yield()
        }
        steps.sort()
        print("\(layout): read \(read) ms, first drawing \(opened) ms, \(steps.count) steps, half under \(steps[steps.count / 2]) ms, 95% under \(steps[steps.count * 95 / 100]) ms, longest \(steps.last ?? 0) ms, height \(list.contentSize.height)")
    }

    private static func scrollViews(in view: UIView) -> [UIScrollView] {
        view.subviews.flatMap { [$0 as? UIScrollView].compactMap(\.self) + scrollViews(in: $0) }
    }

    private static func index() throws -> Data {
        struct Index: Encodable { var schemaVersion = 2; let notebooks: [Notebook]; let subjects: [Subject] }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(Index(notebooks: notebooks, subjects: subjects))
    }
    #endif
}
