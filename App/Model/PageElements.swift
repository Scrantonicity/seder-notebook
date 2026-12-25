import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Something the student put on a page that is not ink: typed text (a sticky note is one, with a
/// colour under it), or a picture. A page's elements are kept in `<notebook>/<page>.elements.json`, beside its ink, and are drawn with
/// the page's paper, under the ink, so they can be written on.
///
/// A plain value with no actor of its own, as a page is: pages are also drawn off the main actor.
nonisolated struct PageElement: Codable, Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case text(TextBody), picture(PictureBody), shape(ShapeBody), tape(TapeBody)
        /// A kind this build does not know, as a later one wrote it: never shown, never touched,
        /// and written back with its page as it was.
        case unknown([String: JSONValue])
    }

    let id: UUID
    /// Where it sits, in the page's own points, before it is turned.
    var frame: CGRect
    var kind: Kind
    /// Its place in the pile: a higher one is drawn over a lower. All of them lie under the ink.
    var z: Int
    /// How far it is turned around its middle, clockwise, in degrees.
    var angle: CGFloat
    /// It stays as it is until the student unlocks it.
    var locked: Bool

    init(id: UUID = UUID(), frame: CGRect, kind: Kind, z: Int = 0, angle: CGFloat = 0, locked: Bool = false) {
        (self.id, self.frame, self.kind, self.z, self.angle, self.locked) = (id, frame, kind, z, angle, locked)
    }

    /// In the file an element is `{"id", "frame", "z"}` and its body under the name of its
    /// kind: `"text"`, `"picture"`, `"shape"` or `"tape"`. What it is not (turned, locked) is
    /// not written.
    private enum CodingKeys: String, CodingKey { case id, frame, z, angle, locked, text, picture, shape, tape }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        frame = try values.decode(CGRect.self, forKey: .frame)
        z = try values.decodeIfPresent(Int.self, forKey: .z) ?? 0
        angle = try values.decodeIfPresent(CGFloat.self, forKey: .angle) ?? 0
        locked = try values.decodeIfPresent(Bool.self, forKey: .locked) ?? false
        if let text = try values.decodeIfPresent(TextBody.self, forKey: .text) {
            kind = .text(text)
        } else if values.contains(.picture) {
            kind = .picture(try values.decode(PictureBody.self, forKey: .picture))
        } else if let shape = try? values.decode(ShapeBody.self, forKey: .shape) {
            kind = .shape(shape)
        } else if let tape = try? values.decode(TapeBody.self, forKey: .tape) {
            kind = .tape(tape)
        } else {
            // Also a figure of a form this build has not got.
            kind = .unknown(try [String: JSONValue](from: decoder))
        }
    }

    func encode(to encoder: Encoder) throws {
        if case .unknown(var whole) = kind {
            whole[CodingKeys.z.rawValue] = .number(Double(z))
            return try whole.encode(to: encoder)
        }
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(frame, forKey: .frame)
        try values.encode(z, forKey: .z)
        if angle != 0 { try values.encode(angle, forKey: .angle) }
        if locked { try values.encode(locked, forKey: .locked) }
        switch kind {
        case .text(let text): try values.encode(text, forKey: .text)
        case .picture(let picture): try values.encode(picture, forKey: .picture)
        case .shape(let shape): try values.encode(shape, forKey: .shape)
        case .tape(let tape): try values.encode(tape, forKey: .tape)
        case .unknown: break
        }
    }

    /// Written by hand: a rectangle is Hashable only from iPadOS 18, and a synthesised hash
    /// over it compiles for 17 and fails there at run time.
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(z)
        hasher.combine(kind)
        hasher.combine(locked)
        for value in [frame.minX, frame.minY, frame.width, frame.height, angle] { hasher.combine(value) }
    }

    /// The picture's file, when the element is a picture.
    var pictureFile: String? {
        if case .picture(let picture) = kind { picture.file } else { nil }
    }

    /// The text, when the element is one.
    var text: TextBody? {
        if case .text(let text) = kind { text } else { nil }
    }

    var isNote: Bool { text?.note != nil }

    /// The letters on it: a text's own, or those inside a figure. A measurement tells its number,
    /// which is nobody's to write.
    var letters: TextBody? {
        get { text ?? shape.flatMap { $0.told(in: frame) ?? $0.text } }
        set {
            switch kind {
            case .text: if let newValue { kind = .text(newValue) }
            case .shape(var shape):
                guard shape.measure == nil else { return }
                shape.text = newValue
                kind = .shape(shape)
            case .picture, .tape, .unknown: break
            }
        }
    }

    /// Whether letters can be typed on it.
    var takesLetters: Bool { text != nil || shape != nil && shape?.measure == nil }

    /// A measurement that was hidden with the others: not drawn, and not found by a hand.
    var isHidden: Bool { shape?.measure?.hidden == true }

    /// Whether something of it lies under its letters: a note's paper, the ground of a box, a figure.
    var hasGround: Bool { (text?.padding ?? 0) > 0 || shape != nil }

    /// Where its letters are set, before it is turned. Those of a figure or a line stand in the middle of it.
    var room: CGRect {
        if let shape { return shape.room(in: frame) }
        let padding = text?.padding ?? 0
        return CGRect(x: frame.minX + padding, y: frame.minY + padding, width: max(1, frame.width - 2 * padding), height: max(1, frame.height - 2 * padding))
    }

    /// How high it is with letters `lines` high on it: a text as high as they are, a note or a
    /// figure `least` or as much more as they need.
    func height(ofLines lines: CGFloat, least: CGFloat) -> CGFloat {
        if let text { return max(text.note == nil ? 0 : least, lines + 2 * text.padding) }
        // A line is where its ends are, however much is written on it.
        return shape?.isLine == true || shape?.measure != nil ? frame.height : max(least, lines * frame.height / room.height)
    }

    /// The figure or the line, when the element is one.
    var shape: ShapeBody? {
        if case .shape(let shape) = kind { shape } else { nil }
    }

    /// The strip that covers part of the page, when the element is one.
    var tape: TapeBody? {
        if case .tape(let tape) = kind { tape } else { nil }
    }

    /// Whether a line can hold on to it.
    var canBeHeld: Bool {
        switch kind {
        case .text(let text): text.flow == nil
        case .picture: true
        case .shape(let shape): !shape.isLine
        case .tape, .unknown: false
        }
    }

    /// The element as it is on a page whose things were all made smaller: its letters and its lines too.
    func smaller(by part: CGFloat, _ transform: CGAffineTransform) -> PageElement {
        var element = self
        element.frame = frame.applying(transform)
        switch kind {
        case .shape(var shape):
            shape.width *= part
            shape.measure?.metres /= Double(part) // as long in truth as it was
            shape.cuts = shape.cuts?.map { ShapeBody.Cut(way: $0.way, width: $0.width * part) }
            element.kind = .shape(shape)
        case .tape(var tape):
            tape.width *= part
            element.kind = .tape(tape)
        case .text, .picture, .unknown: break
        }
        element.letters = element.letters?.scaled(by: part)
        return element
    }

    /// Whether this build knows what it is. What it does not know cannot be tapped or read aloud.
    var isKnown: Bool {
        if case .unknown = kind { false } else { true }
    }

    /// Where a picture of `size` lands on a page: 0.6 of the page's width, at its own
    /// proportions, around `centre`, and wholly on the page (a tall picture is made lower, not
    /// cut).
    static func landing(pictureOf size: CGSize, centre: CGPoint, page: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        let endless = page.isEndless, page = page.sheet
        var width = page.width * 0.6
        var height = width * size.height / size.width
        if height > page.height {
            (width, height) = (page.height * size.width / size.height, page.height)
        }
        if endless { return CGRect(x: centre.x - width / 2, y: centre.y - height / 2, width: width, height: height) }
        let x = min(max(0, centre.x - width / 2), page.width - width)
        let y = min(max(0, centre.y - height / 2), page.height - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

/// Typed text. `colour` is red, green, blue and alpha as the tool picker gives a colour: as it
/// looks on light paper. On dark paper it is turned as ink is (`PageImage`).
///
/// A list has nothing of its own here: its marks are letters of the string (`TextList`), so a
/// text copied to another place, or found by a search, still has them.
nonisolated struct TextBody: Codable, Hashable, Sendable {
    /// Where the lines lie in their box.
    enum Alignment: String, Codable, CaseIterable, Sendable { case right, middle, left }
    /// The ground of a sticky note.
    enum Note: String, Codable, CaseIterable, Sendable {
        case yellow, orange, pink, purple, blue, turquoise, green

        /// Its nearest among the first four, for a build that knows no other and would not open the page.
        var plain: Note {
            switch self {
            case .yellow, .orange: .yellow
            case .pink, .purple: .pink
            case .blue, .turquoise: .blue
            case .green: .green
            }
        }
    }
    /// Some of the letters: from which, and how many, in UTF-16.
    struct Span: Codable, Hashable, Sendable { var start: Int, length: Int }
    /// A place its lines go round, from the corner of the letters' room.
    struct Gap: Codable, Hashable, Sendable { var x, y, width, height: CGFloat }

    var string: String
    /// The letters' size, in the page's points.
    var size: CGFloat
    var colour: [CGFloat]
    /// The side the lines start at. Chosen by the first letter typed, and by the student after.
    var rightToLeft: Bool
    /// Nil: at the side the lines start at.
    var alignment: Alignment?
    var bold: [Span] = []
    var underlined: [Span] = []
    /// Nil: letters on the page itself.
    var note: Note?
    /// What some letters, some lines and the box have beyond that (`TextLooks`).
    var looks: [Run] = []
    var lines: [Int: Line] = [:]
    var font: String?
    var ground: Ground?
    /// Nil: lines of letters. Else what they say is drawn as a table and the like (`TextBlocks`).
    var block: Block?
    /// Where pictures lie that its lines go round (`TextFlow`). Nil: nowhere.
    var around: [Gap]?
    /// The page's own text, typed straight on it (`TextStream`). A build that does not know the
    /// mark shows a text like any other, and nothing of it is missing there.
    struct Flow: Codable, Hashable, Sendable {
        /// The text on the page before that this one goes on from. Nil: it starts here.
        var after: UUID?
    }
    var flow: Flow?

    /// The sizes the student goes through.
    static let sizes: [CGFloat] = [4, 8, 10, 12, 14, 16, 18, 22, 24, 26, 32, 36, 40, 48, 52, 64, 72, 96, 144]
    static let size: CGFloat = 22
    static let black: [CGFloat] = [0, 0, 0, 1]
    /// Between a note's edge and its letters, and how large a new note is.
    static let notePadding: CGFloat = 14
    static let noteSide: CGFloat = 200

    init(string: String, size: CGFloat = TextBody.size, colour: [CGFloat] = TextBody.black, rightToLeft: Bool? = nil, note: Note? = nil) {
        (self.string, self.size, self.colour, self.note) = (string, size, colour, note)
        self.rightToLeft = rightToLeft ?? TextBody.startsRightToLeft(string) ?? true
    }

    /// Between the box's edge and the letters.
    var padding: CGFloat { note == nil && ground == nil ? 0 : Self.notePadding }

    private enum CodingKeys: String, CodingKey { case string, size, colour, rightToLeft, alignment, bold, underlined, note, tone, looks, lines, font, ground, block, formulas, around, flow }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        string = try values.decode(String.self, forKey: .string)
        size = try values.decode(CGFloat.self, forKey: .size)
        colour = try values.decode([CGFloat].self, forKey: .colour)
        rightToLeft = try values.decode(Bool.self, forKey: .rightToLeft)
        alignment = try values.decodeIfPresent(Alignment.self, forKey: .alignment)
        bold = try values.decodeIfPresent([Span].self, forKey: .bold) ?? []
        underlined = try values.decodeIfPresent([Span].self, forKey: .underlined) ?? []
        note = try values.decodeIfPresent(Note.self, forKey: .note)
        if note != nil, let tone = try? values.decodeIfPresent(Note.self, forKey: .tone) { note = tone }
        // How a text looks is never worth the text: a look that cannot be read is left out.
        looks = (try? values.decodeIfPresent([Run].self, forKey: .looks)) ?? []
        lines = (try? values.decodeIfPresent([Int: Line].self, forKey: .lines)) ?? [:]
        font = try? values.decodeIfPresent(String.self, forKey: .font)
        ground = try? values.decodeIfPresent(Ground.self, forKey: .ground)
        if let block = try? values.decodeIfPresent(Block.self, forKey: .block) { set(block) }
        if let formulas = try? values.decodeIfPresent([Span].self, forKey: .formulas) { read(formulas: formulas) }
        around = try? values.decodeIfPresent([Gap].self, forKey: .around)
        flow = try? values.decodeIfPresent(Flow.self, forKey: .flow)
    }

    /// What a text does not have is not written.
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        let (letters, formulas) = spelled
        try values.encode(letters.string, forKey: .string)
        if !formulas.isEmpty { try values.encode(formulas, forKey: .formulas) }
        try values.encode(size, forKey: .size)
        try values.encode(colour, forKey: .colour)
        try values.encode(rightToLeft, forKey: .rightToLeft)
        try values.encodeIfPresent(alignment, forKey: .alignment)
        if !letters.bold.isEmpty { try values.encode(letters.bold, forKey: .bold) }
        if !letters.underlined.isEmpty { try values.encode(letters.underlined, forKey: .underlined) }
        try values.encodeIfPresent(note?.plain, forKey: .note)
        if note != note?.plain { try values.encodeIfPresent(note, forKey: .tone) }
        if !letters.looks.isEmpty { try values.encode(letters.looks, forKey: .looks) }
        let lines = lines.filter { $0.value != Line() }
        if !lines.isEmpty { try values.encode(lines, forKey: .lines) }
        try values.encodeIfPresent(font, forKey: .font)
        try values.encodeIfPresent(ground, forKey: .ground)
        try values.encodeIfPresent(block, forKey: .block)
        try values.encodeIfPresent(around, forKey: .around)
        try values.encodeIfPresent(flow, forKey: .flow)
    }

    /// The next size up or down; nil at the end of the row.
    func size(_ step: Int) -> CGFloat? { Self.size(size, step) }
    static func size(_ size: CGFloat, _ step: Int) -> CGFloat? {
        step > 0 ? sizes.first { $0 > size } : sizes.last { $0 < size }
    }

    /// The parts of `spans` that lie in a text `length` letters long, for whoever draws them: a
    /// file is not trusted to name only letters that are there.
    static func ranges(_ spans: [Span], in length: Int) -> [NSRange] {
        spans.compactMap { span in
            guard span.start >= 0, span.length > 0, span.start < length else { return nil }
            return NSRange(location: span.start, length: min(span.length, length - span.start))
        }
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
    /// The part of the picture that is shown, in parts of its width and height from its top
    /// left. The file keeps the whole picture, so what was cut off can be brought back. Nil: all.
    var crop: CGRect?
    /// What was done to it since. Nil: nothing, it is seen as its file has it.
    var look: PictureLook?
    /// Where it leads: the site it shows, or the video it stands for.
    var link: String?
    /// Moved without the ink that lies on it: it was sent back under it.
    var alone: Bool?

    init(file: String, crop: CGRect? = nil, look: PictureLook? = nil, link: String? = nil) {
        (self.file, self.crop, self.look, self.link) = (file, crop, look, link)
    }

    /// Whether its file is one that plays.
    var isMoving: Bool { file.hasSuffix(".gif") }

    /// By hand, as an element's is.
    func hash(into hasher: inout Hasher) {
        hasher.combine(file)
        hasher.combine(look)
        hasher.combine(link)
        for value in crop.map({ [$0.minX, $0.minY, $0.width, $0.height] }) ?? [] { hasher.combine(value) }
    }
}

/// The lists a text can hold. A line belongs to a list by the mark it starts with, which is part
/// of the text: `•`, a number with a dot, or a box that is empty or ticked.
nonisolated enum TextList: CaseIterable, Sendable {
    case bullets, numbers, checks

    static let bullet = "•", box = "☐", ticked = "☑"

    /// A change to a text: these letters, in UTF-16 of the text as it was, become `text`.
    struct Edit: Equatable, Sendable { var range: NSRange, text: String }

    /// The mark `line` starts with: its list, and its length with the space after it.
    static func mark(of line: String) -> (list: TextList, length: Int)? {
        if line.hasPrefix(bullet + " ") { return (.bullets, 2) }
        if line.hasPrefix(box + " ") || line.hasPrefix(ticked + " ") { return (.checks, 2) }
        let digits = line.prefix { $0.isASCII && $0.isNumber }
        if (1...3).contains(digits.count), line.dropFirst(digits.count).hasPrefix(". ") { return (.numbers, digits.count + 2) }
        return nil
    }

    private func mark(_ number: Int) -> String {
        switch self {
        case .bullets: Self.bullet + " "
        case .numbers: "\(number). "
        case .checks: Self.box + " "
        }
    }

    /// The lines of `string`, without their ends, and where each one starts.
    static func lines(of string: String) -> [(start: Int, text: String)] {
        var start = 0
        return string.components(separatedBy: "\n").map { line in
            defer { start += line.utf16.count + 1 }
            return (start, line)
        }
    }

    /// What puts the lines that `selection` touches in `list`, or takes them out of any list
    /// (nil). In the order to make them: from the last to the first, so none moves another.
    static func edits(making list: TextList?, of string: String, lines selection: NSRange) -> [Edit] {
        var edits: [Edit] = [], number = 0
        for line in lines(of: string) {
            let mark = mark(of: line.text)
            guard line.start <= NSMaxRange(selection), line.start + line.text.utf16.count >= selection.location else {
                // The number goes on from the line over the first one chosen.
                number = mark?.list == .numbers ? Int(line.text.prefix(mark!.length - 2)) ?? 0 : 0
                continue
            }
            number += 1
            if mark?.list == list, list != .numbers { continue }
            edits.append(Edit(range: NSRange(location: line.start, length: mark?.length ?? 0), text: list?.mark(number) ?? ""))
        }
        return edits.reversed()
    }

    /// What a new line does at `location` in a list: it starts with the next mark; in a line
    /// that holds nothing but its mark, the list ends instead. Nil: an ordinary new line.
    static func newLine(in string: String, at location: Int) -> Edit? {
        guard let line = lines(of: string).last(where: { $0.start <= location }), let mark = mark(of: line.text),
              location >= line.start + mark.length else { return nil }
        if line.text.utf16.count == mark.length { return Edit(range: NSRange(location: line.start, length: mark.length), text: "") }
        let number = (Int(line.text.prefix(max(0, mark.length - 2))) ?? 0) + 1
        return Edit(range: NSRange(location: location, length: 0), text: "\n" + mark.list.mark(number))
    }

    /// What makes the numbers of each run of numbered lines count up from its first one.
    /// `levels`: how far in each line stands. A list inside a list counts for itself, from 1.
    static func renumbering(_ string: String, levels: [Int: Int] = [:]) -> [Edit] {
        var edits: [Edit] = [], last: [Int: Int] = [:]
        for (place, line) in lines(of: string).enumerated() {
            let level = levels[place] ?? 0
            last = last.filter { $0.key <= level }
            guard let mark = mark(of: line.text), mark.list == .numbers, let number = Int(line.text.prefix(mark.length - 2)) else {
                last[level] = nil
                continue
            }
            let due = last[level].map { $0 + 1 } ?? (last.isEmpty ? number : 1)
            if number != due { edits.append(Edit(range: NSRange(location: line.start, length: mark.length), text: TextList.numbers.mark(due))) }
            last[level] = due
        }
        return edits.reversed()
    }

    /// The box of the line at `location` ticked, or its tick taken off. Nil where there is no box.
    static func tick(_ string: String, at location: Int) -> Edit? {
        guard let line = lines(of: string).last(where: { $0.start <= location }), mark(of: line.text)?.list == .checks else { return nil }
        return Edit(range: NSRange(location: line.start, length: 1), text: line.text.hasPrefix(box) ? ticked : box)
    }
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
    /// file, damaged, or written by a later build in another version. An element of a kind this
    /// build does not know is read as `unknown` and hides nothing else.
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
    /// Its bytes did not come from where it was copied or kept.
    case absent

    var errorDescription: String? { self == .absent ? "התמונה לא הגיעה" : "התמונה לא נפתחה" }
}

/// Any value of a JSON file, for carrying what this build does not read.
nonisolated enum JSONValue: Codable, Hashable, Sendable {
    case null, flag(Bool), number(Double), text(String), list([JSONValue]), object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() { self = .null }
        else if let flag = try? value.decode(Bool.self) { self = .flag(flag) }
        else if let number = try? value.decode(Double.self) { self = .number(number) }
        else if let text = try? value.decode(String.self) { self = .text(text) }
        else if let list = try? value.decode([JSONValue].self) { self = .list(list) }
        else { self = .object(try value.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .null: try value.encodeNil()
        case .flag(let flag): try value.encode(flag)
        // A whole number stays one: a later build may read it as such.
        case .number(let number):
            if let whole = Int(exactly: number) { try value.encode(whole) } else { try value.encode(number) }
        case .text(let text): try value.encode(text)
        case .list(let list): try value.encode(list)
        case .object(let object): try value.encode(object)
        }
    }
}

nonisolated extension CGImage {
    /// Whether nothing shows through it. Many a picture has room for that and uses none of it,
    /// a screenshot for one: it is as opaque as a photo, and packs as well.
    var isOpaque: Bool {
        if [.none, .noneSkipFirst, .noneSkipLast].contains(alphaInfo) { return true }
        // How far each pixel covers what is under it, a byte for each.
        guard let cover = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
        cover.draw(self, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let bytes = cover.data else { return false }
        return UnsafeRawBufferPointer(start: bytes, count: width * height).allSatisfy { $0 > 250 }
    }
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

        let type = (CGImageSourceGetType(source) as String?).flatMap { UTType($0) }
        guard max(width, height) > Self.longestSide, type != .gif || CGImageSourceGetCount(source) == 1 else {
            // Kept as it came: made smaller, one that plays would stand still. Orientations 5 to 8 lie on their side in the file.
            let turned = ((properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1) > 4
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
        let opaque = small.isOpaque
        let written = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(written, (opaque ? UTType.jpeg : UTType.png).identifier as CFString, 1, nil) else { throw PictureError.unreadable }
        CGImageDestinationAddImage(destination, small, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PictureError.unreadable }
        name = "\(hash).\(opaque ? "jpg" : "png")"
        data = written as Data
        size = CGSize(width: small.width, height: small.height)
    }
}
