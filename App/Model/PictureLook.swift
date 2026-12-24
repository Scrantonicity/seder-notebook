import CoreGraphics
import Foundation

/// How a picture is shown, beside the part of it that is: its file is never changed by any of
/// this, so all of it can be taken off again.
nonisolated struct PictureLook: Codable, Hashable, Sendable {
    enum Filter: String, Codable, CaseIterable, Sendable { case vivid, warm, cool, faded, mono, noir, document }
    /// A line inside the picture's edge, its width in the page's points.
    struct Border: Codable, Hashable, Sendable { var colour: [CGFloat], width: CGFloat }

    /// Turned over from side to side, and from top to bottom.
    var mirrored = false
    var flipped = false
    /// The round of its corners, in the page's points.
    var corner: CGFloat = 0
    var border: Border?
    var opacity: CGFloat = 1
    /// From -1 to 1; 0 is the picture as it came.
    var brightness: CGFloat = 0
    var contrast: CGFloat = 0
    var saturation: CGFloat = 0
    var filter: Filter?
    /// Words under the picture. They are not part of its frame.
    var caption: String?
    /// Whether typed text goes round it, and not under it.
    var wraps = false

    init() {}

    private enum CodingKeys: String, CodingKey {
        case mirrored, flipped, corner, border, opacity, brightness, contrast, saturation, filter, caption, wraps
    }

    /// A look is never worth the page: a part of it that cannot be read is left out.
    init(from decoder: Decoder) throws {
        guard let values = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        func number(_ key: CodingKeys, _ range: ClosedRange<CGFloat>, else usual: CGFloat) -> CGFloat {
            guard let number = try? values.decodeIfPresent(CGFloat.self, forKey: key), number.isFinite else { return usual }
            return min(max(number, range.lowerBound), range.upperBound)
        }
        mirrored = (try? values.decodeIfPresent(Bool.self, forKey: .mirrored)) ?? false
        flipped = (try? values.decodeIfPresent(Bool.self, forKey: .flipped)) ?? false
        corner = number(.corner, 0...10_000, else: 0)
        border = try? values.decodeIfPresent(Border.self, forKey: .border)
        opacity = number(.opacity, 0...1, else: 1)
        brightness = number(.brightness, -1...1, else: 0)
        contrast = number(.contrast, -1...1, else: 0)
        saturation = number(.saturation, -1...1, else: 0)
        filter = try? values.decodeIfPresent(Filter.self, forKey: .filter)
        caption = try? values.decodeIfPresent(String.self, forKey: .caption)
        wraps = (try? values.decodeIfPresent(Bool.self, forKey: .wraps)) ?? false
    }

    /// What the picture has not is not written.
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        if mirrored { try values.encode(true, forKey: .mirrored) }
        if flipped { try values.encode(true, forKey: .flipped) }
        try values.encodeIfPresent(border, forKey: .border)
        for (key, number, usual) in [(CodingKeys.corner, corner, CGFloat(0)), (.opacity, opacity, 1), (.brightness, brightness, 0),
                                     (.contrast, contrast, 0), (.saturation, saturation, 0)] where number != usual {
            try values.encode(number, forKey: key)
        }
        try values.encodeIfPresent(filter, forKey: .filter)
        try values.encodeIfPresent(caption, forKey: .caption)
        if wraps { try values.encode(true, forKey: .wraps) }
    }

    /// What its colours go through, as a name for the picture made of it. Nil: they stay as they came.
    var tone: String? {
        guard filter != nil || brightness != 0 || contrast != 0 || saturation != 0 else { return nil }
        return "\(filter?.rawValue ?? "")|\(brightness)|\(contrast)|\(saturation)"
    }

    // MARK: A new picture

    /// The corners the student wants every new picture to have; none until it is chosen.
    static let cornerKey = "picture.corner"

    static func ofNew(_ settings: UserDefaults) -> PictureLook? {
        var look = PictureLook()
        look.corner = CGFloat(settings.double(forKey: cornerKey))
        return look.orNil
    }

    /// Nil when nothing about it is chosen, so that a picture as it came is written as it always was.
    var orNil: PictureLook? { self == PictureLook() ? nil : self }
}

nonisolated extension PictureBody {
    /// The part that is shown, from the top left of the picture as it is seen: turned over with it.
    var shown: CGRect? {
        get { crop.map(turnedOver) }
        set { crop = newValue.map(turnedOver) }
    }

    /// A part of the file as it is seen, and back: both ways are the same.
    func turnedOver(_ part: CGRect) -> CGRect {
        CGRect(x: look?.mirrored == true ? 1 - part.maxX : part.minX, y: look?.flipped == true ? 1 - part.maxY : part.minY,
               width: part.width, height: part.height)
    }

    var url: URL? { link.flatMap(URL.init(string:)) }
}

nonisolated extension PageElement {
    var picture: PictureBody? {
        if case .picture(let picture) = kind { picture } else { nil }
    }

    /// The picture with another look; anything else as it is.
    func dressed(_ change: (inout PictureLook) -> Void) -> PageElement {
        guard var picture else { return self }
        var look = picture.look ?? PictureLook()
        change(&look)
        picture.look = look.orNil
        var element = self
        element.kind = .picture(picture)
        return element
    }

    /// The picture as its file has it: whole, and with nothing done to it. The part that was seen
    /// stays where it was.
    var asItCame: PageElement {
        let all = ElementGeometry.whole(frame, crop: picture?.shown)
        var element = ElementGeometry.cropped(self, to: all, of: all)
        guard var picture = element.picture else { return self }
        picture.look = nil
        element.kind = .picture(picture)
        return element
    }

    /// Another picture in its place: the same middle, the same width, and what was done to the
    /// first is done to this one. What was cut off the first says nothing of the second.
    func replaced(by file: String, size: CGSize) -> PageElement {
        guard var picture, size.width > 0, size.height > 0 else { return self }
        (picture.file, picture.crop, picture.link) = (file, nil, nil)
        var element = self
        element.kind = .picture(picture)
        let height = frame.width * size.height / size.width
        element.frame = CGRect(x: frame.minX, y: frame.midY - height / 2, width: frame.width, height: height)
        return element
    }

    /// As wide as the page, however it is turned; as high on the page as it was, and from the
    /// page's top when it is higher than what is left.
    func fitted(to page: CGSize) -> PageElement {
        let bounds = ElementGeometry.bounds(of: self)
        guard bounds.width > 0, page.width > 0 else { return self }
        let part = page.width / bounds.width
        let size = CGSize(width: frame.width * part, height: frame.height * part), high = bounds.height * part
        let top = max(0, min(bounds.minY, page.height - high))
        var element = self
        element.frame = CGRect(x: page.width / 2 - size.width / 2, y: top + high / 2 - size.height / 2, width: size.width, height: size.height)
        return element
    }
}

nonisolated extension PageElements {
    /// The elements with `id` over all the others, or under them. Nil when it is there already.
    static func sent(_ id: UUID, toFront: Bool, in elements: [PageElement]) -> [PageElement]? {
        var order = pile(elements).map(\.id)
        guard order.count > 1, let at = order.firstIndex(of: id), at != (toFront ? order.count - 1 : 0) else { return nil }
        order.insert(order.remove(at: at), at: toFront ? order.count : 0)
        let places = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return elements.map { element in
            var element = element
            element.z = places[element.id] ?? element.z
            return element
        }
    }

    /// The moving pictures of a page that play where they lie: those with nothing over them. One
    /// that plays is drawn over the page's picture, so it would cover what covers it. Tape does
    /// not count, since a strip is over all of them.
    static func playing(_ elements: [PageElement]) -> [PageElement] {
        guard elements.contains(where: { $0.picture?.isMoving == true }) else { return [] }
        let pile = pile(elements).filter { $0.tape == nil }
        return pile.enumerated().filter { at, element in
            guard let picture = element.picture, picture.isMoving, element.frame.width > 0, element.frame.height > 0 else { return false }
            let box = ElementGeometry.bounds(of: element)
            return !pile[(at + 1)...].contains { ElementGeometry.bounds(of: $0).intersects(box) }
        }.map(\.element)
    }

    /// What of a page is in its picture while those play: one that plays leaves only the words
    /// under it, or its first moment would be seen behind it.
    static func still(_ elements: [PageElement]) -> [PageElement] {
        let ids = Set(playing(elements).map(\.id))
        guard !ids.isEmpty else { return elements }
        return elements.map { ids.contains($0.id) ? $0.dressed { $0.opacity = 0 } : $0 }
    }
}
