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

/// Corners. A corner inside another is the outer one less the space between them, and never under `small`.
enum Radius {
    /// A tag, a small picture of a page, a key inside a bar.
    static let small: CGFloat = 6
    /// A row of the side bar and the field over it.
    static let row: CGFloat = 8
    /// A key, a field, a row.
    static let key: CGFloat = 10
    /// A box that floats, a popover's card, a notebook's card.
    static let surface: CGFloat = 14
    /// A sheet the app draws itself.
    static let sheet: CGFloat = 28
}

/// The sizes controls share.
nonisolated enum Size {
    /// A line that offers one notebook to go on with, at its widest, and the page drawn in it.
    static let lastNotebook: CGFloat = 480
    static let facePicture = CGSize(width: 44, height: 56)
    /// The columns of the library's list, at the usual text size.
    static let columns = (subject: CGFloat(150), age: CGFloat(100), pages: CGFloat(84))
    /// The picture that follows the finger while something is dragged.
    static let dragged: CGFloat = 150
    /// A sentence that explains a screen, at its widest.
    static let sentence: CGFloat = 560
    /// A door of the empty library: narrowest, widest, and least high.
    static let door = (least: CGFloat(320), most: CGFloat(380), high: CGFloat(184))
    /// A picture in a bar, and the short line of its ink's colour under the tool in hand.
    static let glyph: CGFloat = 24
    static let under = CGSize(width: 21, height: 2.5)
    /// The least a control is high or wide to tap.
    static let control: CGFloat = 44
    /// A field to type in, and a key in a bar of actions.
    static let field: CGFloat = 48
    /// A bar of words across a screen: the page manager's head, a line about an import.
    static let line: CGFloat = 52
    /// The line that offers to take back.
    static let toast: CGFloat = 56
    /// The head of a sheet.
    static let head: CGFloat = 60
    /// The round mark on something that can be chosen.
    static let mark: CGFloat = 28
    /// The box a row's picture sits in, the same in every row.
    static let iconBox: CGFloat = 36
    /// The dot beside the words that say whether everything is saved.
    static let dot: CGFloat = 8
    /// The column a row's picture stands in.
    static let iconColumn: CGFloat = 24
    /// The dot of a subject's colour beside its name.
    static let subjectDot: CGFloat = 12
    /// The same dot where the subject is a place to go: a row of the side bar.
    static let rowDot: CGFloat = 14
    /// The one filled key of a screen and the side bar's field as they are drawn; a finger finds
    /// them on the whole of `control`.
    static let capsule: CGFloat = 38
    /// A round patch of a subject's colour to choose.
    static let patch: CGFloat = 34
    /// A small sheet that asks for one thing, at its widest.
    static let smallSheet: CGFloat = 480
    /// A round patch of a colour to choose: a pen's colour, a saved pen.
    static let swatch: CGFloat = 24
    /// The bar of writing tools, and the quick strip of the tool in hand as a row of its own.
    static let toolBar: CGFloat = 64
    static let toolStrip: CGFloat = 52
    /// A writing tool as it is drawn in the bar.
    static let tool = CGSize(width: 30, height: 56)
    /// How far the tool in hand rises above the others, and how far a saved pen's tip shows.
    static let toolRise: CGFloat = 8
    static let penTip: CGFloat = 30
    /// The three dots that stand for a tool's three widths, thin to thick.
    static let widthDots: [CGFloat] = [6, 11, 18]
    /// The short line of its ink's colour under a writing tool.
    static let inkLine = CGSize(width: 16, height: 3)
    /// The short line a bar that can be dragged is held by.
    static let grip = CGSize(width: 28, height: 3)
    /// The writing window's strip, until the student pulls it to another height.
    static let window: CGFloat = 220
    /// A line between two things.
    static let hair: CGFloat = 1
    /// The frame around what is chosen.
    static let ring: CGFloat = 2
    /// The line a recording's position is dragged along, the round grip on it, and the strips
    /// that hold the two ends of the part to keep.
    static let track: CGFloat = 4
    static let knob: CGFloat = 16
    static let clipEdge = CGSize(width: 12, height: 40)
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
}

/// What was not yet written at the second that is heard, under the page's own paper.
enum Veil {
    /// How much of the ink the paper covers: enough left to see that something will come.
    static let strength: Float = 0.75
    /// How much wider than the ink it lies, so the ink's soft edge is not left as an outline.
    static let edge: CGFloat = 1.5
}

extension Color {
    /// The dark blue of the lettering on a mark.
    static let ink = Color(red: 0.102, green: 0.102, blue: 0.192)
    /// The highlighter's stroke under the one current thing: the chosen row of the side bar, the
    /// page on screen in the strip. On a dark screen it is dimmed, so the light word over it reads.
    static let marker = Color(UIColor { UIColor(red: 0.863, green: 0.996, blue: 0.329, alpha: $0.userInterfaceStyle == .dark ? 0.35 : 1) })
    /// The one colour of the interface: the key that acts, the ring of what is chosen, a sheet's tick.
    static let accent = Color(red: 0.294, green: 0.463, blue: 0.961)
    /// A picture on a key: at rest, on, and the body of a tool that is in hand.
    static let icon = Color(UIColor.pair(0x464E5E, 0xC3C8D2))
    static let iconOn = Color(UIColor.pair(0x14161C, 0xFFFFFF))
    static let iconBody = Color(UIColor.pair(0xD9DCE3, 0x5A606C))
    /// A grey sheet, whose rows stand on white cards.
    static let ground = Color(.systemGroupedBackground)
    /// A box that floats over a page.
    static let box = Color(UIColor { $0.userInterfaceStyle == .dark ? .secondarySystemBackground : .white })
    /// The ground of the chosen row of a list.
    static let chosen = Color(UIColor.pair(0xE8EBEF, 0x3A3A3E))
    /// The ground of the one key that acts on a screen; what is written on it is white.
    static let keyFill = accent
    /// For what can be taken back but is worth a second look: moving to the trash.
    static let caution = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.961, green: 0.620, blue: 0.043, alpha: 1) : UIColor(red: 0.478, green: 0.306, blue: 0, alpha: 1) })
    /// For what cannot be undone.
    static let danger = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 1, green: 0.55, blue: 0.5, alpha: 1) : UIColor(red: 0.663, green: 0.196, blue: 0.149, alpha: 1) })

    // The words: what is read first, what explains it, and what only accompanies.
    static let text = Color(UIColor.text)
    static let text2 = Color(UIColor.text2)
    static let text3 = Color(UIColor.text3)
    /// A line between two things, and the one around a thing.
    static let hair = text.opacity(0.08)
    static let edge = text.opacity(0.1)
    /// The outline of a control with nothing in it: an empty mark, a place to add a page.
    static let outline = text.opacity(0.22)
    /// The ground a page lies on.
    static let desk = Color(UIColor.desk)
    /// The ground of a bar beside the content: the library's side bar, the page strip.
    static let side = Color(UIColor.side)
    /// A step up from the surface: a field to type in, a key that is on, a small picture's box.
    static let field = Color(UIColor { $0.userInterfaceStyle == .dark ? .tertiarySystemBackground : UIColor(red: 0.941, green: 0.945, blue: 0.961, alpha: 1) })
    /// The colour the student gave a subject, by its name in `Subject.palette`.
    static func subject(_ name: String?, shade: Int? = nil) -> Color { Color(UIColor.subject(name, shade: shade)) }
    /// The ground of a small sign in a subject's colour, pale enough for dark words over it.
    static func pale(_ colour: Color) -> Color { colour.opacity(0.18) }
    /// The ground of a row that what is dragged would land on.
    static let landing = text.opacity(0.12)
    /// The body of a writing tool drawn in the bar, and the wood of a pencil.
    static let toolBody = Color(UIColor { $0.userInterfaceStyle == .dark ? .systemGray4 : .white })
    static let pencilWood = Color(red: 0.91, green: 0.82, blue: 0.67)
    /// A colour as the writing tools keep it: red, green, blue and, if given, alpha.
    init(ink: [CGFloat]) {
        let part = { (i: Int) in ink.indices.contains(i) ? Double(ink[i]) : (i == 3 ? 1 : 0) }
        self.init(.sRGB, red: part(0), green: part(1), blue: part(2), opacity: part(3))
    }

    /// A word that is a key: the accent, a step darker where the screen is light, so that it reads.
    static let link = Color(UIColor.pair(0x3B63DB, 0x8FAAFF))
    /// Over what is behind a bar or a card that was opened over it.
    static let scrim = Color.black.opacity(0.25)
    /// The band a slide has at its head, in the small drawing that offers to bring slides in.
    static let slideHead = Color(red: 0.06, green: 0.23, blue: 0.36)
}

extension UIColor {
    /// One colour on a light screen and another on a dark one, as 0xRRGGBB.
    nonisolated static func pair(_ light: Int, _ dark: Int) -> UIColor {
        UIColor {
            let hex = $0.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
    }

    static let text = UIColor { $0.userInterfaceStyle == .dark ? .label : UIColor(red: 0.090, green: 0.098, blue: 0.122, alpha: 1) }
    static let text2 = UIColor { $0.userInterfaceStyle == .dark ? .secondaryLabel : UIColor(red: 0.275, green: 0.306, blue: 0.369, alpha: 1) }
    static let text3 = UIColor { $0.userInterfaceStyle == .dark ? .secondaryLabel : UIColor(red: 0.357, green: 0.392, blue: 0.455, alpha: 1) }
    static let desk = UIColor { $0.userInterfaceStyle == .dark ? .secondarySystemBackground : UIColor(red: 0.929, green: 0.933, blue: 0.949, alpha: 1) }
    static let side = UIColor { $0.userInterfaceStyle == .dark ? .secondarySystemBackground : UIColor(red: 0.965, green: 0.965, blue: 0.973, alpha: 1) }
    /// The line around a page on the desk.
    static let pageEdge = UIColor { $0.userInterfaceStyle == .dark ? .separator : UIColor(red: 0.078, green: 0.078, blue: 0.169, alpha: 0.08) }
    /// What a search found, marked on the page: light blue, over white slides and dark paper alike.
    static let found = UIColor(red: 0.30, green: 0.68, blue: 1, alpha: 1)
    static let edge = UIColor { $0.userInterfaceStyle == .dark ? .separator : UIColor(red: 0.078, green: 0.078, blue: 0.169, alpha: 0.1) }

    /// The hues of the six colours of a subject, a little muted so that a dot of one sits
    /// quietly beside a name on a light screen and on a dark one.
    static func hue(_ colour: SubjectColour) -> UIColor {
        switch colour {
        case .red: UIColor(red: 0.784, green: 0.278, blue: 0.235, alpha: 1)
        case .orange: UIColor(red: 0.851, green: 0.510, blue: 0.169, alpha: 1)
        case .yellow: UIColor(red: 0.824, green: 0.667, blue: 0.157, alpha: 1)
        case .green: UIColor(red: 0.306, green: 0.604, blue: 0.357, alpha: 1)
        case .blue: UIColor(red: 0.231, green: 0.435, blue: 0.831, alpha: 1)
        case .purple: UIColor(red: 0.478, green: 0.333, blue: 0.780, alpha: 1)
        }
    }

    /// The colour of a subject by its stored name. A subject with no colour, or with one this
    /// build does not know, has a neutral dot.
    static func subject(_ name: String?, shade: Int? = nil) -> UIColor {
        if let shade, Shade.has(shade) {
            let (hue, saturation, brightness) = Shade.parts(shade)
            return UIColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1)
        }
        return SubjectColour(stored: name).map(hue) ?? UIColor { UIColor.text.resolvedColor(with: $0).withAlphaComponent(0.22) }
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
        case .title: 28
        case .heading: 17
        case .body: 16
        case .label: 15
        case .name: 14.5
        case .note: 14
        case .small: 13
        case .date: 12.5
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
    case regular = "Rubik-Regular"
    case medium = "Rubik-Medium"
}

extension Font {
    /// The app's typeface (the files in `App/Fonts`) at a step of the scale. It falls back to
    /// the system's where the file is missing.
    static func app(_ step: TextStep, _ weight: TextWeight = .regular) -> Font {
        .custom(weight.rawValue, size: step.size, relativeTo: step.style)
    }

    /// The name of a screen or a sheet: the one place the heavier weight is used.
    static func appTitle(_ step: TextStep) -> Font {
        .custom("Rubik-SemiBold", size: step.size, relativeTo: step.style)
    }

    // The system's pictures, in the few sizes the app uses.
    /// In a bar of keys.
    static let iconBar = Font.system(size: 19)
    /// In the bar of writing tools: undo, redo and its last key.
    static let iconTool = Font.system(size: 22)
    /// At the start of a row, and inside a key beside its word.
    static let iconRow = Font.system(size: 17)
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
/// goes fades. With Reduce Motion on nothing moves: it fades.
enum Motion {
    /// An answer to a touch.
    static var quick: Animation? { curve(0.15) }
    /// Something that arrives or leaves.
    static var calm: Animation? { curve(0.25) }
    /// A key under a finger: it gives, and comes back a little past itself.
    static var give: Animation? { spring(0.25, 0.7) }
    /// A box that grows, a line that slides from one tool to another, cards that make room.
    static var move: Animation? { spring(0.32, 0.82) }
    /// What opens from the pencil's tip or from under a finger.
    static var open: Animation? { spring(0.3, 0.72) }
    /// How far a thing that arrives rises as it fades in.
    static let rise: CGFloat = Space.s2
    /// How much a pressed row or card gives, and a small key.
    static var press: CGFloat { isStill ? 1 : 0.97 }
    static var pressKey: CGFloat { isStill ? 1 : 0.88 }
    /// How small a thing is when it starts to open.
    static var seed: CGFloat { isStill ? 1 : 0.6 }

    /// A new card or row grows into its place, and one that goes only fades.
    static var grown: AnyTransition {
        .asymmetric(insertion: .scale(scale: isStill ? 1 : 0.9).combined(with: .opacity), removal: .opacity)
    }

    static var isStill: Bool { UIAccessibility.isReduceMotionEnabled }

    private static func curve(_ seconds: Double) -> Animation? {
        isStill ? .easeOut(duration: 0.15) : .timingCurve(0.22, 1, 0.36, 1, duration: seconds)
    }

    private static func spring(_ response: Double, _ damping: Double) -> Animation? {
        isStill ? .easeOut(duration: 0.15) : .spring(response: response, dampingFraction: damping)
    }
}

/// What floats over the page: a soft, colourless shadow on a light screen, and on a dark one only
/// its line, since there depth is a step of the surface.
struct Lifted: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.13), radius: 7, y: 3)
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
            .scaleEffect(configuration.isPressed ? (isKey ? Motion.pressKey : Motion.press) : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(Motion.give, value: configuration.isPressed)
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
    static let stickers: [UIColor] = [0xB3372F, 0x9A4A00, 0x8A6400, 0x2F6B3A, 0x2B5C9E, 0x6A4398].map { hex(UInt32($0)) }

    private static func hex(_ code: UInt32) -> UIColor {
        let red = CGFloat((code >> 16) & 255), green = CGFloat((code >> 8) & 255), blue = CGFloat(code & 255)
        return UIColor(red: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
    }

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
    /// Behind letters that were marked.
    static let marker: [CGFloat] = [1, 0.902, 0.42, 1]
    static let behinds: [(name: String, parts: [CGFloat])] = [("צהוב", marker), ("ירוק", [0.71, 0.929, 0.686, 1]), ("כחול", [0.686, 0.859, 1, 1]),
                                                              ("ורוד", [1, 0.765, 0.835, 1]), ("אפור", [0.86, 0.86, 0.86, 1])]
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
