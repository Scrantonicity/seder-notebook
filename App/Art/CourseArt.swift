import SwiftUI

// The drawing of a course: the form knowledge takes in its subject, in five tones of the course's
// colour with one yellow mark. It is chosen by the words in the course's name. The large drawing
// stands on the course's folder; everywhere else the course is its small sign. The drawings are data
// (`cover-*.json`, `courses.json`), so any colour a student gives is a colour they can be drawn in.

/// One shape of a drawing. Its colours are roles: "deep", "main+45+deep", "sun", or 0xRRGGBB as "#RRGGBB".
nonisolated struct ArtShape: Decodable, Sendable {
    /// What it is filled with, or the line it is drawn in and that line's width, ends, corners and dashes.
    let f, s: String?
    let w: CGFloat?
    let c, j: Int?
    let a: [CGFloat]?
    let o: Double?
    /// M, L, C and Z with absolute numbers between spaces; a letter stands until the next one.
    let d: String

    var path: Path {
        var path = Path(), numbers: [CGFloat] = [], step = UInt8(ascii: "M")
        numbers.reserveCapacity(6)
        func point(_ i: Int) -> CGPoint { CGPoint(x: numbers[i], y: numbers[i + 1]) }
        func draw() {
            switch (step, numbers.count) {
            case (UInt8(ascii: "M"), 2): path.move(to: point(0))
            case (UInt8(ascii: "L"), 2): path.addLine(to: point(0))
            case (UInt8(ascii: "C"), 6): path.addCurve(to: point(4), control1: point(0), control2: point(2))
            default: return
            }
            numbers.removeAll(keepingCapacity: true)
        }
        var whole: CGFloat = 0, part: CGFloat = 0, minus = false, inNumber = false
        func end() {
            guard inNumber else { return }
            numbers.append(minus ? -whole : whole)
            (whole, part, minus, inNumber) = (0, 0, false, false)
            draw()
        }
        for byte in d.utf8 {
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"):
                let digit = CGFloat(byte - UInt8(ascii: "0"))
                if part > 0 { (whole, part) = (whole + digit * part, part / 10) } else { whole = whole * 10 + digit }
                inNumber = true
            case UInt8(ascii: "."): (part, inNumber) = (0.1, true)
            case UInt8(ascii: "-"): (minus, inNumber) = (true, true)
            case UInt8(ascii: " "): end()
            default:
                end()
                if byte == UInt8(ascii: "Z") { path.closeSubpath() } else { step = byte }
            }
        }
        end()
        return path
    }
}

/// A shape with its path worked out, ready to be drawn many times.
nonisolated struct ArtMark {
    let path: Path
    let shape: ArtShape

    init(_ shape: ArtShape) { (self.shape, path) = (shape, shape.path) }

    func draw(in context: inout GraphicsContext, _ tones: CourseTones) {
        context.opacity = shape.o ?? 1
        if let fill = shape.f { context.fill(path, with: .color(Color(Self.colour(fill, tones)))) }
        if let stroke = shape.s {
            let style = StrokeStyle(lineWidth: shape.w ?? 1, lineCap: shape.c == 1 ? .round : .butt, lineJoin: shape.j == 1 ? .round : .miter, dash: shape.a ?? [])
            context.stroke(path, with: .color(Color(Self.colour(stroke, tones))), style: style)
        }
    }

    private static func colour(_ role: String, _ tones: CourseTones) -> UIColor {
        switch role {
        case "deep": return tones.deep
        case "main": return tones.main
        case "soft": return tones.soft
        case "pale": return tones.pale
        case "ink": return tones.ink
        case "tile": return tones.tile
        case "white": return .white
        case "sun": return .hex(0xFFD54A)
        default:
            let parts = role.split(separator: "+").map(String.init)
            if parts.count == 3, let part = Double(parts[1]) { return colour(parts[2], tones).mixed(with: colour(parts[0], tones), part / 100) }
            return .hex(Int(role.dropFirst(), radix: 16) ?? 0)
        }
    }
}

enum CourseArt {
    /// The family of a course whose name says nothing.
    static let plain = "pages"
    /// The square a sign is drawn in, and the page a cover is.
    static let sign = CGSize(width: 24, height: 24), cover = CGSize(width: 200, height: 282)

    private struct Family: Decodable {
        /// Beginnings of words, with a bar between them.
        let words: String
        let sign: [ArtShape]
    }

    private static let families: [String: Family] = read("courses") ?? [:]
    private static let finders: [(name: String, words: NSRegularExpression)] = families.compactMap { name, family in
        // After the letters Hebrew puts in front of a word.
        (try? NSRegularExpression(pattern: "(?<![א-תa-z])[ובהלמכש]{0,3}(?:\(family.words))", options: .caseInsensitive)).map { (name, $0) }
    }.sorted { $0.0 < $1.0 }
    private static var found: [String: String] = [:], covers: [String: [ArtMark]] = [:], signs: [String: [ArtMark]] = [:]

    /// The family of the drawing for a course of this name. The first word that says something
    /// decides ("סוציולוגיה של הרפואה" is sociology), and between two on one word, the longer.
    static func family(of name: String) -> String {
        if let known = found[name] { return known }
        let text = name.lowercased().replacing(/["'״׳“”‘’`]/, with: "").replacing(/[־–-]/, with: " ")
        let whole = NSRange(text.startIndex..., in: text)
        var best = (at: Int.max, length: 0, family: plain)
        for finder in finders {
            guard let match = finder.words.firstMatch(in: text, range: whole)?.range else { continue }
            if match.location < best.at || match.location == best.at && match.length > best.length { best = (match.location, match.length, finder.name) }
        }
        found[name] = best.family
        return best.family
    }

    static func marks(cover family: String) -> [ArtMark] {
        if let known = covers[family] { return known }
        let marks = (read("cover-\(family)") as [ArtShape]? ?? []).map(ArtMark.init)
        covers[family] = marks
        return marks
    }

    static func marks(sign family: String) -> [ArtMark] {
        if let known = signs[family] { return known }
        let marks = (families[family]?.sign ?? []).map(ArtMark.init)
        signs[family] = marks
        return marks
    }

    /// The drawings of the opening, by their names in `opening.json`.
    static func marks(opening name: String) -> [ArtMark] { opening[name] ?? [] }
    private static let opening = (read("opening") as [String: [ArtShape]]? ?? [:]).mapValues { $0.map(ArtMark.init) }

    private static func read<Value: Decodable>(_ name: String) -> Value? {
        Bundle.main.url(forResource: name, withExtension: "json").flatMap { try? JSONDecoder().decode(Value.self, from: Data(contentsOf: $0)) }
    }
}

extension Subject {
    var tones: CourseTones { CourseTones(colour: colour, shade: shade) }
    /// The family of its drawing.
    var art: String { CourseArt.family(of: name) }
}

/// The large drawing of a course. It fills its place, from the middle.
struct CourseCover: View {
    let family: String
    let tones: CourseTones

    var body: some View {
        let marks = CourseArt.marks(cover: family)
        Canvas(rendersAsynchronously: true) { context, size in
            let scale = max(size.width / CourseArt.cover.width, size.height / CourseArt.cover.height)
            context.translateBy(x: (size.width - CourseArt.cover.width * scale) / 2, y: (size.height - CourseArt.cover.height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            for mark in marks { mark.draw(in: &context, tones) }
        }
        .background(Color(tones.pale))
        .accessibilityHidden(true)
    }
}

/// The small sign of a subject: one white shape and one yellow mark on a tile of its colour. A
/// subject that was given a small picture has that instead.
struct SubjectMark: View {
    let subject: Subject
    var size = Size.sign

    var body: some View {
        let (tones, corner) = (subject.tones, size / 3.4)
        ZStack {
            if let emoji = subject.emoji {
                RoundedRectangle(cornerRadius: corner, style: .continuous).fill(Color(tones.soft))
                Text(emoji).font(.system(size: size * 0.58))
            } else {
                RoundedRectangle(cornerRadius: corner, style: .continuous).fill(Color(tones.tile))
                let marks = CourseArt.marks(sign: subject.art)
                Canvas { context, box in
                    context.scaleBy(x: box.width / CourseArt.sign.width, y: box.height / CourseArt.sign.height)
                    for mark in marks { mark.draw(in: &context, tones) }
                }
                .padding(size / 8)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The cover of a folder: a page with a bite on the side it opens from, where its papers show.
struct FolderCover: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x / 200 * rect.width, y: rect.minY + y / 282 * rect.height) }
        func line(_ x: CGFloat, _ y: CGFloat) { path.addLine(to: at(x, y)) }
        func curve(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ c: (CGFloat, CGFloat)) { path.addCurve(to: at(c.0, c.1), control1: at(a.0, a.1), control2: at(b.0, b.1)) }
        func round(_ corner: (CGFloat, CGFloat), _ end: (CGFloat, CGFloat)) { path.addQuadCurve(to: at(end.0, end.1), control: at(corner.0, corner.1)) }
        path.move(to: at(16, 0))
        line(186, 0); round((200, 0), (200, 14))
        line(200, 268); round((200, 282), (186, 282))
        line(16, 282); round((0, 282), (0, 266))
        line(0, 214)
        curve((0, 206), (3, 202), (8, 197))
        curve((13, 192), (15, 188), (15, 181))
        line(15, 139)
        curve((15, 132), (13, 128), (8, 123))
        curve((3, 118), (0, 114), (0, 106))
        line(0, 16); round((0, 0), (16, 0))
        path.closeSubpath()
        return path
    }
}

/// A subject as a folder: its drawing on the cover, and two papers that show behind it. Under a
/// finger the papers come out a little, as if it were about to be opened.
struct CourseFolder: View {
    @Environment(\.isPressing) private var isPressed
    var subject: Subject?
    /// Something is held over it, and would go in.
    var isOpen = false
    /// A folder that is not there yet.
    var plus = false

    private struct Look: Hashable {
        let family: String
        let colour: String?
        let shade: Int?
    }

    var body: some View {
        let out = Motion.isStill ? 0 : isOpen ? 0.075 : isPressed ? 0.035 : 0
        GeometryReader { box in
            let (w, h) = (box.size.width, box.size.height)
            let ink = Color(UIColor.hex(0x1C2E54))
            ZStack(alignment: .topLeading) {
                if !plus {
                    paper(Color.field, w, h, inset: 0.045).offset(x: -w * (0.075 + out * 1.5))
                    paper(Color.box, w, h, inset: 0.025).offset(x: -w * (0.045 + out))
                }
                if let subject {
                    ZStack {
                        // Another drawing, or another colour, comes in over the one that was.
                        CourseCover(family: subject.art, tones: subject.tones)
                            .id(Look(family: subject.art, colour: subject.colour, shade: subject.shade))
                            .transition(.opacity)
                        if let emoji = subject.emoji {
                            ZStack { Color(subject.tones.soft); Text(emoji).font(.system(size: w * 0.36)) }.transition(.opacity)
                        }
                    }
                        .animation(Motion.calm, value: subject)
                        .clipShape(FolderCover())
                        .background { FolderCover().fill(Color(subject.tones.pale)).shadow(color: ink.opacity(0.14), radius: 6, y: 5) }
                } else {
                    FolderCover().fill(Color.field)
                    Image(icon: plus ? "plus" : "book.closed").font(.iconLarge).foregroundStyle(Color.text2).frame(width: w, height: h)
                }
            }
            .animation(isOpen ? Motion.open : Motion.land, value: isOpen)
            .animation(Motion.give, value: isPressed)
        }
        .aspectRatio(CourseArt.cover.width / CourseArt.cover.height, contentMode: .fit)
        // It opens to the left on every screen, as a Hebrew book does.
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private func paper(_ colour: Color, _ w: CGFloat, _ h: CGFloat, inset: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
            .fill(colour)
            .strokeBorder(Color.edge, lineWidth: 0.5)
            .frame(width: w * 0.6, height: h * (1 - 2 * inset))
            .padding(.top, h * inset)
    }
}

/// Whether the key around a view is under a finger, for a view that answers in its own way.
private struct PressingKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var isPressing: Bool {
        get { self[PressingKey.self] }
        set { self[PressingKey.self] = newValue }
    }
}
