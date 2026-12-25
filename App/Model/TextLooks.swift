import CoreGraphics
import Foundation

// How the parts of one text look: some of its letters, some of its lines, and the box around it.
// All of it is beside the letters and never in place of them, so a build that does not know a
// look still has the text.

nonisolated extension TextBody {
    /// What some of the letters have that the rest of the text has not. In the file bold and
    /// underlined letters are where they always were (`bold`, `underlined`), and the rest is in `looks`.
    struct Look: Hashable, Sendable {
        enum Script: String, Codable, Sendable { case above, below }

        var bold = false
        var underlined = false
        var italic = false
        var struck = false
        /// Letters of code within a line: each as wide as the other, on a quiet ground.
        var code = false
        var script: Script?
        /// The colour behind the letters.
        var behind: [CGFloat]?
        /// Nil in these three: as the text's own.
        var colour: [CGFloat]?
        var size: CGFloat?
        var font: String?
        /// Where the letters lead; empty: to what they say, an address or a number.
        var link: String?
        /// The letter is a formula, and this is what was typed for it (`TextFormulas`).
        var formula: String?

        /// Without what the file keeps elsewhere.
        var rest: Look {
            var rest = self
            (rest.bold, rest.underlined) = (false, false)
            return rest
        }
    }

    /// A run of letters with one look, in UTF-16.
    struct Run: Hashable, Sendable {
        var start: Int, length: Int, look: Look
    }

    /// What a line (a paragraph) has that the rest of the text has not.
    struct Line: Hashable, Sendable {
        enum Style: String, Codable, CaseIterable, Sendable {
            case title, heading, subheading, caption, quote, code
            /// In the first row of a table; not one that a student gives a line.
            case header
            static let allCases: [Style] = [.title, .heading, .subheading, .caption, .quote, .code]
        }

        var style: Style?
        /// How many steps it stands in from the side it starts at.
        var indent = 0
        /// How far apart its rows lie: 1, 1.5 or 2.
        var spacing: CGFloat?
        /// Nil in these two: as the text's own.
        var rightToLeft: Bool?
        var alignment: Alignment?

        static let step: CGFloat = 28
        static let deepest = 8
        static let spacings: [CGFloat] = [1, 1.5, 2]
    }

    /// What lies under a text in a box of its own: a colour, and lines as paper has them.
    struct Ground: Codable, Hashable, Sendable {
        enum Pattern: String, Codable, CaseIterable, Sendable { case lines, grid, dots }

        /// Nil: the page shows through.
        var colour: [CGFloat]?
        var pattern: Pattern?
        /// Whether its corners are sharp. Nil: round.
        var square: Bool?

        /// With neither a colour nor lines there is no ground, whatever its corners are.
        var isBlank: Bool { colour == nil && pattern == nil }
    }

    /// Changes what lies under the text; a ground with nothing to see is none.
    mutating func changeGround(_ edit: (inout Ground) -> Void) {
        var new = ground ?? Ground()
        edit(&new)
        ground = new.isBlank ? nil : new
    }

    static let presetSizes: [CGFloat] = [4, 8, 10, 12, 14, 18, 24, 36, 48, 64, 72, 96, 144]

    /// How large the letters of a line are by its style, in whole points.
    func size(of line: Line) -> CGFloat { (size * (line.style?.scale ?? 1)).rounded() }

    // MARK: The letters

    /// The runs that differ from a plain letter, each with all it has, from the first to the last.
    var runs: [Run] {
        let length = string.utf16.count
        let bold = Self.ranges(bold, in: length), underlined = Self.ranges(underlined, in: length)
        let looks = looks.compactMap { run in Self.ranges([Span(start: run.start, length: run.length)], in: length).first.map { ($0, run.look) } }
        guard !bold.isEmpty || !underlined.isEmpty || !looks.isEmpty else { return [] }
        let ends = Set((bold + underlined + looks.map(\.0)).flatMap { [$0.location, NSMaxRange($0)] }).sorted()
        return zip(ends, ends.dropFirst()).compactMap { start, end in
            var look = looks.first { NSLocationInRange(start, $0.0) }?.1 ?? Look()
            look.bold = bold.contains { NSLocationInRange(start, $0) }
            look.underlined = underlined.contains { NSLocationInRange(start, $0) }
            return look == Look() ? nil : Run(start: start, length: end - start, look: look)
        }
    }

    /// Takes `runs`, in their order, as all that the letters have. Runs of one look that touch are one.
    mutating func take(_ runs: [Run]) {
        func joined(_ parts: [(Int, Int)]) -> [Span] {
            parts.reduce(into: []) { spans, part in
                if let last = spans.last, last.start + last.length == part.0 { spans[spans.count - 1].length += part.1 } else {
                    spans.append(Span(start: part.0, length: part.1))
                }
            }
        }
        bold = joined(runs.filter(\.look.bold).map { ($0.start, $0.length) })
        underlined = joined(runs.filter(\.look.underlined).map { ($0.start, $0.length) })
        looks = runs.reduce(into: []) { looks, run in
            let rest = run.look.rest
            guard rest != Look() else { return }
            if let last = looks.last, last.start + last.length == run.start, last.look == rest { looks[looks.count - 1].length += run.length } else {
                looks.append(Run(start: run.start, length: run.length, look: rest))
            }
        }
    }

    /// The look of the letters in `range`: what they all have, and of size, colour and the like the first one's.
    func look(in range: NSRange) -> Look {
        let runs = runs.filter { $0.start < NSMaxRange(range) && $0.start + $0.length > range.location }
        guard var look = runs.first, look.start <= range.location else { return Look() }
        let whole = runs.reduce(0) { $0 + min($1.start + $1.length, NSMaxRange(range)) - max($1.start, range.location) } == range.length
        look.look.bold = whole && runs.allSatisfy(\.look.bold)
        look.look.underlined = whole && runs.allSatisfy(\.look.underlined)
        look.look.italic = whole && runs.allSatisfy(\.look.italic)
        look.look.struck = whole && runs.allSatisfy(\.look.struck)
        look.look.code = whole && runs.allSatisfy(\.look.code)
        return look.look
    }

    /// The text without its letters: the ground they lie on, for whoever shows the two apart.
    var withoutLetters: TextBody {
        var body = self
        (body.string, body.bold, body.underlined, body.looks, body.lines) = ("", [], [], [], [:])
        return body
    }

    /// The same letters in their places, seen by nobody.
    var unseen: TextBody {
        let clear: [CGFloat] = [0, 0, 0, 0]
        var body = self
        body.colour = clear
        body.take(runs.map { run in
            var run = run
            (run.look.colour, run.look.behind) = (clear, clear)
            return run
        })
        return body
    }

    /// The text with all its letters in one colour, those that had their own too.
    func coloured(_ colour: [CGFloat]) -> TextBody {
        var body = self
        body.colour = colour
        body.take(runs.compactMap { run in
            var run = run
            run.look.colour = nil
            return run.look == Look() ? nil : run
        })
        if let table { body.set(.table(table.coloured(colour))) }
        return body
    }

    /// The text with all its letters made larger or smaller.
    func scaled(by part: CGFloat) -> TextBody {
        var body = self
        body.size = max(1, size * part)
        body.looks = looks.map { run in
            var run = run
            run.look.size = run.look.size.map { $0 * part }
            return run
        }
        if let table { body.set(.table(table.scaled(by: part))) }
        return body
    }

    /// Addresses, numbers and dates among the letters lead where they say. What a student linked stays.
    mutating func findLinks() {
        var runs = runs.compactMap { run -> Run? in
            guard run.look.link == "" else { return run }
            var run = run
            run.look.link = nil
            return run.look == Look() ? nil : run
        }
        for found in Self.places(in: string) where !runs.contains(where: { $0.look.link != nil && NSIntersectionRange(NSRange(location: $0.start, length: $0.length), found).length > 0 }) {
            var body = self
            body.take(runs)
            runs = body.dressed(found) { $0.link = "" }
        }
        take(runs)
    }

    /// The runs once `edit` was made to every letter of `range`.
    func dressed(_ range: NSRange, _ edit: (inout Look) -> Void) -> [Run] {
        guard range.length > 0 else { return runs }
        var made: [Run] = [], at = range.location
        let end = NSMaxRange(range)
        func add(_ start: Int, _ stop: Int, _ look: Look) {
            if stop > start, look != Look() { made.append(Run(start: start, length: stop - start, look: look)) }
        }
        func edited(_ look: Look) -> Look {
            var look = look
            edit(&look)
            return look
        }
        for run in runs {
            let stop = run.start + run.length
            add(run.start, min(stop, range.location), run.look)
            let (from, to) = (max(run.start, range.location), min(stop, end))
            if from < to {
                add(at, from, edited(Look()))
                add(from, to, edited(run.look))
                at = to
            }
            if run.start >= end, at < end {
                add(at, end, edited(Look()))
                at = end
            }
            add(max(run.start, end), stop, run.look)
        }
        add(at, end, edited(Look()))
        return made.sorted { $0.start < $1.start }
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType([.link, .phoneNumber, .date, .address]).rawValue)

    static func places(in string: String) -> [NSRange] {
        detector?.matches(in: string, range: NSRange(location: 0, length: string.utf16.count)).map(\.range) ?? []
    }

    /// Where the letters at `index` lead, if they do.
    func link(at index: Int) -> URL? {
        guard let run = runs.first(where: { $0.look.link != nil && NSLocationInRange(index, NSRange(location: $0.start, length: $0.length)) }),
              let link = run.look.link else { return nil }
        if !link.isEmpty { return URL(string: link) }
        let found = Self.detector?.matches(in: string, range: NSRange(location: 0, length: string.utf16.count)).first { NSLocationInRange(index, $0.range) }
        if let url = found?.url { return url }
        if let number = found?.phoneNumber { return URL(string: "tel:" + number.filter { $0.isNumber || $0 == "+" }) }
        if let date = found?.date { return URL(string: "calshow:\(Int(date.timeIntervalSinceReferenceDate))") }
        if found?.addressComponents != nil, let found {
            var maps = URLComponents(string: "maps://")
            maps?.queryItems = [URLQueryItem(name: "q", value: (string as NSString).substring(with: found.range))]
            return maps?.url
        }
        return nil
    }

    // MARK: The lines

    /// The lines that `selection` touches, by their number.
    func lines(in selection: NSRange) -> ClosedRange<Int> {
        let all = TextList.lines(of: string)
        let first = all.lastIndex { $0.start <= selection.location } ?? 0
        let last = selection.length == 0 ? first : all.lastIndex { $0.start < NSMaxRange(selection) } ?? first
        return first...max(first, last)
    }

    /// How many words are typed; the marks of a list are none.
    var words: Int {
        string.split(whereSeparator: \.isWhitespace).filter { $0.contains { $0.isLetter || $0.isNumber } }.count
    }
}

nonisolated extension TextBody.Line.Style {
    /// Its letters beside the text's own.
    var scale: CGFloat {
        switch self {
        case .title: 1.8
        case .heading: 1.4
        case .subheading: 1.2
        case .caption: 0.75
        case .quote, .header: 1
        case .code: 0.9
        }
    }

    var isBold: Bool { [.title, .heading, .subheading, .header].contains(self) }

    /// Whether the line after it is one of the same: a heading is one line.
    var goesOn: Bool { self == .code || self == .header }
}

// MARK: - In the file: what is not there is not written

nonisolated extension TextBody.Run: Codable {
    private enum CodingKeys: String, CodingKey { case start, length, italic, struck, code, script, behind, colour, size, font, link }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        start = try values.decode(Int.self, forKey: .start)
        length = try values.decode(Int.self, forKey: .length)
        look = TextBody.Look()
        look.italic = try values.decodeIfPresent(Bool.self, forKey: .italic) ?? false
        look.struck = try values.decodeIfPresent(Bool.self, forKey: .struck) ?? false
        look.code = try values.decodeIfPresent(Bool.self, forKey: .code) ?? false
        look.script = try? values.decodeIfPresent(TextBody.Look.Script.self, forKey: .script)
        look.behind = try values.decodeIfPresent([CGFloat].self, forKey: .behind)
        look.colour = try values.decodeIfPresent([CGFloat].self, forKey: .colour)
        look.size = try values.decodeIfPresent(CGFloat.self, forKey: .size)
        look.font = try values.decodeIfPresent(String.self, forKey: .font)
        look.link = try values.decodeIfPresent(String.self, forKey: .link)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(start, forKey: .start)
        try values.encode(length, forKey: .length)
        if look.italic { try values.encode(true, forKey: .italic) }
        if look.struck { try values.encode(true, forKey: .struck) }
        if look.code { try values.encode(true, forKey: .code) }
        try values.encodeIfPresent(look.script, forKey: .script)
        try values.encodeIfPresent(look.behind, forKey: .behind)
        try values.encodeIfPresent(look.colour, forKey: .colour)
        try values.encodeIfPresent(look.size, forKey: .size)
        try values.encodeIfPresent(look.font, forKey: .font)
        try values.encodeIfPresent(look.link, forKey: .link)
    }
}

nonisolated extension TextBody.Line: Codable {
    private enum CodingKeys: String, CodingKey { case style, indent, spacing, rightToLeft, alignment }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        style = try? values.decodeIfPresent(Style.self, forKey: .style) // one of a later build: a plain line
        indent = min(max(0, try values.decodeIfPresent(Int.self, forKey: .indent) ?? 0), Self.deepest)
        spacing = try values.decodeIfPresent(CGFloat.self, forKey: .spacing)
        rightToLeft = try values.decodeIfPresent(Bool.self, forKey: .rightToLeft)
        alignment = try? values.decodeIfPresent(TextBody.Alignment.self, forKey: .alignment)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encodeIfPresent(style, forKey: .style)
        if indent != 0 { try values.encode(indent, forKey: .indent) }
        try values.encodeIfPresent(spacing, forKey: .spacing)
        try values.encodeIfPresent(rightToLeft, forKey: .rightToLeft)
        try values.encodeIfPresent(alignment, forKey: .alignment)
    }
}

// MARK: - What a student saved

/// The letters of a text, as a student saved them to have again: up to three.
nonisolated struct SavedTextStyle: Codable, Hashable, Sendable {
    var size: CGFloat
    var colour: [CGFloat]
    var font: String?
    var bold = false, italic = false, underlined = false

    static let most = 3
    private static let key = "text.saved"

    static func all(_ settings: UserDefaults) -> [SavedTextStyle] {
        settings.data(forKey: key).flatMap { try? JSONDecoder().decode([SavedTextStyle].self, from: $0) } ?? []
    }

    static func keep(_ styles: [SavedTextStyle], _ settings: UserDefaults) {
        settings.set(try? JSONEncoder().encode(Array(styles.prefix(most))), forKey: key)
    }
}
