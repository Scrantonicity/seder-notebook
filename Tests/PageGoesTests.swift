#if canImport(UIKit)
import PencilKit
import SwiftUI
import Testing
import UIKit
@testable import SederNotebook

/// A page is thrown out while it is on the screen, with the strip of pages open beside it: the
/// strip lets it go, goes to the page that is on the screen now, and comes to rest.
@MainActor @Suite(.serialized)
struct PageGoesTests {
    /// The page area and the strip, tied to each other as on the notebook's screen.
    private struct Beside: View {
        @Environment(NotebookStore.self) private var store
        let id: UUID
        let canvas: CanvasHandle
        let tools: ToolState
        @State private var current: UUID?
        @State private var jump = JumpBack()

        var body: some View {
            if let notebook = store.notebook(id) {
                let pages = notebook.livePages
                HStack(spacing: 0) {
                    PageStrip(notebookID: id, pages: notebook.ownPages, current: pages.first { $0.id == (current ?? notebook.opens()) }?.id ?? pages.first?.id,
                              canvas: canvas, jump: $jump, find: FindSession(), openContents: {}) {}
                        .frame(width: PageLayout.stripWidth(in: 820))
                    NotebookCanvas(store: store, notebookID: id, tools: tools, pages: pages, handle: canvas) { current = $0 }
                }
            }
        }
    }

    /// `last`: the page that goes is the last one written on, not the first. Thirty are many more
    /// than the strip shows at once.
    @Test(arguments: [1, 2, 3, 6, 30], [true, false]) func theScreenComesToRest(_ count: Int, _ last: Bool) async throws {
        try await goOut(count, CGSize(width: 820, height: 1180)) { last ? $0.last : $0.first }
        if count == 30 { try await goOut(count, CGSize(width: 1180, height: 820)) { $0[$0.count / 2] } }
    }

    private func goOut(_ count: Int, _ size: CGSize, _ next: ([Page]) -> Page?) async throws {
        let store = NotebookStore(directory: tempDirectory()), id = store.create(title: "סטטיסטיקה א").id
        for _ in 1..<count { store.addPage(to: id) }
        for page in try #require(store.notebook(id)).livePages { store.save(testInk(), notebook: id, page: page.id) }
        let canvas = CanvasHandle(), name = "goes-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let screen = UIHostingController(rootView: Beside(id: id, canvas: canvas, tools: ToolState(defaults: defaults)).presented(with: store, Thumbnails(store: store)))
        // On an iPad only a window of the app's own screen is laid out.
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map(UIWindow.init(windowScene:)) ?? UIWindow()
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = screen
        window.isHidden = false
        try await until { canvas.view?.fit ?? 0 > 0 }
        for _ in 0..<min(count, 8) {
            let page = try #require(next(store.notebook(id)?.livePages.filter { $0.waiting != true } ?? []))
            canvas.view?.scroll(to: page.id, animated: false)
            try await Task.sleep(for: .milliseconds(300))
            PageActions(store: store, canvas: canvas, notebookID: id)(.trash, on: [page.id])
            // The main thread is free again and again: it is not laid out without end.
            let from = ContinuousClock.now
            for _ in 0..<30 { try await Task.sleep(for: .milliseconds(20)) }
            #expect(ContinuousClock.now - from < .seconds(3 * pace))
            #expect(canvas.view?.livePages.map(\.id) == store.notebook(id)?.livePages.map(\.id))
        }
        window.isHidden = true
    }
}
#endif
