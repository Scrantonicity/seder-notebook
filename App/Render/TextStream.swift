import UIKit

/// The text that is typed straight on the page, as in a document. Each page has one of its own, and
/// what passes a page's end goes on in the next one's: so a page is whole by itself, and can be
/// moved, copied, exported or deleted alone.
///
/// Two of them are one text only while the second says it goes on from the first (`TextBody.Flow`)
/// and lies on the page right after it. When a page between them is moved or deleted, both stay as
/// they are and nothing is pulled across; put back, they go on from one another again.
nonisolated enum TextStream {
    /// Between the page's edges and the letters.
    static let margin: CGFloat = 40

    static func room(on page: CGSize) -> CGRect { CGRect(origin: .zero, size: page).insetBy(dx: margin, dy: margin) }

    /// The page's own text. A second one that came from elsewhere is a text like any other.
    static func text(in elements: [PageElement]) -> PageElement? { elements.first { $0.text?.flow != nil } }

    /// The page with `text` as its own, under all that lies on it; nil takes it away.
    static func put(_ text: PageElement?, in elements: [PageElement]) -> [PageElement] {
        guard let at = elements.firstIndex(where: { $0.text?.flow != nil }) else {
            guard var text else { return elements }
            text.z = (elements.map(\.z).min() ?? 1) - 1
            return [text] + elements
        }
        var elements = elements
        guard var text else {
            elements.remove(at: at)
            return elements
        }
        text.z = elements[at].z
        elements[at] = text
        return elements
    }

    // MARK: What stays, and what goes on

    struct Poured: Equatable { var here: TextBody, rest: TextBody }

    /// What of `text` stays on its page, and what the text of the page after becomes. `next`: the
    /// one that goes on from it. Nil: nothing moves.
    static func pour(_ text: TextBody, next: TextBody?, in room: CGSize) -> Poured? {
        let length = text.string.utf16.count
        // Most keys move nothing: the page is full, and the next one's first word has no room on it.
        // One layout of this page says both.
        if let next, !next.string.isEmpty, cut(joined(text, part(of: next, NSRange(location: 0, length: 300))), in: room) == length {
            return counted(text, next)
        }
        if let cut = cut(text, in: room) {
            guard cut < length else { return counted(text, next) }
            let (here, over) = split(text, at: cut)
            return Poured(here: here, rest: numbered(joined(over, next), after: here))
        }
        guard let next, !next.string.isEmpty else { return nil }
        let all = joined(text, next)
        guard let cut = cut(all, in: room), cut < all.string.utf16.count else {
            var rest = next
            (rest.string, rest.bold, rest.underlined, rest.looks, rest.lines) = ("", [], [], [], [:])
            return Poured(here: all, rest: rest)
        }
        // Below its own length too: a word that grew together over the end goes on whole.
        guard cut != length else { return counted(text, next) }
        let (here, rest) = split(all, at: cut)
        return Poured(here: here, rest: numbered(rest, after: here))
    }

    /// The page's end is looked for in a part somewhat longer than most pages, then in longer ones:
    /// a long text would be laid out whole for each page it goes over. An end near that of the part
    /// says nothing, since its last words may lie otherwise when more follow.
    static func cut(_ text: TextBody, in room: CGSize) -> Int? {
        let length = text.string.utf16.count
        var some = 4_000
        while some < length {
            if let cut = TextLayout(part(of: text, NSRange(location: 0, length: some)), width: room.width).cut(at: room.height), cut < some - 1_000 { return cut }
            some *= 4
        }
        return length == 0 ? nil : TextLayout(text, width: room.width).cut(at: room.height)
    }

    /// Nothing moves, but a list on the next page may count from another number now.
    private static func counted(_ text: TextBody, _ next: TextBody?) -> Poured? {
        guard let next else { return nil }
        let rest = numbered(next, after: text)
        return rest == next ? nil : Poured(here: text, rest: rest)
    }

    // MARK: Two texts, and one

    /// `text.part(range)`, which asks once and not for every line of a long text what lines the range has.
    private static func part(of text: TextBody, _ range: NSRange) -> TextBody {
        var plain = text
        plain.lines = [:]
        var part = plain.part(range)
        let inside = text.lines(in: NSIntersectionRange(range, NSRange(location: 0, length: text.string.utf16.count)))
        for (place, line) in text.lines where inside.contains(place) { part.lines[place - inside.lowerBound] = line }
        return part
    }

    /// The text up to the letter at `cut`, and from it on.
    static func split(_ text: TextBody, at cut: Int) -> (TextBody, TextBody) {
        let all = text.string.utf16.count
        var rest = part(of: text, NSRange(location: cut, length: all - cut))
        // The empty line after the last end has no letter to carry what it has.
        if text.string.hasSuffix("\n") {
            rest.lines[TextList.lines(of: rest.string).count - 1] = text.lines[TextList.lines(of: text.string).count - 1]
        }
        return (part(of: text, NSRange(location: 0, length: cut)), rest)
    }

    /// `second` right after `first`, every letter and line of it looking as it did.
    static func joined(_ first: TextBody, _ second: TextBody?) -> TextBody {
        guard let second, !second.string.isEmpty else { return first }
        guard !first.string.isEmpty else {
            var text = second
            (text.flow, text.around) = (first.flow, first.around)
            return text
        }
        let rest = said(second, in: first), start = first.string.utf16.count
        var text = first
        text.string += rest.string
        text.take(first.runs + rest.runs.map { TextBody.Run(start: $0.start + start, length: $0.length, look: $0.look) })
        text.lines = lines(of: first, then: rest)
        return text
    }

    /// The lines of two texts that become one: at the seam that of the first, unless it is empty.
    private static func lines(of first: TextBody, then second: TextBody) -> [Int: TextBody.Line] {
        let own = TextList.lines(of: first.string), seam = own.count - 1
        var lines = first.lines.filter { $0.key <= seam }
        if own[seam].text.isEmpty { lines[seam] = second.lines[0] }
        for (place, line) in second.lines where place > 0 { lines[seam + place] = line }
        return lines
    }

    /// `other` with what `text` has otherwise said of its letters and lines, so it looks the same in there.
    private static func said(_ other: TextBody, in text: TextBody) -> TextBody {
        guard (other.size, other.colour, other.font) != (text.size, text.colour, text.font)
            || other.rightToLeft != text.rightToLeft || other.alignment != text.alignment else { return other }
        var said = other
        for (place, line) in TextList.lines(of: other.string).enumerated() {
            var own = other.lines[place] ?? TextBody.Line()
            let size = other.size(of: own)
            said.take(said.dressed(NSRange(location: line.start, length: line.text.utf16.count)) { look in
                if look.size == nil, size != text.size(of: own) { look.size = size }
                if look.colour == nil, look.link == nil, other.colour != text.colour { look.colour = other.colour }
                if look.font == nil, other.font != text.font { look.font = other.font ?? "" }
            })
            guard other.rightToLeft != text.rightToLeft || other.alignment != text.alignment else { continue }
            let lies = own.alignment ?? (own.rightToLeft == nil ? other.alignment : nil)
            (own.rightToLeft, own.alignment) = (own.rightToLeft ?? other.rightToLeft, lies)
            said.lines[place] = own
        }
        return said
    }

    /// `rest`, that came over a page's end, in front of a text that was there by itself: on lines of its own.
    static func inFront(_ rest: TextBody, of own: TextBody) -> TextBody {
        guard !own.string.isEmpty else { return rest }
        var rest = rest
        if !rest.string.hasSuffix("\n") { rest.string += "\n" }
        return joined(rest, own)
    }

    /// Without the empty lines at its end: a tap below the text puts them there, and nothing was typed on them.
    static func trimmed(_ text: TextBody) -> TextBody {
        let string = text.string as NSString
        var end = string.length
        while end > 0, string.character(at: end - 1) == 10 { end -= 1 }
        return end == string.length ? text : text.part(NSRange(location: 0, length: end))
    }

    // MARK: Lists that go on over a page's end

    /// `rest` with its numbers counting on from `before`.
    static func numbered(_ rest: TextBody, after before: TextBody) -> TextBody {
        let start = before.string.utf16.count
        let levels = lines(of: before, then: rest).mapValues(\.indent)
        return TextList.renumbering(before.string + rest.string, levels: levels).filter { $0.range.location >= start }.reduce(rest) { text, edit in
            making(TextList.Edit(range: NSRange(location: edit.range.location - start, length: edit.range.length), text: edit.text), in: text)
        }
    }

    /// `text` with one mark of a list written anew; what stood on it stands on the new one.
    private static func making(_ edit: TextList.Edit, in text: TextBody) -> TextBody {
        let end = NSMaxRange(edit.range), new = edit.text.utf16.count
        func moved(_ at: Int) -> Int { at >= end ? at - edit.range.length + new : min(at, edit.range.location + new) }
        var made = text
        made.string = (text.string as NSString).replacingCharacters(in: edit.range, with: edit.text)
        made.take(text.runs.compactMap { run in
            let from = moved(run.start), to = moved(run.start + run.length)
            return to > from ? TextBody.Run(start: from, length: to - from, look: run.look) : nil
        })
        return made
    }

    // MARK: Lines that are taken out

    /// What of `text` is taken by who takes the lines `isTaken` says, as they lie in `width`, with all
    /// between them: those lines, where they begin, and what stays. An empty line stays in the place
    /// of each, so nothing else on the page moves.
    static func taking(from text: TextBody, width: CGFloat, where isTaken: (CGRect) -> Bool) -> (lines: TextBody, top: CGFloat, rest: TextBody)? {
        let string = text.string as NSString, rows = TextLayout(text, width: width).rows
        let taken = rows.indices.filter { !string.substring(with: rows[$0].letters).allSatisfy(\.isWhitespace) && isTaken(rows[$0].box) }
        guard var first = taken.first, var last = taken.last else { return nil }
        // A picture may part a line in two: whole lines are taken.
        while first > 0, rows[first].box.minY < rows[first - 1].box.midY { first -= 1 }
        while last + 1 < rows.count, rows[last + 1].box.minY < rows[last].box.midY { last += 1 }
        let from = rows[first].letters.location, to = NSMaxRange(rows[last].letters)
        let within = from > 0 && string.character(at: from - 1) != 10, ends = string.character(at: to - 1) == 10
        let lines = text.part(NSRange(location: from, length: to - from - (ends ? 1 : 0)))

        // Each empty line is as high as the one that was there.
        var places: [Int] = []
        for row in first...last where places.isEmpty || rows[row].box.minY >= rows[row - 1].box.midY { places.append(rows[row].letters.location) }
        if within { places.insert(from - 1, at: 0) } // the end of the line it went on from
        if to == string.length, !ends { places.removeLast() }
        var empty = text.part(NSRange(location: 0, length: 0))
        empty.string = String(repeating: "\n", count: places.count)
        empty.take(places.enumerated().map { i, at in
            let look = text.look(in: NSRange(location: at, length: 1))
            return TextBody.Run(start: i, length: 1, look: TextBody.Look(size: look.size, font: look.font))
        })
        empty.lines = [:]
        for (i, at) in places.enumerated() {
            guard let line = text.lines[text.lines(in: NSRange(location: at, length: 0)).lowerBound] else { continue }
            empty.lines[i] = TextBody.Line(style: line.style == .quote || line.style == .code ? nil : line.style, spacing: line.spacing, rightToLeft: line.rightToLeft)
        }
        let before = text.part(NSRange(location: 0, length: from))
        return (lines, rows[first].box.minY, joined(joined(before, empty), to == string.length ? nil : split(text, at: to).1))
    }

    // MARK: A tap below the last line

    /// The text with as many empty lines after it as bring the caret to the height `y` of its room.
    static func reaching(_ y: CGFloat, _ text: TextBody, in room: CGSize) -> TextBody {
        let row = TextLayout.font(text).lineHeight, bottom = text.string.isEmpty ? 0 : TextLayout(text, width: room.width).height
        // The line an empty text has is there already; after letters the first new one starts under them.
        let wanted = text.string.isEmpty ? y / row : (y - bottom) / row + (y > bottom ? 1 : 0)
        let most = (room.height - bottom) / row - (text.string.isEmpty ? 1 : 0)
        var text = text
        text.string += String(repeating: "\n", count: max(0, Int(min(wanted, most))))
        return text
    }
}
