import Foundation
import Testing
@testable import SederNotebook

struct WebLinkTests {
    @Test(arguments: [
        ("example.com", "https://example.com"), ("  https://example.com/a?b=1 \n", "https://example.com/a?b=1"),
        ("http://example.com/x", "https://example.com/x"), ("www.example.co.il/דף", nil),
    ] as [(String, String?)])
    func anAddressIsRead(_ typed: String, _ expected: String?) {
        let url = WebLink.url(typed: typed)
        #expect(url?.scheme == "https")
        if let expected { #expect(url?.absoluteString == expected) }
    }

    @Test(arguments: ["", "שלום", "two words.com", "file:///etc/hosts", "javascript:alert(1)", "https://", "example", "https://me:secret@example.com"])
    func whatIsNoAddressIsRefused(_ typed: String) { #expect(WebLink.url(typed: typed) == nil) }

    @Test func aVideoIsKnownByItsAddress() throws {
        let video = { (text: String) in try WebLink.isVideo(#require(WebLink.url(typed: text))) }
        for text in ["youtu.be/abc", "www.youtube.com/watch?v=abc", "example.com/lesson.mp4"] { #expect(try video(text), "\(text)") }
        for text in ["example.com", "notyoutube.com/watch"] { #expect(try !video(text), "\(text)") }
    }
}
