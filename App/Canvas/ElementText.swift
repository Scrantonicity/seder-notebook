import SwiftUI
import UIKit

/// The text of an element while it is typed: laid out by the rules it is drawn by
/// (`TextLayout`), so nothing moves when the typing starts or ends. It is as large as the box on
/// the page, in the page's points; the layer scales and turns it into its place.
final class ElementTextView: UITextView, UIScribbleInteractionDelegate {
    private(set) var body: TextBody
    private let dark: Bool
    /// The side the lines start at follows the first letter, until the student chooses one.
    private var sideFollows: Bool
    /// True while this view changes its own text: what it tells of that is not a key pressed.
    private var isEditing = false
    /// Called when the text or how it looks changed.
    var onChange: () -> Void = {}

    init(_ body: TextBody, width: CGFloat, dark: Bool) {
        (self.body, self.dark) = (body, dark)
        sideFollows = TextBody.startsRightToLeft(body.string) == nil
        // The older of the two ways a text view lays its text out: it is the one that draws it.
        let storage = NSTextStorage(), manager = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: max(1, width), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = true
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        super.init(frame: CGRect(x: 0, y: 0, width: max(1, width), height: 1), textContainer: container)
        isScrollEnabled = false
        textContainerInset = .zero
        backgroundColor = .clear
        clipsToBounds = false
        allowsEditingTextAttributes = false // its own bar does that, and in what a page can keep
        tintColor = UIColor(Color.link)
        accessibilityLabel = "טקסט על הדף"
        // The pencil writes ink and is not read as letters, here as on the page.
        addInteraction(UIScribbleInteraction(delegate: self))
        textStorage.setAttributedString(TextLayout.styled(body, dark: dark))
        setTypingLook(bold: false, underlined: false)
        selectedRange = NSRange(location: textStorage.length, length: 0)
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    func scribbleInteraction(_ interaction: UIScribbleInteraction, shouldBeginAt location: CGPoint) -> Bool { false }

    /// The height of the lines, and of one line while there is none.
    var linesHeight: CGFloat {
        max(TextLayout(body, width: bounds.width, dark: dark).height, UIFont.systemFont(ofSize: body.size).lineHeight.rounded(.up))
    }

    /// Letters as sharp as the page's own, whatever the zoom.
    func sharpen(_ scale: CGFloat) {
        func set(_ view: UIView) {
            if view.contentScaleFactor != scale { view.contentScaleFactor = scale }
            view.subviews.forEach(set)
        }
        set(self)
    }

    // MARK: How the text looks

    var caret: PageObjects.Caret {
        let at = selectedRange
        let line = TextList.lines(of: body.string).last { $0.start <= at.location }
        return PageObjects.Caret(bold: at.length > 0 ? all(at, in: body.bold) : (typingAttributes[.font] as? UIFont).map(Self.isBold) ?? false,
                                 underlined: at.length > 0 ? all(at, in: body.underlined) : typingAttributes[.underlineStyle] as? Int ?? 0 != 0,
                                 list: line.flatMap { TextList.mark(of: $0.text)?.list })
    }

    private static func isBold(_ font: UIFont) -> Bool { font.fontDescriptor.symbolicTraits.contains(.traitBold) }

    /// Whether every letter of `range` is in one of `spans`.
    private func all(_ range: NSRange, in spans: [TextBody.Span]) -> Bool {
        spans.contains { $0.start <= range.location && $0.start + $0.length >= NSMaxRange(range) }
    }

    /// Changes what holds for the whole text: its size, its colour, its side, where its lines lie.
    func change(_ edit: (inout TextBody) -> Void) {
        let (caret, side) = (caret, body.rightToLeft)
        edit(&body)
        if body.rightToLeft != side { sideFollows = false }
        restyle()
        if selectedRange.length == 0 { setTypingLook(bold: caret.bold, underlined: caret.underlined) }
        onChange()
    }

    /// The chosen letters become bold, or not bold; with none chosen, the next ones typed.
    func toggleBold() {
        let caret = caret
        guard selectedRange.length > 0 else { return setNext(bold: !caret.bold, underlined: caret.underlined) }
        textStorage.addAttribute(.font, value: caret.bold ? UIFont.systemFont(ofSize: body.size) : TextLayout.bold(body.size), range: selectedRange)
        readBack()
        onChange()
    }

    func toggleUnderline() {
        let caret = caret
        guard selectedRange.length > 0 else { return setNext(bold: caret.bold, underlined: !caret.underlined) }
        textStorage.addAttribute(.underlineStyle, value: caret.underlined ? 0 : NSUnderlineStyle.single.rawValue, range: selectedRange)
        readBack()
        onChange()
    }

    private func setNext(bold: Bool, underlined: Bool) {
        setTypingLook(bold: bold, underlined: underlined)
        onChange()
    }

    /// The lines chosen, or the one with the caret, become a list; asked for the list they are, they stop being one.
    func makeList(_ list: TextList) {
        make(TextList.edits(making: caret.list == list ? nil : list, of: body.string, lines: selectedRange))
        readBack()
        onChange()
    }

    private func setTypingLook(bold: Bool, underlined: Bool) {
        var look = TextLayout.attributes(body, dark: dark)
        if bold { look[.font] = TextLayout.bold(body.size) }
        if underlined { look[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        typingAttributes = look
    }

    /// Only how the letters look is set, never the letters: the steps the keyboard takes back
    /// name places in the text, and those stay true.
    private func restyle() {
        guard textStorage.string == body.string else { return }
        let styled = TextLayout.styled(body, dark: dark)
        textStorage.beginEditing()
        styled.enumerateAttributes(in: NSRange(location: 0, length: styled.length)) { attributes, range, _ in
            textStorage.setAttributes(attributes, range: range)
        }
        textStorage.endEditing()
    }

    // MARK: Typing

    /// Whether the text view puts `text` in by itself. A new line and a backspace in a list are
    /// done here: the list goes on, and a mark goes whole.
    func takes(_ text: String, in range: NSRange) -> Bool {
        guard !isEditing, markedTextRange == nil else { return true }
        if text == "\n", range.length == 0, let line = TextList.newLine(in: body.string, at: range.location) {
            make([line])
            typed()
            return false
        }
        if text.isEmpty, range.length == 1, let line = TextList.lines(of: body.string).last(where: { $0.start <= range.location }),
           let mark = TextList.mark(of: line.text), NSMaxRange(range) == line.start + mark.length {
            make([TextList.Edit(range: NSRange(location: line.start, length: mark.length), text: "")])
            typed()
            return false
        }
        return true
    }

    /// The letters changed. While a letter is still being composed nothing is touched.
    func typed() {
        guard !isEditing, markedTextRange == nil else { return }
        let (bold, underlined) = (caret.bold, caret.underlined)
        body.string = textStorage.string
        make(TextList.renumbering(body.string))
        if sideFollows, let right = TextBody.startsRightToLeft(body.string) { body.rightToLeft = right }
        readBack()
        if selectedRange.length == 0 { setTypingLook(bold: bold, underlined: underlined) }
        onChange()
    }

    private func readBack() {
        body.string = textStorage.string
        (body.bold, body.underlined) = TextLayout.spans(of: textStorage)
        restyle()
    }

    /// Makes `edits`, from the last to the first, each as a step the keyboard can take back, and
    /// leaves the caret by the letters it stood by.
    private func make(_ edits: [TextList.Edit]) {
        guard !edits.isEmpty else { return }
        isEditing = true
        defer { isEditing = false }
        var (start, end) = (selectedRange.location, NSMaxRange(selectedRange))
        func moved(_ place: Int, by edit: TextList.Edit) -> Int {
            if place < edit.range.location { return place }
            return max(edit.range.location, place - edit.range.length) + edit.text.utf16.count
        }
        for edit in edits {
            guard let from = position(from: beginningOfDocument, offset: edit.range.location),
                  let to = position(from: from, offset: edit.range.length), let range = textRange(from: from, to: to) else { continue }
            (start, end) = (moved(start, by: edit), moved(end, by: edit))
            replace(range, withText: edit.text)
        }
        body.string = textStorage.string
        start = min(max(0, start), textStorage.length)
        selectedRange = NSRange(location: start, length: min(max(start, end), textStorage.length) - start)
    }
}
