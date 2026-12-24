import Foundation
import Testing
@testable import SederNotebook

/// The colours of a note, and what an earlier build reads of them.
struct NoteLooksTests {
    @Test(arguments: TextBody.Note.allCases) func aNoteKeepsItsColourAndEarlierBuildsReadOneTheyKnow(_ note: TextBody.Note) throws {
        var text = TextBody(string: "לזכור", note: note)
        text.ground = TextBody.Ground(pattern: .grid)
        let data = try JSONEncoder().encode(text)
        let read = try JSONDecoder().decode(TextBody.self, from: data)
        #expect(read == text && read.ground?.pattern == .grid)
        let plain = try #require((JSONSerialization.jsonObject(with: data) as? [String: Any])?["note"] as? String)
        #expect(["yellow", "green", "blue", "pink"].contains(plain))
    }

    @Test func aColourOfALaterBuildIsItsNearest() throws {
        let kept = #"{"string":"א","size":18,"colour":[0,0,0,1],"rightToLeft":true,"note":"pink","tone":"silver"}"#
        #expect(try JSONDecoder().decode(TextBody.self, from: Data(kept.utf8)).note == .pink)
        let old = #"{"string":"א","size":18,"colour":[0,0,0,1],"rightToLeft":true,"note":"blue"}"#
        #expect(try JSONDecoder().decode(TextBody.self, from: Data(old.utf8)).note == .blue)
    }
}

#if canImport(UIKit)
import PencilKit
import UIKit

struct NoteGroundTests {
    @Test func aNoteCanBeRuledAndKeepsItsColour() throws {
        func picture(_ pattern: TextBody.Ground.Pattern?) -> UIImage {
            var text = TextBody(string: "", note: .orange)
            text.ground = pattern.map { TextBody.Ground(pattern: $0) }
            let note = PageElement(frame: CGRect(x: 100, y: 100, width: 200, height: 200), kind: .text(text))
            return PageImage.image(Page(id: UUID(), paper: .blank, paperColor: .white), ink: PKDrawing(), source: nil, elements: [note], width: 768, scale: 1)
        }
        let plain = try #require(picture(nil).pngData())
        let ruled = try TextBody.Ground.Pattern.allCases.map { try #require(picture($0).pngData()) }
        #expect(Set(ruled + [plain]).count == 4)
    }
}
#endif
