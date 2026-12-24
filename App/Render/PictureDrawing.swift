import CoreImage
import UIKit

/// A picture as the student left it: cut, turned over, its corners round, its colours changed.
nonisolated extension PictureBody {
    /// Between a picture and the words under it, and how large they are, in the page's points.
    private static let captionGap: CGFloat = 6
    private static let captionSize: CGFloat = 14

    func draw(in frame: CGRect, media: URL?, paper: PaperColor, packing: PageImage.Packing? = nil, on ctx: CGContext) {
        if let layout = caption(dark: paper.isDark, width: frame.width) { layout.draw(at: CGPoint(x: frame.minX, y: frame.maxY + Self.captionGap)) }
        guard let media, let image = image(in: media) else {
            // Its file is missing: the place it has on the page is still seen.
            ctx.setFillColor(paper.rule.cgColor)
            ctx.fill(frame)
            return
        }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let look = look ?? PictureLook()
        let edge = UIBezierPath(roundedRect: frame, cornerRadius: min(look.corner, min(frame.width, frame.height) / 2)).cgPath
        let isSheer = look.opacity < 1
        if isSheer {
            ctx.setAlpha(look.opacity)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil) // the line on its edge fades with it, not over it
        }
        ctx.saveGState()
        if crop != nil || look.corner > 0 {
            ctx.addPath(edge)
            ctx.clip()
        }
        if look.mirrored || look.flipped {
            ctx.translateBy(x: frame.midX, y: frame.midY)
            ctx.scaleBy(x: look.mirrored ? -1 : 1, y: look.flipped ? -1 : 1)
            ctx.translateBy(x: -frame.midX, y: -frame.midY)
        }
        // The whole of it as its file has it: what is outside the frame is clipped away.
        let whole = ElementGeometry.whole(frame, crop: crop)
        let weight = look.tone == nil ? PageImage.weight(of: file, in: media) : .max
        (packing?.pack(image, at: whole.size, weight: weight) ?? image).draw(in: whole)
        ctx.restoreGState()
        if let border = look.border, border.width > 0 {
            // Inside the edge: a line on it would be half outside the frame.
            ctx.addPath(edge)
            ctx.clip()
            ctx.addPath(edge)
            ctx.setLineWidth(border.width * 2)
            ctx.setStrokeColor(PageImage.colour(border.colour, dark: false).cgColor)
            ctx.strokePath()
        }
        if isSheer { ctx.endTransparencyLayer() }
    }

    /// How far its words reach under the frame.
    func reach(in frame: CGRect) -> CGFloat {
        caption(dark: false, width: frame.width).map { $0.height + Self.captionGap } ?? 0
    }

    private func caption(dark: Bool, width: CGFloat) -> TextLayout? {
        guard let caption = look?.caption, !caption.isEmpty else { return nil }
        var text = TextBody(string: caption, size: Self.captionSize)
        text.alignment = .middle
        return TextLayout(text, width: width, dark: dark)
    }

    /// The picture in its colours as they are now.
    func image(in media: URL) -> UIImage? {
        guard let image = PageImage.picture(named: file, in: media) else { return nil }
        guard let look, let tone = look.tone else { return image }
        let name = "\(media.path(percentEncoded: false))|\(file)|\(tone)" as NSString
        if let kept = Self.toned.object(forKey: name) { return kept }
        guard let made = look.toned(image) else { return image }
        Self.toned.setObject(made, forKey: name, cost: Int(made.size.width * made.scale * made.size.height * made.scale) * 4)
        return made
    }

    /// A few large ones: a slider leaves one behind at each of its steps. Any thread may use it.
    private nonisolated(unsafe) static let toned = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 96 << 20
        return cache
    }()
}

nonisolated extension PictureLook {
    /// Safe on any thread, and slow to make.
    private static let context = CIContext()

    /// `image` in other colours; its size and the side it stands on stay. Nil when it cannot be read.
    func toned(_ image: UIImage) -> UIImage? {
        guard let pixels = image.cgImage else { return nil }
        let raw = CIImage(cgImage: pixels)
        let made = apply(to: raw).cropped(to: raw.extent)
        return Self.context.createCGImage(made, from: raw.extent).map { UIImage(cgImage: $0, scale: image.scale, orientation: image.imageOrientation) }
    }

    private func apply(to image: CIImage) -> CIImage {
        let effect = switch filter {
        case .vivid: "CIPhotoEffectChrome"
        case .warm: "CIPhotoEffectTransfer"
        case .cool: "CIPhotoEffectProcess"
        case .faded: "CIPhotoEffectFade"
        case .mono: "CIPhotoEffectMono"
        case .noir: "CIPhotoEffectNoir"
        case .document: "CIDocumentEnhancer"
        case nil: ""
        }
        let image = effect.isEmpty ? image : image.applyingFilter(effect)
        guard brightness != 0 || contrast != 0 || saturation != 0 else { return image }
        // Half of what the filter can do: at its ends a picture is only black or only white.
        return image.applyingFilter("CIColorControls", parameters: [
            kCIInputBrightnessKey: brightness * 0.5, kCIInputContrastKey: 1 + contrast * 0.5, kCIInputSaturationKey: 1 + saturation,
        ])
    }
}
