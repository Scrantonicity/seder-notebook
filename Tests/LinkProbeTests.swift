#if canImport(UIKit)
import Testing
import UIKit
@testable import SederNotebook

/// Which part of a `UIUpdateLink` a test may not have.
@MainActor @Suite(.serialized)
struct LinkProbeTests {
    @available(iOS 18, *)
    private func run(_ window: Bool, _ set: (UIUpdateLink) -> Void) async throws {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let screen = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        if window {
            screen.isHidden = false
            screen.addSubview(view)
        }
        let link = UIUpdateLink(view: view)
        set(link)
        link.isEnabled = true
        try await Task.sleep(for: .milliseconds(100))
        link.isEnabled = false
        try await Task.sleep(for: .milliseconds(100))
        link.isEnabled = true
        screen.isHidden = true
        print("PROBE link lived \(window)")
    }

    @Test func plainOffScreen() async throws { if #available(iOS 18, *) { try await run(false) { _ in } } }
    @Test func plain() async throws { if #available(iOS 18, *) { try await run(true) { _ in } } }
    @Test func withAction() async throws { if #available(iOS 18, *) { try await run(true) { $0.addAction { _, _ in } } } }
    @Test func early() async throws { if #available(iOS 18, *) { try await run(true) { $0.wantsLowLatencyEventDispatch = true } } }
    @Test func immediate() async throws { if #available(iOS 18, *) { try await run(true) { $0.wantsImmediatePresentation = true } } }
    @Test func continuous() async throws { if #available(iOS 18, *) { try await run(true) { $0.requiresContinuousUpdates = true } } }
    @Test func rate() async throws { if #available(iOS 18, *) { try await run(true) { $0.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120) } } }
    @Test func itself() async throws {
        let screen = UIWindow(windowScene: try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)), line = PressureLine()
        screen.isHidden = false
        line.frame = screen.bounds
        screen.addSubview(line)
        line.keepUp(true)
        print("PROBE itself on")
        try await Task.sleep(for: .milliseconds(100))
        line.keepUp(false)
        screen.isHidden = true
        print("PROBE itself lived")
    }

    @Test func allWithAction() async throws {
        if #available(iOS 18, *) {
            try await run(true) {
                $0.addAction { _, _ in }
                $0.wantsLowLatencyEventDispatch = true
                $0.wantsImmediatePresentation = true
                $0.requiresContinuousUpdates = true
                $0.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            }
        }
    }
}
#endif
