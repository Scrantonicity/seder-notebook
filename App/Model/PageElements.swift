import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Something the student put on a page that is not ink: typed text, or a picture. A page's
/// elements are kept in `<notebook>/<page>.elements.json`, beside its ink, and are drawn with
/// the page's paper, under the ink, so they can be written on.
///
/// A plain value with no actor of its own, as a page is: pages are also drawn off the main actor.
nonisolated struct PageElement: Codable, Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case text(TextBody), picture(PictureBody)
    }

    let id: UUID
    /// Where it sits, in the page's own points.
    var frame: CGRect
    var kind: Kind
    /// Its place in the pile: a higher one is drawn over a lower. All of them lie under the ink.
    var z: Int

    init(id: UUID = UUID(), frame: CGRect, kind: Kind, z: Int = 0) {
        (self.id, self.frame, self.kind, self.z) = (id, frame, kind, z)
    }

    /// In the file an element is `{"id", "frame", "z"}` and its body under the name of its
    /// kind: `"text"` or `"picture"`.
    private enum CodingKeys: String, CodingKey { case id, frame, z, text, picture }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        frame = try values.decode(CGRect.self, forKey: .frame)
        z = try values.decodeIfPresent(Int.self, forKey: .z) ?? 0
        if let text = try values.decodeIfPresent(TextBody.self, forKey: .text) {
            kind = .text(text)
        } else {
            kind = .picture(try values.decode(PictureBody.self, forKey: .picture))
        }
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(frame, forKey: .frame)
        try values.encode(z, forKey: .z)
        switch kind {
        case .text(let text): try values.encode(text, forKey: .text)
        case .picture(let picture): try values.encode(picture, forKey: .picture)
        }
    }

    /// Written by hand: a rectangle is Hashable only from iPadOS 18, and a synthesised hash
    /// over it compiles for 17 and fails there at run time.
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(z)
        hasher.combine(kind)
        for value in [frame.minX, frame.minY, frame.width, frame.height] { hasher.combine(value) }
    }

    /// The picture's file, when the element is a picture.
    var pictureFile: String? {
        if case .picture(let picture) = kind { picture.file } else { nil }
    }

    /// Where a picture of `size` lands on a page: 0.6 of the page's width, at its own
    /// proportions, around `centre`, and wholly on the page (a tall picture is made lower, not
    /// cut).
    static func landing(pictureOf size: CGSize, centre: CGPoint, page: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        var width = page.width * 0.6
        var height = width * size.height / size.width
        if height > page.height {
            (width, height) = (page.height * size.width / size.height, page.height)
        }
        let x = min(max(0, centre.x - width / 2), page.width - width)
        let y = min(max(0, centre.y - height / 2), page.height - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

/// Typed text. `colour` is red, green, blue and alpha as the tool picker gives a colour: as it
/// looks on light paper. On dark paper it is turned as ink is (`PageImage`).
nonisolated struct TextBody: Codable, Hashable, Sendable {
    var string: String
    /// The letters' size, in the page's points.
    var size: CGFloat
    var colour: [CGFloat]
    /// The side the lines start at. Chosen by the first letter typed, and by the student after.
    var rightToLeft: Bool

    /// The three sizes the student chooses from.
    static let sizes: [CGFloat] = [16, 22, 32]
    static let black: [CGFloat] = [0, 0, 0, 1]

    init(string: String, size: CGFloat = TextBody.sizes[1], colour: [CGFloat] = TextBody.black, rightToLeft: Bool? = nil) {
        (self.string, self.size, self.colour) = (string, size, colour)
        self.rightToLeft = rightToLeft ?? TextBody.startsRightToLeft(string) ?? true
    }

    /// The side a text starts at by its first letter that has one: Hebrew and Arabic from the
    /// right, any other letter from the left. Nil while there is no letter yet (digits,
    /// signs, nothing): the box then keeps the side it has.
    static func startsRightToLeft(_ string: String) -> Bool? {
        for scalar in string.unicodeScalars where scalar.properties.isAlphabetic {
            return (0x0590...0x08FF).contains(scalar.value) || (0xFB1D...0xFEFC).contains(scalar.value)
        }
        return nil
    }
}

/// A picture: the name of its file in the notebook's `media`, as `NotebookStore.addPicture` gave it.
nonisolated struct PictureBody: Codable, Hashable, Sendable {
    var file: String
}

/// The file of a page's elements: `{"version": 1, "elements": [...]}`.
nonisolated enum PageElements {
    static let version = 1

    private struct File: Codable {
        var version = PageElements.version
        var elements: [PageElement]
    }

    static func encode(_ elements: [PageElement]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(File(elements: elements))
    }

    /// The elements in a file's bytes, or nil when this build cannot read them: not this
    /// file, damaged, or written by a later build in another version.
    /// ponytail: one element of a kind this build does not know makes the whole file
    /// unreadable to it (kept, never written over). Read element by element and carry the
    /// unknown ones through if a later build adds a kind without a new version.
    static func decode(_ data: Data) -> [PageElement]? {
        guard let file = try? JSONDecoder().decode(File.self, from: data), file.version == version else { return nil }
        return file.elements
    }

    /// Whether `name` is the name of one file: not empty, not `.` or `..`, and with no path in
    /// it. A picture is named by such a name, a file in its notebook's `media`, and by nothing else.
    static func isFileName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/")
    }

    /// Whether the list can be written at all: every picture named by a file name, and
    /// nothing in it that the file cannot hold (a number that is no number, or an endless one).
    static func canBeStored(_ elements: [PageElement]) -> Bool {
        elements.allSatisfy { $0.pictureFile.map(isFileName) ?? true } && (try? encode(elements)) != nil
    }

    /// For a reader off the main actor (thumbnails): what the file holds, and nothing when
    /// it is missing or cannot be read.
    static func read(_ url: URL) -> [PageElement] {
        (try? Data(contentsOf: url)).flatMap(decode) ?? []
    }
}

/// Why a picture was not taken, in the words the student is shown.
nonisolated enum PictureError: LocalizedError {
    /// Not a picture, or one that cannot be opened.
    case unreadable

    var errorDescription: String? { "התמונה לא נפתחה" }
}

/// A picture ready to be kept in a notebook: the bytes to store and the name to store them
/// under. Made from the bytes the student chose, which takes a moment for a large picture
/// and needs no actor, so make it off the main one.
///
/// The name is the SHA-256 of the bytes as they came, so the same picture always gets the
/// same name. A picture longer than `longestSide` pixels is made smaller on the way in.
nonisolated struct PictureFile: Sendable {
    /// `<sha256>.<ext>`
    let name: String
    let data: Data
    /// The picture's size in pixels as it is seen (turned as its file says).
    let size: CGSize

    static let longestSide = 2400

    init(_ original: Data) throws {
        guard let source = CGImageSourceCreateWithData(original as CFData, nil), CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0 else { throw PictureError.unreadable }
        let hash = SHA256.hash(data: original).map { String(format: "%02x", $0) }.joined()

        guard max(width, height) > Self.longestSide else {
            // Kept as it came. Orientations 5 to 8 lie on their side in the file.
            let turned = ((properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1) > 4
            let type = (CGImageSourceGetType(source) as String?).flatMap { UTType($0) }
            name = "\(hash).\(type?.preferredFilenameExtension ?? "img")"
            data = original
            size = turned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
            return
        }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: Self.longestSide]
        guard let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw PictureError.unreadable }
        // A picture that can be seen through stays so; any other becomes a JPEG.
        let opaque = [.none, .noneSkipFirst, .noneSkipLast].contains(small.alphaInfo)
        let type = opaque ? UTType.jpeg : UTType.png
        let written = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(written, type.identifier as CFString, 1, nil) else { throw PictureError.unreadable }
        CGImageDestinationAddImage(destination, small, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PictureError.unreadable }
        name = "\(hash).\(opaque ? "jpg" : "png")"
        data = written as Data
        size = CGSize(width: small.width, height: small.height)
    }
}
