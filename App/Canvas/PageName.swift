import UIKit

/// The notebook's name at the head of its first page: it scrolls away with the page, and comes back
/// with a pull down. A tap gives the notebook another name.
final class PageName: UIButton {
    /// What the page begins under. The largest letters the student may choose fit in it.
    static var height: CGFloat { max(Size.control, UIFont.app(.heading, .medium).lineHeight + Space.s2) }

    init(onTap: @escaping () -> Void) {
        super.init(frame: .zero)
        var look = UIButton.Configuration.plain()
        look.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: Space.s5, bottom: 0, trailing: Space.s5)
        look.titleLineBreakMode = .byTruncatingTail
        look.baseForegroundColor = .text
        look.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { text in
            var text = text
            text.font = .app(.heading, .medium)
            return text
        }
        configuration = look
        contentHorizontalAlignment = .leading
        semanticContentAttribute = .forceRightToLeft
        accessibilityIdentifier = "notebook.title"
        accessibilityHint = "שינוי שם"
        addAction(UIAction { _ in onTap() }, for: .primaryActionTriggered)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    var name = "" {
        didSet { if name != oldValue { configuration?.title = name } }
    }

    /// Over the first page's top edge, wherever that is on the screen now.
    func follow(_ canvas: UIScrollView) {
        frame = CGRect(x: 0, y: -canvas.contentOffset.y - Self.height, width: canvas.bounds.width, height: Self.height)
        isHidden = frame.maxY <= 0
    }
}
