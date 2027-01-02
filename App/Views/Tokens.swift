import SwiftUI

// Every value the screens are drawn with: steps of space, corners, sizes of controls, colours by
// their role, the steps of type, pictures' sizes, and how things move. A view names a value from
// here; it does not carry a number of its own for any of these.

/// Space between and around things, in steps of four points: less inside a group than between groups.
nonisolated enum Space {
    /// A nudge inside a small control.
    static let nudge: CGFloat = 2
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 20
    static let s6: CGFloat = 24
    static let s7: CGFloat = 28
    static let s8: CGFloat = 32
    static let s9: CGFloat = 36
    static let s10: CGFloat = 40
    /// For the few distances longer than the steps above.
    static func steps(_ count: CGFloat) -> CGFloat { count * 4 }
}

/// Corners: a detail, a key, a card, a sheet. One inside another is never rounder than it.
enum Radius {
    /// A tag, a small picture of a page, a key inside a bar.
    static let small: CGFloat = 8
    /// A row of a list and the field over it.
    static let row: CGFloat = 8
    /// A key, a field. The same as on the site: what is round is only what is round by nature.
    static let key: CGFloat = 10
    /// A box that floats, a popover's card, a notebook's card.
    static let surface: CGFloat = 16
    /// A sheet, and the page of the library on its dark frame.
    static let sheet: CGFloat = 24
}

/// The sizes controls share.
nonisolated enum Size {
    /// The page drawn beside the words of a notebook.
    static let facePicture = CGSize(width: 44, height: 56)
    /// The columns of the library's list, at the usual text size.
    static let columns = (subject: CGFloat(150), age: CGFloat(100), pages: CGFloat(84))
    /// The picture that follows the finger while something is dragged.
    static let dragged: CGFloat = 150
    /// A sentence that explains a screen, at its widest.
    static let sentence: CGFloat = 560
    /// A picture in a bar, and the short line of its ink's colour under the tool in hand.
    static let glyph: CGFloat = 24
    static let under = CGSize(width: 21, height: 2.5)
    /// The least a control is high or wide to tap.
    static let control: CGFloat = 44
    /// A colour or a width in the row of the tool in hand, along the row: as high as a control, and
    /// narrower, so that five of a pen's colours stand there with its widths.
    static let choice: CGFloat = 35
    /// A field to type in, and a key in a bar of actions.
    static let field: CGFloat = 48
    /// A bar of words across a screen: the page manager's head, a line about an import.
    static let line: CGFloat = 52
    /// The line that offers to take back.
    static let toast: CGFloat = 56
    /// The head of a sheet.
    static let head: CGFloat = 60
    /// The bar at the top of the library's sheet.
    static let bar: CGFloat = 68
    /// The round mark on something that can be chosen.
    static let mark: CGFloat = 28
    /// The box a row's picture sits in, the same in every row.
    static let iconBox: CGFloat = 36
    /// The dot beside the words that say whether everything is saved.
    static let dot: CGFloat = 8
    /// The column a row's picture stands in.
    static let iconColumn: CGFloat = 24
    /// The small sign of a subject beside its name, and at the head of its screen.
    static let sign: CGFloat = 24
    static let signLarge: CGFloat = 40
    /// The rail of the library: how wide it is, and a key in it with its word.
    static let rail: CGFloat = 76
    static let railKey = CGSize(width: 64, height: 56)
    /// The air between the sheet and the edges of its dark frame.
    static let frameEdge: CGFloat = 8
    /// The folder of a subject at the head of its screen, and where a new one is made.
    static let folder: CGFloat = 92
    static let folderLarge: CGFloat = 132
    /// The card of a lesson or of a date on the first screen. Very large words get a wider one: the hours are in one line.
    static func dayCard(_ words: DynamicTypeSize) -> CGFloat { words.isAccessibilitySize ? 336 : 208 }
    /// A wide key with a picture and a word, one of a few under the date.
    static let quick: CGFloat = 56
    /// The one filled key of a screen and the side bar's field as they are drawn; a finger finds
    /// them on the whole of `control`.
    static let capsule: CGFloat = 38
    /// A round patch of a subject's colour to choose.
    static let patch: CGFloat = 34
    /// The sheet of a file to hand in, and the picture of one of its pages.
    static let handIn: CGFloat = 620
    static let handInPage = CGSize(width: 96, height: 136)
    /// The most the way to the file of an assignment takes of a notebook's top bar.
    static let handInKey: CGFloat = 96
    /// A small sheet that asks for one thing, at its widest.
    static let smallSheet: CGFloat = 480
    /// A round patch of a colour to choose: a pen's colour, a saved pen.
    static let swatch: CGFloat = 24
    /// The bar over the keyboard while a text is typed.
    static let toolStrip: CGFloat = 52
    /// The thickest a dot or a line that shows a width is drawn: it stays inside its key.
    static let widthShown: CGFloat = 36
    /// The knob of the slider of widths. A thicker dot than that lies over it.
    static let widthKnob: CGFloat = 26
    /// The short line that what can be pulled is held by.
    static let grip = CGSize(width: 28, height: 3)
    /// The writing window's strip, until the student pulls it to another height.
    static let window: CGFloat = 220
    /// A line between two things.
    static let hair: CGFloat = 1
    /// The frame around what is chosen.
    static let ring: CGFloat = 2
    /// The ring around a small round choice, and the air between them.
    static let thinRing: CGFloat = 1.5
    static let ringGap: CGFloat = 3.5
    /// One of two ways, a picture and a word on a soft ground.
    static let pill: CGFloat = 32
    /// The line a recording's position is dragged along, the round grip on it, and the strips
    /// that hold the two ends of the part to keep.
    static let track: CGFloat = 4
    static let knob: CGFloat = 16
    static let clipEdge = CGSize(width: 12, height: 40)
    /// The player over the page, at its widest.
    static let player: CGFloat = 720
    /// A bar of the level meter, quiet and loud.
    static let meterBar: CGFloat = 3
    static let meter: ClosedRange<CGFloat> = 3...18
    /// The words of a recording, open beside the page.
    static let transcript: CGFloat = 320
    /// The tab of an open notebook, at its widest.
    static let tab: CGFloat = 200
    /// A formula as it is typed: large in its preview, small on a key; and the letters it is typed in.
    static let formula: CGFloat = 28
    static let formulaKey: CGFloat = 17
    static let source: CGFloat = 16
    /// The place of a preview, and of the field under it.
    static let formulaPreview: CGFloat = 96
    static let graphPreview: CGFloat = 280
    /// A picture over the choices of how it looks.
    static let pictureLook: CGFloat = 200
    /// A picture on its way to the page, in the list that sets their order.
    static let trayPicture: CGFloat = 56
    /// A video beside the page.
    static let watch = CGSize(width: 400, height: 290)
    static let watchLarge = CGSize(width: 680, height: 450)
    /// The panel of stickers beside the page, at its highest, and one of them in it.
    static let stickers = CGSize(width: 320, height: 520)
    static let sticker: CGFloat = 80
    /// The writing of a page on the screen that reads it.
    static let handwriting: CGFloat = 320
    /// What the study timer says when a round ends, before it goes on to another line.
    static let studyLine: CGFloat = 200
    static let studyLineLarge: CGFloat = 320
    // Room that its card leaves at the foot of the page for what may lie there.
    // ponytail: measured by eye, with the ordinary letters; measure the things themselves if one of them grows.
    static let counterRoom = CGSize(width: 190, height: 44)
    static let freshRoom = CGSize(width: 480, height: 60)
    static let triesRoom = CGSize(width: 704, height: 96)
    static let appleTray: CGFloat = 96
}

/// What was not yet written at the second that is heard, under the page's own paper.
enum Veil {
    /// How much of the ink the paper covers: enough left to see that something will come.
    static let strength: Float = 0.75
    /// How much wider than the ink it lies, so the ink's soft edge is not left as an outline.
    static let edge: CGFloat = 1.5
}

extension Color {
    /// The ink: the key that acts, and what is written on paper.
    static let ink = Color(UIColor.hex(0x141C29))
    /// The one yellow mark of an area: under the page on screen, on what was ticked. On a dark
    /// screen it is dimmed, so the light word over it reads.
    static let marker = Color(UIColor.pair(.hex(0xFFD54A), .hex(0xFFD54A).withAlphaComponent(0.35)))
    /// The ring of what is chosen, a sheet's tick, a line that is dragged.
    static let accent = Color(UIColor.pair(0x4C74D9, 0x7D9BE8))
    /// A picture on a key: at rest, on, and the body of a tool that is in hand.
    static let icon = Color(UIColor.pair(0x445063, 0xC3CBD9))
    static let iconOn = Color(UIColor.pair(0x141C29, 0xFFFFFF))
    static let iconBody = Color(UIColor.pair(0xD5DDEB, 0x4A566C))
    /// A line between two groups of keys of one box.
    static let divide = Color(UIColor.line)
    /// The ground of a sheet, whose rows stand on white cards.
    static let ground = Color(UIColor.side)
    /// A box that floats over a page.
    static let box = Color(UIColor.paper)
    /// The ground of the chosen row of a list.
    static let chosen = Color(UIColor.tint)
    /// The ground of the one key that acts on a screen; what is written on it is white. Outside a
    /// subject it is this blue, and inside one the subject's own (`keyTone`). Never black.
    static let keyFill = Color(UIColor.pair(0x2E4681, 0x38569F))
    /// What is drawn and not written on: the ring of a chosen page, a bar that fills, a switch that
    /// is on. On a dark screen it is brighter than the key, whose edge nobody has to see.
    static let mark = Color(UIColor.pair(0x2E4681, 0x4C74D9))
    /// For what can be taken back but is worth a second look: moving to the trash.
    static let caution = Color(UIColor.pair(0x96490B, 0xF0A865))
    /// For what cannot be undone.
    static let danger = Color(UIColor.pair(0xA63A1E, 0xFF9B80))

    // The dark frame around the library's sheet, and what stands on it.
    static let frame = Color(UIColor.pair(0x121A28, 0x0A0E16))
    static let onFrame = Color(UIColor.hex(0xF3F5F9))
    static let onFrame2 = Color(UIColor.hex(0xA9B3C4))
    static let upFrame = Color.white.opacity(0.14)

    // The words: what is read first, what explains it, and what only accompanies.
    static let text = Color(UIColor.text)
    static let text2 = Color(UIColor.text2)
    static let text3 = Color(UIColor.text3)
    /// A line between two things, and the one around a thing.
    static let hair = Color(UIColor.line)
    static let edge = Color(UIColor.line)
    /// The outline of a control with nothing in it: an empty mark, a place to add a page.
    static let outline = Color(UIColor.pair(0x7A8598, 0x75829A)).opacity(0.6)
    /// The ground a page lies on.
    static let desk = Color(UIColor.desk)
    /// The ground of a bar beside the content: the library's side bar, the page strip.
    static let side = Color(UIColor.side)
    /// A step up from the surface: a field to type in, a key that is on, a small picture's box.
    static let field = Color(UIColor.tint)
    /// The colour the student gave a subject, by its name in `Subject.palette`.
    static func subject(_ name: String?, shade: Int? = nil) -> Color { Color(UIColor.subject(name, shade: shade)) }
    /// The ground of a small sign in a subject's colour, pale enough for dark words over it.
    static func pale(_ colour: Color) -> Color { colour.opacity(0.18) }
    /// The ground of a row that what is dragged would land on.
    static let landing = text.opacity(0.12)
    /// A colour as the writing tools keep it: red, green, blue and, if given, alpha.
    init(ink: [CGFloat]) {
        let part = { (i: Int) in ink.indices.contains(i) ? Double(ink[i]) : (i == 3 ? 1 : 0) }
        self.init(.sRGB, red: part(0), green: part(1), blue: part(2), opacity: part(3))
    }

    /// A word that is a key.
    static let link = Color(UIColor.pair(0x22335E, 0xA9BEF2))
    /// Over what is behind a bar or a card that was opened over it.
    static let scrim = Color(UIColor.hex(0x121A28)).opacity(0.32)
}

/// Written out, because the macro for it needs Xcode, and this file is also checked without one.
private struct KeyTone: EnvironmentKey {
    static let defaultValue = Color.keyFill
}

extension EnvironmentValues {
    /// The colour of the key that acts, where this view stands.
    var keyTone: Color {
        get { self[KeyTone.self] }
        set { self[KeyTone.self] = newValue }
    }
}

extension UIColor {
    /// One colour on a light screen and another on a dark one, as 0xRRGGBB.
    nonisolated static func pair(_ light: Int, _ dark: Int) -> UIColor { pair(hex(light), hex(dark)) }

    /// The one place where a colour chooses. The system asks it away from the main thread too, while
    /// something moves, and a choice that belongs to the main thread stops the app there.
    nonisolated static func pair(_ light: UIColor, _ dark: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }

    /// 0xRRGGBB.
    nonisolated static func hex(_ code: Int) -> UIColor {
        UIColor(red: CGFloat(code >> 16 & 255) / 255, green: CGFloat(code >> 8 & 255) / 255, blue: CGFloat(code & 255) / 255, alpha: 1)
    }

    static let text = pair(0x141C29, 0xEEF1F6)
    static let text2 = pair(0x556072, 0xA9B3C4)
    static let text3 = pair(0x616C7F, 0x9AA5B8)
    static let line = pair(0xE1E6EE, 0x2C3547)
    /// A card, a sheet's row, a box.
    static let paper = pair(0xFFFFFF, 0x1C2434)
    /// Under a key that is not the one that acts, and under the chosen row.
    static let tint = pair(0xE8ECF4, 0x263043)
    static let desk = pair(0xF1F4F9, 0x141B28)
    static let side = pair(0xF5F7FB, 0x141B28)
    /// The line around a page on the desk.
    static let pageEdge = pair(0xDDE3EC, 0x2C3547)
    /// What a search found, marked on the page: light blue, over white slides and dark paper alike.
    static let found = UIColor(red: 0.30, green: 0.68, blue: 1, alpha: 1)
    static let edge = line

    /// The colour of a subject by its stored name. A subject with no colour, or with one this
    /// build does not know, has a neutral dot.
    static func subject(_ name: String?, shade: Int? = nil) -> UIColor {
        guard shade.map(Shade.has) ?? false || SubjectColour(stored: name) != nil else { return pair(0xB9C3D0, 0x64748B) }
        return CourseTones(colour: name, shade: shade).main
    }
}

/// A colour in the five tones a course is drawn in: its words and dark ground, itself, a soft one,
/// a pale one for grounds, and the darkest, which the frame wears inside the course.
nonisolated struct CourseTones: Equatable {
    let deep, main, soft, pale, ink: UIColor

    init(_ deep: Int, _ main: Int, _ soft: Int, _ pale: Int, _ ink: Int) {
        (self.deep, self.main, self.soft, self.pale, self.ink) = (.hex(deep), .hex(main), .hex(soft), .hex(pale), .hex(ink))
    }

    /// The colour a subject keeps. One of the lively ones, or a name of theirs, has tones that were
    /// chosen by eye; any other shade is mixed with white and black.
    init(colour name: String?, shade: Int?) {
        if let shade, Shade.has(shade), !Shade.vivid.contains(shade) {
            let (hue, saturation, brightness) = Shade.parts(shade)
            let own = UIColor(hue: hue, saturation: saturation, brightness: min(max(brightness, 0.5), 0.86), alpha: 1)
            (main, deep, ink) = (own, own.mixed(with: .black, 0.52), own.mixed(with: .black, 0.68))
            (soft, pale) = (own.mixed(with: .white, 0.6), own.mixed(with: .white, 0.87))
        } else {
            let tone = shade.flatMap { Shade.has($0) ? Shade.tone($0) : nil } ?? name
            self = tone.flatMap { Self.named[$0] } ?? Self.plain
        }
    }

    static let plain = CourseTones(0x2E3B4E, 0x64748B, 0xB9C3D0, 0xEAEEF3, 0x1C2635)
    static let named: [String: CourseTones] = [
        "purple": .init(0x45308C, 0x8C6CDC, 0xCDBDF6, 0xF0EBFD, 0x2F1F66), "blue": .init(0x1B4490, 0x4C86E8, 0xAECBF9, 0xE5EFFE, 0x112D63),
        "green": .init(0x3E5512, 0x7D9F2C, 0xC4DB82, 0xEFF6DB, 0x2B3C0B), "pink": .init(0x873A5C, 0xDB6E98, 0xF6BDD1, 0xFDEBF1, 0x5F223E),
        "teal": .init(0x0A4F55, 0x1C9C98, 0x86D6CF, 0xDDF5F2, 0x07393E), "orange": .init(0x84381A, 0xE27C4E, 0xF7C1A2, 0xFDECE1, 0x5A230D),
        "yellow": .init(0x63440A, 0xB08218, 0xE0C67E, 0xF8F0DE, 0x432D05), "red": .init(0x6B1626, 0xA8304A, 0xE59DAA, 0xFBE9EB, 0x4A0D19),
        "sky": .init(0x0B4866, 0x3DB2E3, 0x9CDCF5, 0xE0F3FB, 0x07324A),
    ]
    /// The ground behind its papers: pale, and on a dark screen its dark.
    var ground: UIColor { .pair(pale, ink) }
    /// The one key that acts, inside the subject: nearly its dark, and a step lighter on a dark
    /// screen. White words read on it, whatever shade was picked.
    var key: UIColor { .pair(deep.mixed(with: main, 0.3).underWhite, deep.mixed(with: main, 0.55).underWhite) }
    /// The ground of a small sign: between the colour and its dark.
    var tile: UIColor { deep.mixed(with: main, 0.52) }
}

nonisolated extension UIColor {
    /// This colour with a part of another in it.
    func mixed(with other: UIColor, _ part: CGFloat) -> UIColor {
        var (a, b) = ((r: CGFloat(0), g: CGFloat(0), b: CGFloat(0)), (r: CGFloat(0), g: CGFloat(0), b: CGFloat(0)))
        getRed(&a.r, green: &a.g, blue: &a.b, alpha: nil)
        other.getRed(&b.r, green: &b.g, blue: &b.b, alpha: nil)
        func one(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * part }
        return UIColor(red: one(a.r, b.r), green: one(a.g, b.g), blue: one(a.b, b.b), alpha: 1)
    }

    /// How far white words stand out on it, as WCAG counts: 4.5 is enough to read.
    var contrastWithWhite: CGFloat {
        var (r, g, b) = (CGFloat(0), CGFloat(0), CGFloat(0))
        getRed(&r, green: &g, blue: &b, alpha: nil)
        func linear(_ part: CGFloat) -> CGFloat { part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4) }
        return 1.05 / (0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b) + 0.05)
    }

    /// This colour, darkened only as far as white words need.
    var underWhite: UIColor {
        var colour = self
        while colour.contrastWithWhite < 4.5 { colour = colour.mixed(with: .black, 0.04) }
        return colour
    }
}

/// The steps of type: six sizes, each tied to one of the system's text styles, so the words
/// grow with the reader's text size.
enum TextStep {
    /// A screen's name.
    case title
    /// A sheet's name, and the first line of a card or a popover.
    case heading
    /// What is read: rows, fields, sentences.
    case body
    /// Keys, and the name of a thing under its picture.
    case label
    /// A notebook's name under its page.
    case name
    /// What explains: the line under a name.
    case note
    /// What only accompanies: a number under a page, a tag.
    case small
    /// When a notebook was last written in, and its subject.
    case date

    var size: CGFloat {
        switch self {
        case .title: 32
        case .heading: 18
        case .body: 16
        case .label: 15
        case .name: 16
        case .note: 14
        case .small, .date: 13
        }
    }

    var style: Font.TextStyle {
        switch self {
        case .title: .largeTitle
        case .heading: .headline
        case .body: .body
        case .label, .name: .subheadline
        case .note: .footnote
        case .small, .date: .caption
        }
    }

    var uiStyle: UIFont.TextStyle {
        switch self {
        case .title: .largeTitle
        case .heading: .headline
        case .body: .body
        case .label, .name: .subheadline
        case .note: .footnote
        case .small, .date: .caption1
        }
    }
}

/// Two weights carry the interface; which thing matters more is said by size and colour.
enum TextWeight: String {
    case regular = "Assistant-Regular"
    case medium = "Assistant-SemiBold"
}

extension Font {
    /// The app's typeface (the files in `App/Fonts`) at a step of the scale. It falls back to
    /// the system's where the file is missing.
    static func app(_ step: TextStep, _ weight: TextWeight = .regular) -> Font {
        .custom(weight.rawValue, size: step.size, relativeTo: step.style)
    }

    /// The name of a screen or a sheet.
    static func appTitle(_ step: TextStep) -> Font {
        .custom("Assistant-SemiBold", size: step.size, relativeTo: step.style)
    }

    // The pictures, in the few sizes the app uses.
    /// On the library's rail, over a word.
    static let iconRail = Font.system(size: 23)
    /// In a bar of keys.
    static let iconBar = Font.system(size: 19)
    /// At the start of a row, and inside a key beside its word.
    static let iconRow = Font.system(size: 17)
    /// Beside the word of a small choice.
    static let iconPill = Font.system(size: 15, weight: .medium)
    /// Inside a small control: a tick in a mark, a "+" in its box, a chevron beside a name.
    static let iconSmall = Font.system(size: 13, weight: .medium)
    /// Beside a line of small words: the mark of a page with a bookmark.
    static let iconTiny = Font.system(size: 10, weight: .medium)
    /// Standing for a file.
    static let iconLarge = Font.system(size: 24)
}

extension UIFont {
    /// The app's typeface for a view UIKit draws, growing with the reader's text size.
    static func app(_ step: TextStep, _ weight: TextWeight = .regular) -> UIFont {
        let font = UIFont(name: weight.rawValue, size: step.size)
            ?? .systemFont(ofSize: step.size, weight: weight == .medium ? .medium : .regular)
        return UIFontMetrics(forTextStyle: step.uiStyle).scaledFont(for: font)
    }
}

/// How things move. What answers a hand springs, and can be turned midway; what only comes and
/// goes fades. What is done dozens of times a day barely moves, and nothing loops. It overshoots
/// only where a hand let go of something. With Reduce Motion on nothing moves: it fades.
enum Motion {
    /// An answer to a touch.
    static var quick: Animation? { curve(0.14) }
    /// Something that arrives or leaves.
    static var calm: Animation? { curve(0.2) }
    /// A key under a finger: it gives at once, and comes back.
    static var give: Animation? { spring(0.22, 0.8) }
    /// A box that grows, cards that make room.
    static var move: Animation? { spring(0.26, 0.9) }
    /// What opens from the pencil's tip or from under a finger.
    static var open: Animation? { spring(0.28, 0.82) }
    /// What was carried and let go, and lands.
    static var land: Animation? { spring(0.36, 0.72) }
    /// The ground of the frame, as another course is entered.
    static var tide: Animation? { curve(0.3) }
    /// Between one thing and the next, where several arrive together, once.
    static let step = 0.035
    /// How far a thing that arrives rises as it fades in.
    static let rise: CGFloat = Space.s2
    /// How much a pressed row or card gives, and a small key.
    static var press: CGFloat { isStill ? 1 : 0.97 }
    static var pressKey: CGFloat { isStill ? 1 : 0.93 }
    /// How small a thing is when it starts to open.
    static var seed: CGFloat { isStill ? 1 : 0.6 }

    /// A new card or row grows into its place, and one that goes only fades.
    static var grown: AnyTransition {
        .asymmetric(insertion: .scale(scale: isStill ? 1 : 0.94).combined(with: .opacity), removal: .opacity)
    }

    static var isStill: Bool { UIAccessibility.isReduceMotionEnabled }

    private static func curve(_ seconds: Double) -> Animation? {
        isStill ? .easeOut(duration: 0.15) : .timingCurve(0.23, 1, 0.32, 1, duration: seconds)
    }

    private static func spring(_ response: Double, _ damping: Double) -> Animation? {
        isStill ? .easeOut(duration: 0.15) : .spring(response: response, dampingFraction: damping)
    }
}

/// What stands over something: a card just over its sheet, and `high` what floats over a page. On a
/// dark screen there is only its line, since there depth is a step of the surface.
struct Lifted: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    var high = true

    func body(content: Content) -> some View {
        let (ink, on) = (Color(UIColor.hex(0x1C2E54)), colorScheme == .dark ? 0.0 : 1.0)
        content
            .shadow(color: ink.opacity(on * (high ? 0.12 : 0.05)), radius: high ? 10 : 1, y: high ? 6 : 1)
            .shadow(color: ink.opacity(on * (high ? 0.08 : 0.05)), radius: high ? 22 : 6, y: high ? 16 : 4)
    }
}

/// The white box everything that floats stands in: the tools, a bar of keys, a line of words.
struct FloatBox: ViewModifier {
    var corner = Radius.surface

    func body(content: Content) -> some View {
        content
            .background(Color.box, in: RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(Color.edge, lineWidth: 0.5) }
            .modifier(Lifted())
    }
}

/// A control the app draws answers a touch: it gives, and springs back. A small key gives more.
struct PressStyle: ButtonStyle {
    var isKey = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.isPressing, configuration.isPressed)
            .scaleEffect(configuration.isPressed ? (isKey ? Motion.pressKey : Motion.press) : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            // It gives at once, and only the way back is a spring.
            .animation(configuration.isPressed ? Motion.quick : Motion.give, value: configuration.isPressed)
    }
}

// MARK: - What stands on a page: typed text, pictures and sticky notes

/// The sizes of the things on a page and of what is shown around the one that is chosen.
nonisolated enum Thing {
    /// The corner of a sticky note, in the page's points.
    static let noteCorner: CGFloat = 6
    /// A handle as it is drawn, and as a finger finds it.
    static let handle: CGFloat = 14
    static let handleReach: CGFloat = 44
    /// The line around the chosen one, and a line it lies on while it moves.
    static let line: CGFloat = 1.5
    /// How far over the chosen one the handle that turns it stands, and its bar.
    static let turnStem: CGFloat = 32
    static let barGap: CGFloat = 16
    /// A key of its bar: a picture over a word, or the picture alone.
    static let barKey = CGSize(width: 58, height: 52)
    /// One of two words.
    static let barKeyWide: CGFloat = 96
    /// The line around a locked one.
    static let dash: [NSNumber] = [4, 4]
    /// The line the lasso draws: longer, for each of its dashes is felt as it comes out behind the pencil.
    static let loopDash: [CGFloat] = [9, 7]
    /// The least time between two of these ticks: about 16 in a second. A fast loop skips dashes, and is a texture and no buzz.
    static let loopTick: TimeInterval = 0.06
    /// The round of a picture's corners and the line on its edge, when they are first turned on
    /// and as far as they go, in the page's points.
    static let pictureCorner: CGFloat = 16
    static let pictureCorners: ClosedRange<CGFloat> = 2...80
    static let pictureBorder: CGFloat = 2
    static let pictureBorders: ClosedRange<CGFloat> = 0.5...12
    /// A sticker on the page: how wide one is, a sign's side, and the letters on a tag and a sign.
    static let stickerWidth: CGFloat = 160
    static let stickerSide: CGFloat = 48
    static let stickerLetters: CGFloat = 17
    static let stickerSign: CGFloat = 26
    /// The time in which its dashes go on by one, around what the lasso chose.
    static let march: TimeInterval = 0.5
    /// How dark the rest of a picture is while it is cropped.
    static let cropShade: CGFloat = 0.45
}

nonisolated extension UIColor {
    /// The ground of a sticky note: a quiet colour that ink is read on, and on dark paper its
    /// dark sister, since the ink is light there.
    static func note(_ note: TextBody.Note, dark: Bool) -> UIColor {
        func colour(_ light: Int, _ night: Int) -> UIColor {
            let hex = dark ? night : light
            return UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return switch note {
        case .yellow: colour(0xFBF2CB, 0x47412A)
        case .orange: colour(0xFCE6D2, 0x4D3A29)
        case .green: colour(0xE1F0DD, 0x2F4031)
        case .blue: colour(0xDFEBF7, 0x2C3B4B)
        case .pink: colour(0xF9E4E6, 0x4A343A)
        case .purple: colour(0xECE4F7, 0x3E354E)
        case .turquoise: colour(0xD9F0EE, 0x27423F)
        }
    }

    /// The stickers the app comes with: colours white letters are read on.
    static let stickers: [UIColor] = [0xB3372F, 0x9A4A00, 0x8A6400, 0x2F6B3A, 0x2B5C9E, 0x6A4398].map { hex($0) }

    /// The line around a note, so it stands out from a page of nearly its colour.
    static func noteEdge(dark: Bool) -> UIColor { UIColor(white: dark ? 1 : 0, alpha: 0.1) }

    /// The line around the chosen element and its handles: the ink of the keys, by the page's
    /// paper and not by the screen's look, since that is what they lie on.
    static func objectLine(dark: Bool) -> UIColor { dark ? .white : UIColor(red: 0.102, green: 0.102, blue: 0.192, alpha: 1) }
    static func objectHandle(dark: Bool) -> UIColor { dark ? UIColor(white: 0.2, alpha: 1) : .white }
}

/// What typed text is made of beyond its font: the page's points, and quiet greys by the paper.
nonisolated enum TextLook {
    /// How large a letter above or below the line is beside its neighbours.
    static let script: CGFloat = 0.6
    static let slant: CGFloat = 0.2
    /// The bar beside words that are quoted.
    static let quoteBar: CGFloat = 4
    static let codeInset: CGFloat = 8
    /// The number of a line, beside its letters.
    static let codeNumber: CGFloat = 0.75
    /// The room of the numbers beside the lines of code: three digits.
    static func codeGutter(_ size: CGFloat) -> CGFloat { (size * 2.4).rounded() }
    /// The letters of code by what they are; each is read on the page and on the ground of a block.
    static func code(_ mark: CodeLanguage.Mark, dark: Bool) -> UIColor {
        func colour(_ light: Int, _ night: Int) -> UIColor {
            let hex = dark ? night : light
            return UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return switch mark {
        case .keyword: colour(0x9B2393, 0xFF7AB2)
        case .type: colour(0x3A5FA8, 0x9CC8FF)
        case .name: colour(0x1F6B75, 0x6BDFFF)
        case .string: colour(0xB0261B, 0xFF8170)
        case .number: colour(0x1C00CF, 0xD9C97C)
        case .comment: colour(0x5D6C79, 0x9AA5B1)
        }
    }
    /// Behind letters that were marked: a strong colour that the paper is seen through.
    static let marker: [CGFloat] = [1, 0.8, 0, behind]
    static let behinds: [(name: String, parts: [CGFloat])] = [("צהוב", marker), ("ירוק", [0.2, 0.78, 0.35, behind]), ("כחול", [0, 0.48, 1, behind]),
                                                              ("ורוד", [1, 0.18, 0.45, behind]), ("אפור", [0.4, 0.4, 0.4, behind])]
    private static let behind: CGFloat = 0.27
    /// Under a whole box: paler, for a lot of letters lie on it.
    static let grounds: [(name: String, parts: [CGFloat])] = [("צהוב", [0.984, 0.949, 0.796, 1]), ("ירוק", [0.882, 0.941, 0.867, 1]), ("כחול", [0.875, 0.922, 0.969, 1]),
                                                              ("ורוד", [0.976, 0.894, 0.902, 1]), ("אפור", [0.925, 0.925, 0.925, 1])]
    /// The lines of a table.
    static let rule: CGFloat = 0.75
    /// The axes of a graph, the lines of its functions, and a point on it.
    static let graphAxis: CGFloat = 1
    static let graphLine: CGFloat = 2
    static let graphDot: CGFloat = 3.5
    static func graphPaper(dark: Bool) -> UIColor { UIColor(white: dark ? 0.12 : 1, alpha: 1) }
    /// Between the lines under a text, as on ruled paper.
    static let groundStep: CGFloat = 24

    /// The ink of the page, faint.
    static func quiet(dark: Bool, _ part: CGFloat) -> UIColor { UIColor(white: dark ? 1 : 0, alpha: part) }
    /// Letters that lead somewhere.
    static func link(dark: Bool) -> UIColor {
        dark ? UIColor(red: 0.55, green: 0.72, blue: 1, alpha: 1) : UIColor(red: 0.11, green: 0.35, blue: 0.75, alpha: 1)
    }
}

// MARK: - The ruler

/// The sizes of the ruler on the page, in the screen's points.
nonisolated enum RulerLook {
    /// From edge to edge. It grows with the page, and stays a ruler that can be held and seen past.
    static func breadth(_ zoom: CGFloat) -> CGFloat { 96 * min(max(zoom, 0.9), 1.5) }
    static let compass: CGFloat = 60
    static let triangle = CGSize(width: 22, height: 18)
    static let marks = (small: CGFloat(7), middle: CGFloat(11), whole: CGFloat(15))
    /// How much of it is drawn to each side of its middle, which is always in view.
    static let longest: CGFloat = 1500
    /// How far beside it the second finger of a hand may land.
    static let reach: CGFloat = 60
    /// From how near a pen's line belongs to its edge, once the pen went as far as `settles`, and
    /// went along it: out of it by no more than `slant` of the way.
    static let near: CGFloat = 32
    static let settles: CGFloat = 6
    /// From how near a line that was held goes to its edge.
    static let far: CGFloat = 120
    static let slant: CGFloat = 0.6
}

nonisolated extension UIColor {
    /// What the ruler is made of: the page is seen through it.
    static func rulerGround(dark: Bool) -> UIColor { UIColor(white: dark ? 0.35 : 0.96, alpha: 0.6) }
}
