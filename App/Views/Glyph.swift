import SwiftUI

/// The pictures of the tools and of the keys beside them, drawn by the app in one line: a tool lies
/// on a slant with its tip down, as it is held. Off, it is a thin grey line with a soft body; the one
/// in hand is nearly black, and its tip wears the colour it writes in.
nonisolated enum Glyph: CaseIterable {
    case ballPen, fountainPen, calligraphy, pencil, highlighter, eraser, lasso, shapes, tape, laser, hand
    case text, plus, mic, window, ruler, undo, redo, more, pages

    /// What an area is filled with.
    enum Fill { case none, soft, ink, paper, line }

    /// One line of the picture, in a box of 24 by 24: moves, lines, curves and closings.
    struct Part {
        let way: String
        let fill: Fill
        let stroke: CGFloat
        let dash: [CGFloat]

        init(_ way: String, fill: Fill = .none, stroke: CGFloat = 1.5, dash: [CGFloat] = []) {
            (self.way, self.fill, self.stroke, self.dash) = (way, fill, stroke, dash)
        }

        var path: Path {
            var path = Path(), numbers = Scanner(string: way)
            numbers.charactersToBeSkipped = CharacterSet(charactersIn: " ")
            func point() -> CGPoint { CGPoint(x: numbers.scanDouble() ?? 0, y: numbers.scanDouble() ?? 0) }
            while let step = numbers.scanCharacter() {
                switch step {
                case "M": path.move(to: point())
                case "L": path.addLine(to: point())
                case "C":
                    let (first, second) = (point(), point())
                    path.addCurve(to: point(), control1: first, control2: second)
                default: path.closeSubpath()
                }
            }
            return path
        }
    }

    var parts: [Part] {
        switch self {
        case .ballPen: [
            Part("M16.6 1.75C17.38 0.97 18.64 0.97 19.42 1.75L22.25 4.58C23.03 5.36 23.03 6.62 22.25 7.4L12 17.66L6.34 12Z", fill: .soft),
            Part("M6.34 12L12 17.66L6.91 19.92C6.54 20.06 6.13 19.98 5.85 19.71L4.29 18.15C4.02 17.87 3.94 17.46 4.08 17.09Z", fill: .ink),
            Part("M13.77 4.58L19.42 10.23"),
            Part("M22.25 7.4L23.38 8.54L18.29 13.63"),
            Part("M5.07 18.93L3.66 20.34"),
        ]
        case .fountainPen: [
            Part("M17.09 1.53C17.68 0.95 18.63 0.95 19.21 1.53L22.47 4.79C23.05 5.37 23.05 6.32 22.47 6.91L15.39 13.98L10.02 8.61Z", fill: .soft),
            Part("M10.59 9.17L14.83 13.41L12.71 15.54L8.46 11.29Z", fill: .soft),
            Part("M8.46 11.29L12.71 15.54L10.8 19.28L2.81 21.19L4.72 13.2Z", fill: .ink),
            Part("M2.81 21.19L6.7 17.3"),
            Part("M7.76 17.23C7.48 17.51 7.04 17.51 6.77 17.23C6.49 16.96 6.49 16.52 6.77 16.24C7.04 15.97 7.48 15.97 7.76 16.24C8.03 16.52 8.03 16.96 7.76 17.23Z"),
        ]
        case .calligraphy: [
            Part("M17.09 1.53C17.68 0.95 18.63 0.95 19.21 1.53L22.47 4.79C23.05 5.37 23.05 6.32 22.47 6.91L13.4 15.98L8.02 10.6Z", fill: .soft),
            Part("M8.02 10.6L13.4 15.98L6.9 21.3L2.7 17.1Z", fill: .ink),
            Part("M4.8 19.2L9 15"),
            Part("M14.6 4L20 9.4"),
        ]
        case .pencil: [
            Part("M16.95 1.39C17.54 0.81 18.49 0.81 19.07 1.39L22.61 4.93C23.19 5.51 23.19 6.46 22.61 7.05L11.65 18.01L5.99 12.35Z", fill: .soft),
            Part("M14.97 3.37L20.63 9.03"),
            Part("M16.88 5.28L7.9 14.26M18.72 7.12L9.74 16.1"),
            Part("M5.99 12.35L11.65 18.01L4.15 21.12C3.79 21.25 3.39 21.16 3.12 20.88C2.84 20.61 2.75 20.21 2.88 19.85Z", fill: .paper),
            Part("M4.01 17.16L6.84 19.99L4.15 21.12C3.79 21.25 3.39 21.16 3.12 20.88C2.84 20.61 2.75 20.21 2.88 19.85Z", fill: .ink),
        ]
        case .highlighter: [
            Part("M16.6 1.04C17.18 0.45 18.13 0.45 18.72 1.04L22.96 5.28C23.55 5.87 23.55 6.82 22.96 7.4L14.83 15.54L8.46 9.17Z", fill: .soft),
            Part("M8.46 9.17L14.83 15.54L10.44 17.52L6.48 13.56Z", fill: .soft),
            Part("M6.84 13.91L10.09 17.16L7.55 19.71L1.89 18.86Z", fill: .ink),
        ]
        case .eraser: [
            Part("M14.47 2.45C15.45 1.48 17.03 1.48 18.01 2.45L21.55 5.99C22.52 6.97 22.52 8.55 21.55 9.53L14.47 16.6L7.4 9.53Z", fill: .soft),
            Part("M7.4 9.53L14.47 16.6L10.23 20.84C9.26 21.82 7.67 21.82 6.7 20.84L3.16 17.3C2.18 16.33 2.18 14.74 3.16 13.77Z", fill: .ink),
        ]
        case .lasso: [
            Part("M3.5 3.5L20.5 3.5L20.5 20.5L3.5 20.5Z", fill: .soft, dash: [2.6, 2.2]),
            Part("M2.3 1.5L4.7 1.5C5.14 1.5 5.5 1.86 5.5 2.3L5.5 4.7C5.5 5.14 5.14 5.5 4.7 5.5L2.3 5.5C1.86 5.5 1.5 5.14 1.5 4.7L1.5 2.3C1.5 1.86 1.86 1.5 2.3 1.5Z", fill: .paper),
            Part("M19.3 1.5L21.7 1.5C22.14 1.5 22.5 1.86 22.5 2.3L22.5 4.7C22.5 5.14 22.14 5.5 21.7 5.5L19.3 5.5C18.86 5.5 18.5 5.14 18.5 4.7L18.5 2.3C18.5 1.86 18.86 1.5 19.3 1.5Z", fill: .paper),
            Part("M2.3 18.5L4.7 18.5C5.14 18.5 5.5 18.86 5.5 19.3L5.5 21.7C5.5 22.14 5.14 22.5 4.7 22.5L2.3 22.5C1.86 22.5 1.5 22.14 1.5 21.7L1.5 19.3C1.5 18.86 1.86 18.5 2.3 18.5Z", fill: .paper),
            Part("M19.3 18.5L21.7 18.5C22.14 18.5 22.5 18.86 22.5 19.3L22.5 21.7C22.5 22.14 22.14 22.5 21.7 22.5L19.3 22.5C18.86 22.5 18.5 22.14 18.5 21.7L18.5 19.3C18.5 18.86 18.86 18.5 19.3 18.5Z", fill: .paper),
        ]
        case .shapes: [
            Part("M21.5 8C21.5 11.31 18.81 14 15.5 14C12.19 14 9.5 11.31 9.5 8C9.5 4.69 12.19 2 15.5 2C18.81 2 21.5 4.69 21.5 8Z", fill: .soft),
            Part("M3.6 6L11.9 6C12.78 6 13.5 6.72 13.5 7.6L13.5 15.9C13.5 16.78 12.78 17.5 11.9 17.5L3.6 17.5C2.72 17.5 2 16.78 2 15.9L2 7.6C2 6.72 2.72 6 3.6 6Z", fill: .soft),
            Part("M15.7 11.5L22 22L9.5 22Z", fill: .soft),
        ]
        case .tape: [
            Part("M18.36 -0.02L18.43 1.75L20.27 1.89L20.34 3.66L22.11 3.73L22.25 5.57L24.02 5.64L14.12 15.54L8.46 9.88Z", fill: .ink),
            Part("M10.94 12.35L16.6 18.01L8.82 25.79L8.75 24.02L6.91 23.88L6.84 22.11L5.07 22.04L4.93 20.2L3.16 20.13Z", fill: .soft),
        ]
        case .laser: [
            Part("M17.66 2.1C18.24 1.51 19.19 1.51 19.78 2.1L21.9 4.22C22.49 4.81 22.49 5.76 21.9 6.34L14.47 13.77L10.23 9.53Z", fill: .soft),
            Part("M10.94 10.23L13.77 13.06L12 14.83L9.17 12Z", fill: .soft),
            Part("M10.59 13.41L7.4 16.6"),
            Part("M7.33 20.49C6.28 21.54 4.57 21.54 3.51 20.49C2.46 19.43 2.46 17.72 3.51 16.67C4.57 15.61 6.28 15.61 7.33 16.67C8.39 17.72 8.39 19.43 7.33 20.49Z", fill: .ink),
            Part("M17.66 6.34L15.89 8.11"),
        ]
        case .hand: [
            Part("M9 13L9 4.7C9 3.76 9.76 3 10.7 3C11.64 3 12.4 3.76 12.4 4.7L12.4 10M12.4 10.3L12.4 9.2C12.4 8.32 13.12 7.6 14 7.6C14.88 7.6 15.6 8.32 15.6 9.2L15.6 10.8M15.6 11L15.6 10.4C15.6 9.57 16.27 8.9 17.1 8.9C17.93 8.9 18.6 9.57 18.6 10.4L18.6 15.3C18.6 19.3 16.3 22 12.4 22C9.4 22 7.8 20.7 6.4 18.2L3.8 13.7C2.9 12.1 4.8 10.7 6.1 12L9 15", fill: .soft),
        ]
        case .text: [
            Part("M2.5 7L2.5 4.5L13.5 4.5L13.5 7M8 4.5L8 19M5.5 19L10.5 19", stroke: 2),
            Part("M17.5 9.5L17.5 16.8C17.49 17.63 17.95 18.4 18.69 18.78C19.43 19.16 20.33 19.09 21 18.6M14.7 12.5L21 12.5", stroke: 2),
        ]
        case .plus: [
            Part("M22 12C22 17.52 17.52 22 12 22C6.48 22 2 17.52 2 12C2 6.48 6.48 2 12 2C17.52 2 22 6.48 22 12Z"),
            Part("M12 7.5L12 16.5M7.5 12L16.5 12"),
        ]
        case .mic: [
            Part("M12 1.5L12 1.5C13.93 1.5 15.5 3.07 15.5 5L15.5 11C15.5 12.93 13.93 14.5 12 14.5L12 14.5C10.07 14.5 8.5 12.93 8.5 11L8.5 5C8.5 3.07 10.07 1.5 12 1.5Z", fill: .soft),
            Part("M5 11C5 14.87 8.13 18 12 18C15.87 18 19 14.87 19 11M12 18L12 22M8.5 22L15.5 22"),
        ]
        case .window: [
            Part("M4.5 3L19.5 3C20.6 3 21.5 3.9 21.5 5L21.5 18C21.5 19.1 20.6 20 19.5 20L4.5 20C3.4 20 2.5 19.1 2.5 18L2.5 5C2.5 3.9 3.4 3 4.5 3Z", fill: .soft),
            Part("M5.5 14.5C8.5 7.5 11.5 15.5 14 8.5"),
            Part("M18.8 13.8C18.8 16.01 17.01 17.8 14.8 17.8C12.59 17.8 10.8 16.01 10.8 13.8C10.8 11.59 12.59 9.8 14.8 9.8C17.01 9.8 18.8 11.59 18.8 13.8Z", fill: .paper),
            Part("M14.8 12L14.8 15.6M13 13.8L16.6 13.8M17.7 16.7L21 20"),
        ]
        case .ruler: [
            Part("M19.07 -0.02L24.02 4.93C24.61 5.51 24.61 6.46 24.02 7.05L7.05 24.02C6.46 24.61 5.51 24.61 4.93 24.02L-0.02 19.07C-0.61 18.49 -0.61 17.54 -0.02 16.95L16.95 -0.02C17.54 -0.61 18.49 -0.61 19.07 -0.02Z", fill: .soft),
            Part("M14.83 2.1L17.66 4.93M12 4.93L13.77 6.7M9.17 7.76L12 10.59M6.34 10.59L8.11 12.35M3.51 13.41L6.34 16.24"),
        ]
        case .undo: [
            Part("M4 9L15 9C17.76 9 20 11.24 20 14C20 16.76 17.76 19 15 19L12 19M4 9L8.5 4.5M4 9L8.5 13.5"),
        ]
        case .redo: [
            Part("M20 9L9 9C6.24 9 4 11.24 4 14C4 16.76 6.24 19 9 19L12 19M20 9L15.5 4.5M20 9L15.5 13.5"),
        ]
        case .more: [
            Part("M22 12C22 17.52 17.52 22 12 22C6.48 22 2 17.52 2 12C2 6.48 6.48 2 12 2C17.52 2 22 6.48 22 12Z"),
            Part("M8.8 12C8.8 12.72 8.22 13.3 7.5 13.3C6.78 13.3 6.2 12.72 6.2 12C6.2 11.28 6.78 10.7 7.5 10.7C8.22 10.7 8.8 11.28 8.8 12Z", fill: .line, stroke: 0),
            Part("M13.3 12C13.3 12.72 12.72 13.3 12 13.3C11.28 13.3 10.7 12.72 10.7 12C10.7 11.28 11.28 10.7 12 10.7C12.72 10.7 13.3 11.28 13.3 12Z", fill: .line, stroke: 0),
            Part("M17.8 12C17.8 12.72 17.22 13.3 16.5 13.3C15.78 13.3 15.2 12.72 15.2 12C15.2 11.28 15.78 10.7 16.5 10.7C17.22 10.7 17.8 11.28 17.8 12Z", fill: .line, stroke: 0),
        ]
        case .pages: [
            Part("M4.5 6.5L13 6.5C14.1 6.5 15 7.4 15 8.5L15 19.5C15 20.6 14.1 21.5 13 21.5L4.5 21.5C3.4 21.5 2.5 20.6 2.5 19.5L2.5 8.5C2.5 7.4 3.4 6.5 4.5 6.5Z", fill: .soft),
            Part("M8 6.5L8 4.5C8 3.4 8.9 2.5 10 2.5L19.5 2.5C20.6 2.5 21.5 3.4 21.5 4.5L21.5 16C21.5 17.1 20.6 18 19.5 18L15 18"),
        ]
        }
    }
}

struct GlyphView: View {
    let glyph: Glyph
    /// The one in hand, or a key whose panel is open.
    var on = false
    /// The colour a tool in hand writes in; nil for one that has none.
    var ink: Color?
    /// Its tip wears that colour in the case too.
    var inked = false

    /// Read once: every key of the bar is drawn again with each tool that is taken.
    private static var read: [Glyph: [(path: Path, part: Glyph.Part)]] = [:]

    var body: some View {
        // One over the other: the colour comes in, and does not jump.
        ZStack {
            draw(on: false).opacity(on ? 0 : 1)
            draw(on: true).opacity(on ? 1 : 0)
        }
        .frame(width: Size.glyph, height: Size.glyph)
        .accessibilityHidden(true)
    }

    private func draw(on: Bool) -> some View {
        let parts = Self.read[glyph] ?? glyph.parts.map { ($0.path, $0) }
        Self.read[glyph] = parts
        let line = on ? Color.iconOn : Color.icon, soft = on ? Color.iconBody : Color.field, ink = on || inked ? ink ?? soft : soft
        return Canvas { context, size in
            // Lines run a little over the box at its corners.
            context.scaleBy(x: size.width / 26, y: size.height / 26)
            context.translateBy(x: 1, y: 1)
            for (path, part) in parts {
                switch part.fill {
                case .none: break
                case .soft: context.fill(path, with: .color(soft))
                case .ink: context.fill(path, with: .color(ink))
                case .paper: context.fill(path, with: .color(.box))
                case .line: context.fill(path, with: .color(line))
                }
                if part.stroke > 0 {
                    context.stroke(path, with: .color(line), style: StrokeStyle(lineWidth: part.stroke, lineCap: .round, lineJoin: .round, dash: part.dash))
                }
            }
        }
    }
}

extension ToolKind {
    var glyph: Glyph {
        switch self {
        case .ballPen: .ballPen
        case .fountainPen: .fountainPen
        case .calligraphy: .calligraphy
        case .pencil: .pencil
        case .highlighter: .highlighter
        case .eraser: .eraser
        case .lasso: .lasso
        case .shapes: .shapes
        case .tape: .tape
        case .laser: .laser
        case .hand: .hand
        }
    }
}

extension ToolKind {
    /// The tool in a row of words.
    var icon: String {
        switch self {
        case .ballPen: "pencil.tip"
        case .fountainPen: "paintbrush.pointed"
        case .calligraphy: "paintbrush"
        case .pencil: "pencil"
        case .highlighter: "highlighter"
        case .eraser: "eraser"
        case .lasso: "lasso"
        case .shapes: "square.on.circle"
        case .tape: "rectangle.dashed"
        case .laser: "rays"
        case .hand: "hand.raised"
        }
    }
}
