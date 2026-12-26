#if canImport(UIKit)
import Testing
import UIKit
@testable import SederNotebook

/// Pictures of one letter, at the last moment before the lift and a second after it. Only for a run that is looked at.
@MainActor struct LettersTests {
    @Test(arguments: [0.5, 1, 2] as [CGFloat], [OneLookTests.Hand.light, .firm])
    func letters(_ pen: CGFloat, _ press: OneLookTests.Hand) async throws {
        // The run uploads this folder.
        let to = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "screenshots")
        try FileManager.default.createDirectory(at: to, withIntermediateDirectories: true)
        let look = try OneLookTests()
        look.tools.setWidth(pen)
        look.view.tools = nil
        look.view.tools = look.tools
        let part = CGRect(x: 198, y: 198, width: 20, height: 20)
        func save(_ picture: Picture, _ name: String) throws {
            var pixels = picture.pixels
            let wide = picture.wide, high = pixels.count / 4 / wide
            let context = CGContext(data: &pixels, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: wide * 4,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            let image = try #require(context?.makeImage())
            try #require(UIImage(cgImage: image).pngData()).write(to: to.appending(path: "\(pen)-\(press)-\(name).png"))
        }
        try look.write(press, at: CGPoint(x: 200, y: 200), size: 16) {
            try save(look.written(part, scale: 12), "lift")
            look.hand.up()
        }
        look.hand.land()
        try await Task.sleep(for: .seconds(1))
        try save(look.kept(part, scale: 12), "after")
    }
}
#endif
