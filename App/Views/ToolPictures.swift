import SwiftUI

/// A writing tool drawn as the thing it is, standing with its tip up: a ball pen, a fountain
/// pen with its nib, a pencil with its wood and lead, a highlighter with its slanted tip, an
/// eraser, the lasso's loop, two figures, a roll of tape, a pointer of light and a hand. The tip of a tool that writes is filled with the colour it
/// writes in, so a row of them shows each tool's colour at a glance.
struct ToolPicture: View {
    let kind: ToolKind
    /// The colour the tool writes in; nil for a tool that has none.
    var colour: Color?

    var body: some View {
        // The colours it is drawn in: its outline, its body, a pencil's wood, an eraser's rubber.
        let (outline, toolBody, pencilWood, rubber) = (Color.text2, Color.toolBody, Color.pencilWood, Color.text.opacity(0.16))
        let (kind, ink) = (kind, colour ?? Color.text2)
        return Canvas { context, size in
            // Drawn in a box of 30 by 56 and brought to the frame's size.
            context.scaleBy(x: size.width / 30, y: size.height / 56)
            let edge = StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
            func shape(_ points: [(CGFloat, CGFloat)]) -> Path {
                var path = Path()
                path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                path.closeSubpath()
                return path
            }
            func paint(_ path: Path, _ fill: Color) {
                context.fill(path, with: .color(fill))
                context.stroke(path, with: .color(outline), style: edge)
            }
            func line(_ a: (CGFloat, CGFloat), _ b: (CGFloat, CGFloat), _ colour: Color) {
                var path = Path()
                path.move(to: CGPoint(x: a.0, y: a.1))
                path.addLine(to: CGPoint(x: b.0, y: b.1))
                context.stroke(path, with: .color(colour), style: edge)
            }
            switch kind {
            case .ballPen:
                paint(Path(CGRect(x: 9, y: 20, width: 12, height: 40)), toolBody)
                paint(Path(CGRect(x: 9, y: 27, width: 12, height: 5)), ink) // a band of its colour
                paint(shape([(9, 20), (13.5, 5), (16.5, 5), (21, 20)]), toolBody)
                paint(shape([(11.7, 11), (13.5, 5), (15, 1.5), (16.5, 5), (18.3, 11)]), ink)
            case .fountainPen:
                paint(Path(CGRect(x: 8, y: 25, width: 14, height: 35)), toolBody)
                paint(shape([(9.5, 25), (11, 18), (19, 18), (20.5, 25)]), toolBody)
                paint(shape([(11, 18), (9, 11.5), (15, 1.5), (21, 11.5), (19, 18)]), ink)
                // The slit of the nib and the hole it ends in.
                line((15, 4.5), (15, 12), toolBody)
                context.fill(Path(ellipseIn: CGRect(x: 13.8, y: 11.8, width: 2.4, height: 2.4)), with: .color(toolBody))
            case .pencil:
                paint(Path(CGRect(x: 9, y: 22, width: 12, height: 38)), toolBody)
                line((13, 23), (13, 60), outline.opacity(0.45))
                line((17, 23), (17, 60), outline.opacity(0.45))
                paint(shape([(9, 22), (13, 9), (17, 9), (21, 22)]), pencilWood)
                paint(shape([(13, 9), (15, 2), (17, 9)]), ink)
            case .highlighter:
                paint(Path(roundedRect: CGRect(x: 5, y: 26, width: 20, height: 36), cornerRadius: 3), toolBody)
                paint(Path(CGRect(x: 9, y: 18, width: 12, height: 8)), toolBody)
                paint(shape([(10, 18), (10, 8.5), (20, 3), (20, 18)]), ink)
            case .eraser:
                paint(Path(roundedRect: CGRect(x: 6, y: 9, width: 18, height: 53), cornerRadius: 4), rubber)
                paint(Path(CGRect(x: 6, y: 27, width: 18, height: 35)), toolBody)
                line((6, 33), (24, 33), outline)
            case .lasso:
                context.stroke(Path(ellipseIn: CGRect(x: 3, y: 10, width: 24, height: 19)), with: .color(outline),
                               style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [3.2, 3.2]))
                var tail = Path()
                tail.move(to: CGPoint(x: 9.5, y: 28))
                tail.addQuadCurve(to: CGPoint(x: 13, y: 43), control: CGPoint(x: 6, y: 36))
                context.stroke(tail, with: .color(outline), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                context.fill(Path(ellipseIn: CGRect(x: 7.3, y: 25.6, width: 4.4, height: 4.4)), with: .color(outline))
            case .shapes:
                let line = StrokeStyle(lineWidth: 2, lineJoin: .round)
                context.stroke(Path(CGRect(x: 3, y: 10, width: 17, height: 17)), with: .color(ink), style: line)
                let round = Path(ellipseIn: CGRect(x: 11, y: 20, width: 17, height: 17))
                context.fill(round, with: .color(toolBody))
                context.stroke(round, with: .color(ink), style: line)
            case .tape:
                paint(Path(ellipseIn: CGRect(x: 2, y: 10, width: 26, height: 26)), ink)
                paint(Path(ellipseIn: CGRect(x: 10, y: 18, width: 10, height: 10)), toolBody)
                paint(shape([(15, 36), (28, 23), (28, 44), (24, 41), (20, 44), (15, 41)]), ink)
            case .laser:
                paint(Path(roundedRect: CGRect(x: 9, y: 22, width: 12, height: 40), cornerRadius: 2), toolBody)
                paint(Path(CGRect(x: 11, y: 17, width: 8, height: 5)), toolBody)
                paint(Path(ellipseIn: CGRect(x: 12.5, y: 31, width: 5, height: 5)), ink)
                context.fill(Path(ellipseIn: CGRect(x: 10, y: 3, width: 10, height: 10)), with: .color(ink.opacity(0.3)))
                context.fill(Path(ellipseIn: CGRect(x: 12.5, y: 5.5, width: 5, height: 5)), with: .color(ink))
            case .hand:
                context.draw(Text(Image(systemName: "hand.raised")).font(.system(size: 25)).foregroundStyle(outline), at: CGPoint(x: 15, y: 25))
            }
        }
        .frame(width: Size.tool.width, height: Size.tool.height)
        .accessibilityHidden(true)
    }
}

extension ToolKind {
    /// The tool in a row of words.
    var icon: String {
        switch self {
        case .ballPen: "pencil.tip"
        case .fountainPen: "paintbrush.pointed"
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
