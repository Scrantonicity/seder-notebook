import SwiftUI
import UIKit

/// The text of an element while it is typed: laid out by the rules it is drawn by
/// (`TextLayout`), so nothing moves when the typing starts or ends. It is as large as the box on
/// the page, in the page's points; the layer scales and turns it into its place.
///
/// `body` is what the text is. The letters on the screen carry their look and their line's
/// (`.look`, `.line`), so whatever the keyboard does to them, `body` is read back from them.
final class ElementTextView: UITextView, UIScribbleInteractionDelegate, UIGestureRecognizerDelegate {
    private(set) var body: TextBody
    private let dark: Bool
    /// The side the lines start at follows the first letter, until the student chooses one.
    private var sideFollows: Bool
    /// True while this view changes its own text: what it tells of that is not a key pressed.
    private var isEditing = false
    /// How many lines `body.lines` speaks of.
    private var lineCount: Int
    var board: UIPasteboard = .general
    /// Called when the text or how it looks changed.
    var onChange: () -> Void = {}
    /// In a cell of a table: goes to the next one, or (-1) to the one before.
    var leave: ((Int) -> Void)?
    /// At the start of a page's own text the key that deletes goes back to the page before; false where there is none.
    var stepBack: () -> Bool = { false }
    /// An arrow up from the first line (-1), or down from the last one (1).
    var overEdge: (Int) -> Void = { _ in }
    /// Asks for a formula to be written again: this is what was typed for it.
    var onFormula: (String) -> Void = { _ in }
    /// Goes where the letters at the caret lead.
    var onLink: (URL) -> Void = { _ in }
    /// The formula that is asked about, until the screen that asks is closed.
    private var asked: Int?

    init(_ body: TextBody, width: CGFloat, dark: Bool) {
        (self.body, self.dark) = (body, dark)
        // On the page each line has the side of its own first letter, and an empty one that of the page.
        sideFollows = body.code == nil && body.flow == nil && TextBody.startsRightToLeft(body.string) == nil
        lineCount = TextList.lines(of: body.string).count
        // The older of the two ways a text view lays its text out: it is the one that draws it.
        let storage = NSTextStorage(), manager = TextGroundManager()
        manager.dark = dark
        let container = NSTextContainer(size: CGSize(width: max(1, width), height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.exclusionPaths = body.gaps
        container.widthTracksTextView = true
        storage.addLayoutManager(manager)
        manager.addTextContainer(container)
        super.init(frame: CGRect(x: 0, y: 0, width: max(1, width), height: 1), textContainer: container)
        isScrollEnabled = false
        textContainerInset = .zero
        backgroundColor = .clear
        clipsToBounds = false
        allowsEditingTextAttributes = false // its own bar does that, and in what a page can keep
        if #available(iOS 18.0, *) { writingToolsBehavior = .none } // what is written here is the student's own
        // One bar over the keyboard, the app's own: the system's has the same keys once more.
        (inputAssistantItem.leadingBarButtonGroups, inputAssistantItem.trailingBarButtonGroups) = ([], [])
        tintColor = UIColor(Color.link)
        accessibilityLabel = "טקסט על הדף"
        // Whether the pencil's writing is read as letters is the student's to say.
        addInteraction(UIScribbleInteraction(delegate: self))
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.name = Self.formulaTap
        tap.delegate = self
        addGestureRecognizer(tap)
        textStorage.setAttributedString(TextLayout.styled(body, dark: dark))
        fitCode()
        selectedRange = NSRange(location: textStorage.length, length: 0)
        setTyping(lookByCaret)
    }

    required init?(coder: NSCoder) { fatalError("not used from storyboards") }

    func scribbleInteraction(_ interaction: UIScribbleInteraction, shouldBeginAt location: CGPoint) -> Bool {
        let letters = textStorage.string as NSString
        let at = closestPosition(to: location).map { offset(from: beginningOfDocument, to: $0) } ?? selectedRange.location
        let line = letters.substring(with: letters.lineRange(for: NSRange(location: min(at, letters.length), length: 0)))
        return TextStyle.pencilTypes && TextStyle.readsPencil(in: line, keyboard: textInputMode?.primaryLanguage)
    }

    /// The height of the lines, and of one line while there is none.
    var linesHeight: CGFloat {
        max(TextLayout(body, width: bounds.width, dark: dark).height, TextLayout.font(body, .init(), line).lineHeight.rounded(.up))
    }

    /// Letters as sharp as the page's own, whatever the zoom.
    func sharpen(_ scale: CGFloat) {
        func set(_ view: UIView) {
            if view.contentScaleFactor != scale { view.contentScaleFactor = scale }
            view.subviews.forEach(set)
        }
        set(self)
    }

    // MARK: Where the caret stands

    /// The line with the caret, or the first one chosen: its number, and what it has.
    private var place: Int { body.lines(in: selectedRange).lowerBound }
    private var line: TextBody.Line { body.lines[place] ?? TextBody.Line() }

    /// What the next letter typed has. Kept here: `typingAttributes` give it to that letter, and
    /// once it is typed they have only the system's own of it.
    private var nextLook = TextBody.Look()

    var caret: PageObjects.Caret {
        let look = selectedRange.length > 0 ? body.look(in: selectedRange) : nextLook
        let lines = TextList.lines(of: body.string)
        return PageObjects.Caret(bold: look.bold, underlined: look.underlined,
                                 list: body.code == nil && lines.indices.contains(place) ? TextList.mark(of: lines[place].text)?.list : nil,
                                 look: look, line: line, size: look.size ?? body.size(of: line))
    }

    /// The caret goes on as the letter before it in its line, and in an empty line as the line is.
    private var lookByCaret: TextBody.Look {
        let at = selectedRange.location, start = TextList.lines(of: body.string)[place].start
        let from = at > start ? at - 1 : at
        guard from < textStorage.length else { return at > 0 && at == start ? own(at - 1) : TextBody.Look() }
        return own(from)
    }

    private func own(_ at: Int) -> TextBody.Look {
        var look = textStorage.attribute(.look, at: at, effectiveRange: nil) as? TextBody.Look ?? TextBody.Look()
        (look.link, look.formula) = (nil, nil) // what is typed after a link is not of it
        return look
    }

    private func setTyping(_ look: TextBody.Look) {
        nextLook = look
        typingAttributes = TextLayout.attributes(body, look, line, dark: dark)
    }

    /// The caret was put elsewhere, and no letter was typed.
    func caretMoved() {
        guard !isEditing, markedTextRange == nil, selectedRange.length == 0, textStorage.string == body.string else { return }
        setTyping(lookByCaret)
    }

    // MARK: How the text looks

    /// A change of looks is a step the keyboard's own way back knows, between those of the letters.
    private func remember() {
        let before = body
        undoManager?.registerUndo(withTarget: self) { view in view.goBack(to: before) }
    }

    private func goBack(to before: TextBody) {
        remember()
        body = before
        body.string = textStorage.string
        restyle()
        setTyping(lookByCaret)
        onChange()
    }

    /// Changes what holds for the whole text: its size, its colour, its side, where its lines lie.
    func change(_ edit: (inout TextBody) -> Void) {
        let (look, side) = (nextLook, body.rightToLeft)
        remember()
        edit(&body)
        if body.rightToLeft != side { sideFollows = false }
        restyle()
        if selectedRange.length == 0 { setTyping(look) }
        onChange()
    }

    private var isWhole: Bool { selectedRange.length == textStorage.length }

    /// The chosen letters change; with none chosen, the next ones typed.
    func dress(_ edit: (inout TextBody.Look) -> Void) {
        guard selectedRange.length > 0 else {
            var look = nextLook
            edit(&look)
            setTyping(look)
            return onChange()
        }
        remember()
        body.take(body.dressed(selectedRange, edit))
        restyle()
        onChange()
    }

    /// The same for what the text has of its own as well: with all of it chosen, or none of it
    /// typed, that is what changes, and no letter differs from it any more.
    private func set(_ whole: (inout TextBody) -> Void, freeing free: (inout TextBody.Look) -> Void, _ part: (inout TextBody.Look) -> Void) {
        guard isWhole else { return dress(part) }
        var look = nextLook
        free(&look)
        change { body in
            whole(&body)
            body.take(body.dressed(NSRange(location: 0, length: body.string.utf16.count), free))
        }
        if selectedRange.length == 0 { setTyping(look) }
    }

    func setSize(_ size: CGFloat) {
        // A heading is larger than its text: there the size is said of the letters themselves.
        guard body.lines.values.allSatisfy({ $0.style?.scale ?? 1 == 1 }) || textStorage.length == 0 && line.style == nil else { return dress { $0.size = size } }
        set({ $0.size = size }, freeing: { $0.size = nil }) { $0.size = size }
    }

    func setColour(_ colour: [CGFloat]) { set({ $0.colour = colour }, freeing: { $0.colour = nil }) { $0.colour = colour } }

    /// Nil: the system's own letters.
    func setFont(_ family: String?) { set({ $0.font = family }, freeing: { $0.font = nil }) { $0.font = family ?? "" } }

    func toggle(_ what: WritableKeyPath<TextBody.Look, Bool>) {
        let on = caret.look[keyPath: what]
        dress { $0[keyPath: what] = !on }
    }

    func toggleBold() { toggle(\.bold) }
    func toggleUnderline() { toggle(\.underlined) }

    func toggle(_ script: TextBody.Look.Script) {
        let on = caret.look.script == script
        dress { $0.script = on ? nil : script }
    }

    /// The letters as they were saved.
    func wear(_ saved: SavedTextStyle) {
        setSize(saved.size)
        setColour(saved.colour)
        setFont(saved.font)
        dress { ($0.bold, $0.italic, $0.underlined) = (saved.bold, saved.italic, saved.underlined) }
    }

    /// How the letters by the caret look, to be saved.
    var worn: SavedTextStyle {
        let caret = caret
        return SavedTextStyle(size: caret.size, colour: caret.look.colour ?? body.colour, font: caret.look.font ?? body.font,
                              bold: caret.look.bold, italic: caret.look.italic, underlined: caret.look.underlined)
    }

    /// Only how the letters look is set, never the letters: the steps the keyboard takes back
    /// name places in the text, and those stay true.
    private func restyle() {
        guard textStorage.string == body.string else { return }
        fitCode()
        let styled = TextLayout.styled(body, dark: dark)
        textStorage.beginEditing()
        styled.enumerateAttributes(in: NSRange(location: 0, length: styled.length)) { attributes, range, _ in
            textStorage.setAttributes(attributes, range: range)
        }
        textStorage.endEditing()
        setNeedsDisplay() // what lies behind the lines is as wide as the box
    }

    // MARK: Lines

    /// The lines chosen, or the one with the caret, change.
    func dressLines(_ edit: (inout TextBody.Line) -> Void) {
        let look = nextLook
        remember()
        for place in body.lines(in: selectedRange) {
            var line = body.lines[place] ?? TextBody.Line()
            edit(&line)
            body.lines[place] = line == TextBody.Line() ? nil : line
        }
        renumber()
        readBack()
        if selectedRange.length == 0 { setTyping(look) }
        onChange()
    }

    /// A list counts on from the line before. In code a number is only a number.
    private func renumber() {
        if body.code == nil { make(TextList.renumbering(body.string, levels: body.lines.mapValues(\.indent))) }
    }

    /// Asked for the style they have, the lines are plain again.
    func setStyle(_ style: TextBody.Line.Style?) {
        let new = line.style == style ? nil : style
        dressLines { $0.style = new }
    }

    func indent(by steps: Int) { dressLines { $0.indent = min(max(0, $0.indent + steps), TextBody.Line.deepest) } }

    /// Where the lines lie, and the side they start at: of the whole text when all its lines are
    /// chosen or it has one, and else of those alone.
    func setAlignment(_ alignment: TextBody.Alignment) {
        // The side the lines start at needs no saying, and then follows it.
        guard isEveryLine else { return dressLines { $0.alignment = alignment } }
        change { text in
            text.alignment = alignment == (text.rightToLeft ? .right : .left) ? nil : alignment
            text.lines = text.lines.mapValues { TextBody.Line(style: $0.style, indent: $0.indent, spacing: $0.spacing, rightToLeft: $0.rightToLeft) }
        }
    }

    func setSide(rightToLeft: Bool) {
        guard isEveryLine else { return dressLines { ($0.rightToLeft, $0.alignment) = (rightToLeft, nil) } }
        change { text in
            text.rightToLeft = rightToLeft
            text.lines = text.lines.mapValues { TextBody.Line(style: $0.style, indent: $0.indent, spacing: $0.spacing, alignment: $0.alignment) }
        }
    }

    private var isEveryLine: Bool { body.lines(in: selectedRange).count == lineCount }

    /// The lines chosen, or the one with the caret, become a list; asked for the list they are, they stop being one.
    func makeList(_ list: TextList) {
        make(TextList.edits(making: caret.list == list ? nil : list, of: body.string, lines: selectedRange))
        renumber()
        readBack()
        onChange()
    }

    // MARK: Typing

    /// Whether the text view puts `text` in by itself. What a line or a list asks of a key is
    /// done here: the list goes on, a mark goes whole, and a few signs make a line of a kind.
    func takes(_ text: String, in range: NSRange) -> Bool {
        guard !isEditing, markedTextRange == nil else { return true }
        guard body.code == nil else { return takesCode(text, in: range) }
        let lines = TextList.lines(of: body.string)
        guard let place = lines.lastIndex(where: { $0.start <= range.location }) else { return true }
        let (line, own) = (lines[place], body.lines[place] ?? TextBody.Line())
        let mark = TextList.mark(of: line.text)
        switch text {
        case "\n" where range.length == 0:
            if own.indent > 0 || own.style == .quote, line.text.utf16.count == mark?.length ?? 0 {
                stepOut() // an empty line leaves what it is in, one step at a time
                return false
            }
            if let next = TextList.newLine(in: body.string, at: range.location) {
                make([next])
                typed()
                return false
            }
            guard own.style?.goesOn == false, range.location == line.start + line.text.utf16.count else { return true }
            // A heading is one line, and what comes after it is the text.
            make([TextList.Edit(range: range, text: "\n")])
            var plain = own
            plain.style = nil
            if NSMaxRange(range) + 1 < textStorage.length { textStorage.addAttribute(.line, value: plain, range: NSRange(location: range.location + 1, length: 1)) }
            typed(after: plain)
            return false
        case "\t":
            if let leave { leave(1) } else if own.style == .code { insertText("    ") } else { indent(by: 1) }
            return false
        case " " where range.length == 0:
            let before = (line.text as NSString).substring(to: range.location - line.start)
            if before == body.string, before.hasPrefix("```"), leave == nil, body.flow == nil,
               let language = before == "```" ? .last : CodeLanguage(written: String(before.dropFirst(3))) {
                make([TextList.Edit(range: NSRange(location: 0, length: before.utf16.count), text: "")])
                setCode(language)
                return false
            }
            guard let kind = Self.signs[before] else { return true }
            make([TextList.Edit(range: NSRange(location: line.start, length: before.utf16.count), text: "")])
            body.lines[place] = own
            switch kind {
            case .line(let style): dressLines { $0.style = style }
            case .list(let list): makeList(list)
            }
            return false
        case "$" where range.length == 0:
            guard let found = body.formula(closedAt: range.location) else { return true }
            put(Self.formula(found.latex, nextLook), in: found.range)
            return false
        case "" where range.length == 1 && mark.map({ NSMaxRange(range) == line.start + $0.length }) ?? false:
            make([TextList.Edit(range: NSRange(location: line.start, length: mark?.length ?? 0), text: "")])
            typed()
            return false
        default: return true
        }
    }

    private enum Kind { case line(TextBody.Line.Style), list(TextList) }
    /// What at the start of a line, with a space after it, makes the line one of a kind.
    private static let signs: [String: Kind] = [">": .line(.quote), "```": .line(.code), "-": .list(.bullets), "*": .list(.bullets), "[]": .list(.checks)]

    private func stepOut() {
        dressLines { line in
            if line.indent > 0 { line.indent -= 1 } else { line.style = nil }
        }
    }

    /// At the start of a line that stands in, or is of a kind, the key takes that off first; at the
    /// start of a page's text it goes back to the page before.
    override func deleteBackward() {
        let at = selectedRange
        guard at.length == 0, markedTextRange == nil,
              TextList.lines(of: body.string)[place].start == at.location else { return super.deleteBackward() }
        if line.indent > 0 || line.style != nil { return stepOut() }
        if at.location > 0 || !stepBack() { super.deleteBackward() }
    }

    /// What stays on the page of a text that went over its end, or came back to it: letters that
    /// nobody typed here, so the caret stays where it is and the keyboard is told.
    func pour(_ new: TextBody) {
        let (old, string, at) = (textStorage.string as NSString, new.string as NSString, selectedRange)
        var same = zip(new.string.utf16, textStorage.string.utf16).prefix { $0 == $1 }.count
        if same < string.length { same = string.rangeOfComposedCharacterSequence(at: same).location }
        if same < old.length { same = min(same, old.rangeOfComposedCharacterSequence(at: same).location) }
        isEditing = true
        inputDelegate?.textWillChange(self)
        let styled = TextLayout.styled(new, dark: dark)
        textStorage.replaceCharacters(in: NSRange(location: same, length: old.length - same),
                                      with: styled.attributedSubstring(from: NSRange(location: same, length: styled.length - same)))
        body = new
        lineCount = TextList.lines(of: new.string).count
        restyle()
        selectedRange = NSRange(location: min(at.location, styled.length), length: 0)
        inputDelegate?.textDidChange(self)
        isEditing = false
        setTyping(lookByCaret)
    }

    /// On the page a line in another language turns by itself, as in a document. One that was turned
    /// by hand stays as it is until it starts otherwise.
    private func turnLines(from old: String) {
        guard body.flow != nil else { return }
        let (was, now) = (old.components(separatedBy: "\n"), body.string.components(separatedBy: "\n"))
        let same = zip(was, now).prefix { $0 == $1 }.count
        let after = zip(was.dropFirst(same).reversed(), now.dropFirst(same).reversed()).prefix { $0 == $1 }.count
        for place in same..<now.count - after {
            guard let right = TextBody.startsRightToLeft(now[place]),
                  place >= was.count - after || right != TextBody.startsRightToLeft(was[place]) else { continue }
            var line = body.lines[place] ?? TextBody.Line()
            line.rightToLeft = right == body.rightToLeft ? nil : right
            body.lines[place] = line == TextBody.Line() ? nil : line
        }
    }

    /// The letters changed. While a letter is still being composed nothing is touched.
    /// `after`: what a line that was added at the end has, when it is not as the one before it.
    func typed(after: TextBody.Line? = nil) {
        guard !isEditing, markedTextRange == nil else { return }
        asked = nil
        let old = body.string
        body.string = textStorage.string
        // The letter just typed has its look, and the end of a line has what its line had.
        let look = lookByCaret, end = textStorage.length - 1
        let line = end < 0 ? nil : textStorage.attribute(.line, at: end, effectiveRange: nil) as? TextBody.Line
        let count = TextList.lines(of: body.string).count
        body.lines = TextLayout.lines(of: textStorage, last: after ?? (count > lineCount ? line : body.lines[count - 1]) ?? TextBody.Line())
        lineCount = count
        turnLines(from: old)
        renumber()
        if sideFollows, body.code == nil, let right = TextBody.startsRightToLeft(body.string) { body.rightToLeft = right }
        readBack()
        if selectedRange.length == 0 { setTyping(after == nil ? look : TextBody.Look()) }
        onChange()
    }

    private func readBack() {
        body.string = textStorage.string
        lineCount = TextList.lines(of: body.string).count
        (body.bold, body.underlined, body.looks) = TextLayout.spans(of: textStorage)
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
            let own = body.lines[body.lines(in: edit.range).lowerBound]
            (start, end) = (moved(start, by: edit), moved(end, by: edit))
            replace(range, withText: edit.text)
            // The new letters are of the line they came into.
            let new = NSRange(location: edit.range.location, length: edit.text.utf16.count)
            if let own, NSMaxRange(new) <= textStorage.length { textStorage.addAttribute(.line, value: own, range: new) }
        }
        body.string = textStorage.string
        start = min(max(0, start), textStorage.length)
        selectedRange = NSRange(location: start, length: min(max(start, end), textStorage.length) - start)
    }

    // MARK: Code

    /// The whole text is a block of code in `language`; asked for none, it is a text again.
    func setCode(_ language: CodeLanguage?) {
        guard let language else { return change { $0.makePlain() } }
        if body.plain != body.string {
            // A formula goes back to what was typed for it.
            make([TextList.Edit(range: NSRange(location: 0, length: textStorage.length), text: body.plain)])
            readBack()
        }
        CodeLanguage.last = language
        change { $0.makeCode(language) }
        setTyping(TextBody.Look())
    }

    /// Return goes on as deep as the line is, and Tab goes one step deeper; the rest is typed as it is.
    private func takesCode(_ text: String, in range: NSRange) -> Bool {
        switch text {
        case "\n":
            make([TextList.Edit(range: range, text: body.newCodeLine(at: range.location))])
            typed()
        case "\t" where range.length == 0:
            make([TextList.Edit(range: range, text: TextBody.codeStep)])
            typed()
        case "\t": shift(1)
        default: return true
        }
        return false
    }

    /// The lines chosen go one step in, or out.
    private func shift(_ step: Int) {
        let lines = TextList.lines(of: body.string)[body.lines(in: selectedRange)]
        make(lines.reversed().map { line in
            let deep = min(TextBody.codeStep.count, line.text.prefix { $0 == " " }.count)
            return TextList.Edit(range: NSRange(location: line.start, length: step > 0 ? 0 : deep), text: step > 0 ? TextBody.codeStep : "")
        })
        typed()
    }

    /// Code is typed letter for letter, with nothing corrected, and its lines are numbered.
    private func fitCode() {
        (layoutManager as? TextGroundManager)?.counts = body.code == nil ? nil : body.size
        let exact = body.code != nil
        // Words are checked unless the settings say not to.
        spellCheckingType = exact || UserDefaults.standard.object(forKey: "text.spelling") as? Bool == false ? .no : .default
        guard exact != (autocorrectionType == .no) else { return }
        autocorrectionType = exact ? .no : .default
        (smartQuotesType, smartDashesType) = exact ? (.no, .no) : (.default, .default)
        autocapitalizationType = exact ? .none : .sentences
        if isFirstResponder { reloadInputViews() }
    }

    // MARK: Keys

    override var keyCommands: [UIKeyCommand]? {
        let out = UIKeyCommand(input: "\t", modifierFlags: .shift, action: #selector(outdent))
        out.wantsPriorityOverSystemBehavior = true
        let soft = UIKeyCommand(input: "\r", modifierFlags: .shift, action: #selector(newRow))
        soft.wantsPriorityOverSystemBehavior = true
        return [out, soft] + edges.map { step in
            let over = UIKeyCommand(input: step < 0 ? UIKeyCommand.inputUpArrow : UIKeyCommand.inputDownArrow, modifierFlags: [], action: step < 0 ? #selector(goUp) : #selector(goDown))
            over.wantsPriorityOverSystemBehavior = true
            return over
        } + (super.keyCommands ?? [])
    }

    /// Where the caret has no line more to go to: over it (-1), under it (1).
    var edges: [Int] {
        guard leave == nil, markedTextRange == nil, let at = selectedTextRange, at.isEmpty else { return [] }
        let caret = caretRect(for: at.start)
        var edges: [Int] = []
        if caret.midY <= caretRect(for: beginningOfDocument).maxY { edges.append(-1) }
        if caret.midY >= caretRect(for: endOfDocument).minY { edges.append(1) }
        return edges
    }

    @objc private func goUp() { overEdge(-1) }
    @objc private func goDown() { overEdge(1) }

    @objc private func outdent() { if let leave { leave(-1) } else if body.code != nil { shift(-1) } else { indent(by: -1) } }

    /// A new line of the same kind: in words that are quoted, and in a heading of two rows.
    @objc private func newRow() {
        make([TextList.Edit(range: selectedRange, text: "\n")])
        typed()
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(toggleBoldface), #selector(toggleItalics), #selector(toggleUnderline(_:)): true
        case #selector(pasteAndMatchStyle(_:)): board.hasStrings
        default: super.canPerformAction(action, withSender: sender)
        }
    }

    override func toggleBoldface(_ sender: Any?) { toggle(\.bold) }
    override func toggleItalics(_ sender: Any?) { toggle(\.italic) }
    override func toggleUnderline(_ sender: Any?) { toggle(\.underlined) }

    // MARK: Copied letters keep their look

    static let copied = "study.seder.notebook.text"

    override func copy(_ sender: Any?) {
        let part = body.part(selectedRange)
        guard selectedRange.length > 0, let data = try? JSONEncoder().encode(part) else { return super.copy(sender) }
        board.setItems([["public.utf8-plain-text": part.plain, Self.copied: data]])
    }

    override func cut(_ sender: Any?) {
        guard let chosen = selectedTextRange, !chosen.isEmpty else { return }
        copy(sender)
        replace(chosen, withText: "")
        typed()
    }

    override func paste(_ sender: Any?) {
        guard let text = TextBody(from: board) else { return super.paste(sender) }
        put(text)
    }

    /// Only the letters, as the ones they come among look. A formula stays one.
    override func pasteAndMatchStyle(_ sender: Any?) {
        guard var text = TextBody(from: board) ?? board.string.map({ TextBody(string: $0) }) else { return }
        let place = selectedRange.length > 0 ? own(selectedRange.location) : nextLook
        text.take(text.dressed(NSRange(location: 0, length: text.string.utf16.count)) { look in
            let formula = look.formula
            look = place
            look.formula = formula
        })
        setTyping(place)
        put(text)
    }

    /// Puts the letters of `text` where the caret is, or in the place of `range`, each with its look.
    func put(_ text: TextBody, in range: NSRange? = nil) {
        if let range { selectedRange = range }
        let text = body.code == nil ? text : TextBody(string: text.plain)
        let at = selectedRange.location
        guard let chosen = selectedTextRange else { return }
        isEditing = true
        replace(chosen, withText: text.string)
        isEditing = false
        for run in text.runs where at + run.start + run.length <= textStorage.length {
            textStorage.addAttribute(.look, value: run.look, range: NSRange(location: at + run.start, length: run.length))
        }
        typed()
    }

    // MARK: Formulas

    private static let formulaTap = "formula"

    /// A formula as a text of one letter, with the look of the letters around it.
    static func formula(_ latex: String, _ look: TextBody.Look = .init()) -> TextBody {
        var (text, look) = (TextBody(string: Formula.mark), look)
        look.formula = latex.replacingOccurrences(of: "\n", with: " ")
        text.take([TextBody.Run(start: 0, length: 1, look: look)])
        return text
    }

    /// Puts a formula where the caret is, or in the place of the one that was asked about.
    func putFormula(_ latex: String) {
        let place = asked.map { NSRange(location: $0, length: 1) }
        asked = nil
        put(Self.formula(latex, place.map(body.look) ?? nextLook), in: place)
    }

    /// What the chosen letters are, to make a formula of: `1+1=2`, or a formula that was chosen.
    var chosenLatex: String {
        let chosen = body.part(selectedRange).plain.trimmingCharacters(in: .whitespacesAndNewlines)
        return chosen.count > 2 && chosen.first == "$" && chosen.last == "$" ? String(chosen.dropFirst().dropLast()) : chosen
    }

    /// Opens the formula under `point`; false when none is there.
    @discardableResult
    func askFormula(at point: CGPoint) -> Bool {
        guard let at = formula(at: point), let latex = body.look(in: NSRange(location: at, length: 1)).formula else { return false }
        asked = at
        selectedRange = NSRange(location: at, length: 1)
        onFormula(latex)
        return true
    }

    /// The screen was closed.
    func asksNoMore() { asked = nil }

    private func formula(at point: CGPoint) -> Int? {
        TextLayout(body, width: bounds.width, dark: dark).letter(at: point).flatMap { at in
            body.look(in: NSRange(location: at, length: 1)).formula == nil ? nil : at
        }
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) { askFormula(at: tap.location(in: self)) }

    /// A finger on a formula is the formula's, and no other touch is.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        gesture.name != Self.formulaTap || formula(at: touch.location(in: self)) != nil
    }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { gesture.name == Self.formulaTap }

    // MARK: Links

    /// The chosen letters lead to `address`; with none chosen its name is put, and what is typed
    /// after it leads nowhere.
    func link(to address: String, named name: String) {
        guard selectedRange.length == 0 else { return dress { $0.link = address } }
        var (text, look) = (TextBody(string: name), nextLook)
        look.link = address
        text.take([TextBody.Run(start: 0, length: name.utf16.count, look: look)])
        put(text)
        look.link = nil
        setTyping(look)
        onChange()
    }

    // MARK: The menu over the letters

    func menu(over range: NSRange, _ suggested: [UIMenuElement]) -> UIMenu? {
        var suggested = suggested
        if board.hasStrings, !Self.has(#selector(pasteAndMatchStyle(_:)), in: suggested) {
            suggested.append(UIAction(title: "הדבקה בעיצוב של הטקסט כאן", image: UIImage.icon("doc.on.clipboard")) { [weak self] _ in self?.pasteAndMatchStyle(nil) })
        }
        if let link = body.link(at: range.location) {
            suggested.append(UIAction(title: "לפתוח את הקישור", image: UIImage.icon("link")) { [weak self] _ in self?.onLink(link) })
        }
        if range.length > 0 {
            let marked = body.look(in: range).behind != nil
            suggested.append(UIAction(title: marked ? "להסיר סימון" : "סימון", image: UIImage.icon("highlighter")) { [weak self] _ in
                self?.dress { $0.behind = marked ? nil : TextLook.marker }
            })
        }
        if body.code == nil {
            // Of the letters that were chosen, which it takes the place of, or a new one at the caret.
            suggested.append(UIAction(title: "נוסחה…", image: UIImage.icon("function")) { [weak self] _ in
                guard let self else { return }
                onFormula(chosenLatex)
            })
        }
        return UIMenu(children: suggested + readings(range))
    }

    /// Reading aloud: the chosen letters, or from the caret on; and while it reads, the way to stop.
    private func readings(_ range: NSRange) -> [UIMenuElement] {
        if ReadingAloud.isReading {
            return [UIAction(title: "לעצור את ההקראה", image: UIImage.icon("stop.fill")) { _ in ReadingAloud.stop() }]
        }
        let letters = body.string as NSString, chosen = range.length > 0
        let words = chosen ? letters.substring(with: range) : letters.substring(from: min(range.location, letters.length))
        guard words.contains(where: { $0.isLetter || $0.isNumber }) else { return [] }
        let paces = ReadingAloud.Pace.allCases.map { pace in
            UIAction(title: pace.title, state: pace == ReadingAloud.pace() ? .on : .off) { _ in ReadingAloud.keep(pace) }
        }
        let ends = ([nil] + ReadingAloud.times.map(Optional.some)).map { (minutes: Int?) in
            UIAction(title: minutes.map { "אחרי \($0) דקות" } ?? "בסוף הטקסט", state: minutes == ReadingAloud.minutes() ? .on : .off) { _ in
                ReadingAloud.keep(minutes: minutes)
            }
        }
        return [
            UIAction(title: chosen ? "הקראה" : "הקראה מכאן", image: UIImage.icon("speaker.wave.2")) { _ in ReadingAloud.read(words) },
            UIMenu(title: "מהירות ההקראה ועצירה", image: UIImage.icon("timer"), children: [
                UIMenu(title: "מהירות", options: .displayInline, children: paces),
                UIMenu(title: "ההקראה נעצרת", options: .displayInline, children: ends),
            ]),
        ]
    }

    /// Whether the system's own menu already has a row that does `action`.
    private static func has(_ action: Selector, in menus: [UIMenuElement]) -> Bool {
        menus.contains { ($0 as? UICommand)?.action == action || ($0 as? UIMenu).map { has(action, in: $0.children) } == true }
    }
}

/// Shows the text being typed as large as the page is shown, and turned as its box is. The text view
/// itself keeps its own size and stands straight: the system measures what it draws by the view's
/// frame, so of one that was itself made smaller only a part would be drawn.
final class TextStage: UIView {
    func show(_ view: UIView, at place: CGPoint, _ look: CGAffineTransform) {
        (center, transform) = (place, look)
        view.center = .zero
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        subviews.contains { $0.point(inside: convert(point, to: $0), with: event) }
    }

    /// Only the text takes a touch.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        super.hitTest(point, with: event).flatMap { $0 === self ? nil : $0 }
    }
}
