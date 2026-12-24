import Accessibility
import ImageIO
import UIKit

/// The moving pictures of the pages on screen, over the pages' pictures and under the ink.
/// Anywhere else (the page strip, a file that is sent) such a picture is its first moment.
final class MovingPictures: UIView {
    /// The pen is on the page: nothing is drawn beside its ink.
    var isHeld: () -> Bool = { false }
    private var films: [UUID: (page: UUID, view: MovingPicture)] = [:]

    /// The student may ask the iPad for pictures that stand still.
    static var areWanted: Bool { AXAnimatedImagesEnabled() }

    /// The names of those that play, for the tests.
    var playing: Set<UUID> { Set(films.keys) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.zPosition = 0.5 // under the marks of a search and what the finger holds, which are at 1
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    func show(_ pictures: [(page: UUID, element: PageElement)], media: URL?) {
        let now = Set(pictures.map(\.element.id))
        for (id, film) in films where !now.contains(id) {
            film.view.removeFromSuperview()
            films[id] = nil
        }
        guard let media else { return }
        for picture in pictures {
            if let film = films[picture.element.id], film.view.file == picture.element.picture?.file {
                film.view.element = picture.element
            } else {
                films[picture.element.id]?.view.removeFromSuperview()
                let view = MovingPicture(picture.element, media: media)
                view.isHeld = { [weak self] in self?.isHeld() ?? true }
                films[picture.element.id] = (picture.page, view)
                addSubview(view)
            }
        }
    }

    /// Each where its page now is.
    func place(zoom: CGFloat, at onScreen: (CGPoint, UUID) -> CGPoint?) {
        for (page, view) in films.values {
            guard let centre = onScreen(ElementGeometry.centre(of: view.element.frame), page) else { continue }
            view.place(at: centre, zoom: zoom)
        }
    }
}

/// One moving picture, with its look. It plays as long as it is on a screen.
/// ponytail: its moments are read on the main thread, one at a time, by the system's own player;
/// read them ahead in the background if a large one makes a scroll stutter.
private final class MovingPicture: UIView {
    var element: PageElement
    let file: String?
    var isHeld: () -> Bool = { false }
    private let url: URL
    private let picture = CALayer()
    /// Whether the system's player goes on.
    private var plays = false

    init(_ element: PageElement, media: URL) {
        (self.element, file) = (element, element.picture?.file)
        url = media.appending(path: URL(fileURLWithPath: element.picture?.file ?? "").lastPathComponent)
        super.init(frame: .zero)
        clipsToBounds = true
        layer.addSublayer(picture)
        picture.contents = element.picture?.image(in: media)?.cgImage
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            plays = false
            return
        }
        guard !plays else { return }
        plays = true
        let forever = [kCGImageAnimationLoopCount: Double.infinity] as CFDictionary
        let status = CGAnimateImageAtURLWithBlock(url as CFURL, forever) { [weak self] _, image, stop in
            guard let self, plays else {
                stop.pointee = true
                return
            }
            if !isHeld() { show(image) }
        }
        if status != noErr { plays = false } // its first moment stays
    }

    private func show(_ image: CGImage) {
        var image = image
        if let look = element.picture?.look, look.tone != nil { image = look.toned(UIImage(cgImage: image))?.cgImage ?? image }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.contents = image
        CATransaction.commit()
    }

    func place(at centre: CGPoint, zoom: CGFloat) {
        guard let body = element.picture else { return }
        let look = body.look ?? PictureLook(), frame = element.frame
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        transform = .identity
        bounds = CGRect(x: 0, y: 0, width: frame.width * zoom, height: frame.height * zoom)
        center = centre
        transform = CGAffineTransform(rotationAngle: element.angle * .pi / 180)
        alpha = look.opacity
        layer.cornerRadius = min(look.corner, min(frame.width, frame.height) / 2) * zoom
        layer.borderWidth = (look.border?.width ?? 0) * zoom
        layer.borderColor = look.border.map { PageImage.colour($0.colour, dark: false).cgColor }
        picture.setAffineTransform(.identity)
        picture.frame = bounds
        picture.contentsRect = body.crop ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        picture.setAffineTransform(CGAffineTransform(scaleX: look.mirrored ? -1 : 1, y: look.flipped ? -1 : 1))
        CATransaction.commit()
    }
}
