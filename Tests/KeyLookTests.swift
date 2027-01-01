#if canImport(UIKit)
import SwiftUI
import Testing
import UIKit
@testable import SederNotebook

/// The one key that acts wears the colour of its subject, and white words read on it in every one,
/// on a light screen and on a dark one.
@MainActor
struct KeyLookTests {
    private func shown(_ colour: UIColor, _ style: UIUserInterfaceStyle) -> UIColor {
        colour.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
    }

    @Test func `contrast is counted as WCAG counts it`() {
        #expect(abs(UIColor.black.contrastWithWhite - 21) < 0.01)
        #expect(abs(UIColor.hex(0x767676).contrastWithWhite - 4.54) < 0.01)
    }

    @Test func `white words read on the key of every subject`() {
        let all = CourseTones.named.map { ($0.key, $0.value) } + (0..<512).filter(Shade.has).map { ("\($0)", CourseTones(colour: nil, shade: $0)) }
        for (name, tones) in all {
            for style in [UIUserInterfaceStyle.light, .dark] {
                #expect(shown(tones.key, style).contrastWithWhite >= 4.5, "\(name)")
            }
        }
    }

    @Test func `the key outside a subject is blue, not black`() {
        #expect(shown(UIColor(Color.keyFill), .light) == .hex(0x2E4681))
        #expect(shown(UIColor(Color.keyFill), .dark) == .hex(0x38569F))
    }
}
#endif
