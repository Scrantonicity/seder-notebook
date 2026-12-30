#if canImport(UIKit)
import SwiftUI
import Testing
import UIKit
@testable import SederNotebook

/// The way to a second notebook, drawn as a window shows it and left to be looked at. Only in a
/// run that asks for pictures (`SEDER_LOOKS`, a folder that is there).
@MainActor @Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SEDER_LOOKS"] != nil))
struct SideBySideLooks {
    nonisolated enum Look: String, CaseIterable {
        case rest1180, rest820, rest590, rest400, sideBar, footBar, dark, large, readOnly, board, splitWide, splitTall, third, locked
        case list1180, list820, list590, listDark, listLarge, listAlone, listMany
    }

    let store = NotebookStore(directory: tempDirectory())
    let settings = UserDefaults(suiteName: "side-by-side-looks")!

    private func size(_ look: Look) -> CGSize {
        switch look {
        case .rest820, .splitTall, .list820, .large, .listLarge, .listMany: CGSize(width: 820, height: 1180)
        case .rest590, .list590: CGSize(width: 590, height: 820)
        case .rest400: CGSize(width: 400, height: 1180)
        default: CGSize(width: 1180, height: 820)
        }
    }

    @Test(arguments: Look.allCases)
    func isDrawn(look: Look) async throws {
        settings.removePersistentDomain(forName: "side-by-side-looks")
        let isBoard = look == .board
        let long = "סטטיסטיקה והסתברות למדעי החברה · Lecture 12 · תרגול 3"
        let first = isBoard ? store.createBoard(title: long).id : store.create(title: long).id
        for page in store.notebook(first)?.pages.prefix(1) ?? [] { store.save(testInk(at: CGPoint(x: 120, y: 260)), notebook: first, page: page.id) }
        var open = OpenNotebooks()
        open.open(first)
        if look != .listAlone {
            for i in 1...(look == .listMany ? 100 : 6) { _ = store.create(title: i == 2 ? "Introduction to Microeconomics, הרצאה 4" : "מחברת \(i)") }
        }
        let other = store.liveNotebooks.first { $0.id != first }?.id ?? first
        switch look {
        case .sideBar: settings.set(ToolBarDock.right.rawValue, forKey: ToolBarDock.key)
        case .footBar: settings.set(ToolBarDock.bottom.rawValue, forKey: ToolBarDock.key)
        case .readOnly: store.setReadOnly(true, in: first)
        case .splitWide: open.choose(other, beside: true, in: size(look))
        case .splitTall: open.choose(other, beside: true, in: size(look))
        case .third:
            open.choose(first, beside: true, in: size(look)) // the same notebook, on both sides
            open.settle(at: 393, of: 1180)
        case .locked, .listMany:
            try store.locks.setPassword("1234", hint: "", face: false)
            try store.locks.lock(notebooks: [other])
            store.locks.closeAll()
            if look == .locked { open.choose(other, beside: true, in: size(look)) }
        default: break
        }

        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first.map(UIWindow.init(windowScene:)) ?? UIWindow()
        window.frame = CGRect(origin: .zero, size: size(look))
        window.overrideUserInterfaceStyle = [.dark, .listDark].contains(look) ? .dark : .light
        let isList = look.rawValue.hasPrefix("list")
        let screen = ZStack {
            SplitNotebooks(open: .constant(open), finding: "", newNotebook: {})
            if isList { NotebookSwitcher(open: .constant(open), isOpen: .constant(true), beside: true, size: size(look)) }
        }
        .presented(with: store, Thumbnails(store: store))
        .defaultAppStorage(settings)
        .dynamicTypeSize([.large, .listLarge].contains(look) ? .accessibility3 : .large)
        window.rootViewController = UIHostingController(rootView: screen)
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        try await Task.sleep(for: .seconds(1.5)) // the ink, and the little pictures of the pages

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        window.layoutIfNeeded()
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { window.layer.render(in: $0.cgContext) }
        leave(image, as: "beside-\(look.rawValue)")
        // One flat colour is no picture of a screen: a hundredth of it at least is something else.
        let pixels = try Pixels(image), corner = pixels.bytes.prefix(4)
        let places = Array(stride(from: 0, to: pixels.bytes.count, by: 4 * 97)) // some of them will do
        #expect(places.count(where: { pixels.bytes[$0..<$0 + 4] != corner }) > places.count / 100)
    }
}
#endif
