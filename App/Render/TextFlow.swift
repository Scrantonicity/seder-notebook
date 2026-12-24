import UIKit

/// Typed text that goes round a picture. The places it goes round are written with the text, so
/// the page, its small picture, the PDF and the box that types all set its lines the same way.
nonisolated extension PageElements {
    /// The texts as they go round the pictures that are there now. Costs nothing where no picture asks for it.
    static func flowed(_ elements: [PageElement]) -> [PageElement] {
        guard elements.contains(where: { $0.text?.around != nil || $0.picture?.look?.wraps == true }) else { return elements }
        return elements.map { $0.flowing(round: elements) }
    }
}

nonisolated extension PageElement {
    /// Between a picture and the letters beside it.
    private static let gap: CGFloat = 10
    /// Beside a picture where there is less than that, no line fits.
    private static let least: CGFloat = 80

    /// The same text with its lines round the pictures among `others`. A note is a paper of its
    /// own, a table and code keep their form, and a turned text stays as it is.
    func flowing(round others: [PageElement]) -> PageElement {
        guard var text, text.note == nil, text.block == nil else { return self }
        let gaps = angle == 0 ? others.compactMap(gap(for:)) : []
        guard gaps != text.around ?? [] else { return self }
        text.around = gaps.isEmpty ? nil : gaps
        var element = self
        element.kind = .text(text)
        if !text.string.isEmpty { element.frame.size.height = TextLayout(text, width: room.width).height + 2 * text.padding }
        return element
    }

    /// Where the lines may not go for that picture, from the letters' own corner. All of them
    /// stay on its wider side: a line that goes on beyond a picture is hard to follow.
    private func gap(for other: PageElement) -> TextBody.Gap? {
        guard let picture = other.picture, picture.look?.wraps == true else { return nil }
        var frame = other.frame
        frame.size.height += picture.reach(in: frame)
        let turned = CGRect(x: -frame.width / 2, y: -frame.height / 2, width: frame.width, height: frame.height)
            .applying(CGAffineTransform(rotationAngle: other.angle)).offsetBy(dx: frame.midX, dy: frame.midY)
        let taken = turned.insetBy(dx: -Self.gap, dy: -Self.gap / 2).offsetBy(dx: -room.minX, dy: -room.minY)
        guard taken.maxX > 0, taken.minX < room.width, taken.maxY > 0 else { return nil }
        let left = max(0, taken.minX), right = max(0, room.width - taken.maxX)
        if max(left, right) < Self.least {
            // Words that start on the picture are its label, and stay on it; the page's own go on under it.
            return taken.minY <= 0 && text?.flow == nil ? nil : TextBody.Gap(x: 0, y: taken.minY, width: room.width, height: taken.height)
        }
        return right >= left ? TextBody.Gap(x: 0, y: taken.minY, width: room.width - right, height: taken.height)
            : TextBody.Gap(x: left, y: taken.minY, width: room.width - left, height: taken.height)
    }
}

nonisolated extension TextBody {
    var gaps: [UIBezierPath] { (around ?? []).map { UIBezierPath(rect: CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height)) } }
}
