import SwiftUI

// What the panels of the shapes, the tape and the laser are made of.

/// Something small to choose by how it looks: a figure, a pattern. The chosen one stands on
/// a step of the surface.
struct MarkKey<Mark: View>: View {
    let name: String
    let chosen: Bool
    let action: () -> Void
    @ViewBuilder let mark: Mark

    var body: some View {
        Button(action: action) {
            mark
                .frame(width: Size.control, height: Size.control)
                .background { if chosen { RoundedRectangle(cornerRadius: Radius.key).fill(Color.field) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(name)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// A figure, small, as the shapes tool draws it now.
struct FigureMark: View {
    let figure: Figure
    let style: ToolStyle

    var body: some View {
        Canvas { context, size in
            var own = style
            (own.figure, own.customWidth, own.line, own.outlined, own.fill) = (figure, 1.8, .solid, true, nil)
            let wide = CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 5)
            let (a, b) = figure.isLine ? (CGPoint(x: wide.minX, y: wide.maxY), CGPoint(x: wide.maxX, y: wide.minY)) : (wide.origin, CGPoint(x: wide.maxX, y: wide.maxY))
            guard case .shape(var body) = PageDrawing.figure(from: a, to: b, style: own).element.kind else { return }
            body.width = 1.8
            let laid = body.isLine ? body.laid(from: a, to: b) : (wide, body)
            let ink = Color.text.resolve(in: context.environment).cgColor
            context.withCGContext { laid.1.draw(in: laid.0, ink: { _ in ink }, on: $0) }
        }
        .frame(width: 32, height: 32)
        .accessibilityHidden(true)
    }
}

/// A piece of tape in a pattern and a colour.
struct TapeMark: View {
    let pattern: TapeBody.Pattern
    let colour: [CGFloat]

    var body: some View {
        Canvas { context, size in
            guard let strip = TapeBody.laid(along: [CGPoint(x: 0, y: size.height / 2), CGPoint(x: size.width, y: size.height / 2)],
                                            width: size.height, colour: colour, pattern: pattern), let tape = strip.tape else { return }
            context.withCGContext { tape.draw(in: strip.frame, on: $0) }
        }
        .frame(width: 32, height: 28)
        .clipShape(RoundedRectangle(cornerRadius: Radius.small))
        .accessibilityHidden(true)
    }
}

/// The figures to draw, side by side.
struct FigureKeys: View {
    @Bindable var tools: ToolState

    var body: some View {
        ForEach(Figure.allCases, id: \.self) { figure in
            MarkKey(name: figure.name, chosen: tools.style.figure == figure) { tools.style.figure = figure } mark: { FigureMark(figure: figure, style: tools.style) }
                .accessibilityIdentifier("tools.figure.\(figure.rawValue)")
        }
    }
}

/// How a line ends at each of its sides, and a key that swaps the two.
struct HeadChoices: View {
    @Bindable var tools: ToolState

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Choice(title: ToolWords.start, values: ShapeBody.Head.allCases, name: \.name, selection: $tools.style.startHead)
            Choice(title: ToolWords.end, values: ShapeBody.Head.allCases, name: \.name, selection: $tools.style.endHead)
            Button {
                var style = tools.style
                (style.startHead, style.endHead) = (style.endHead, style.startHead)
                tools.style = style
            } label: {
                Label(ToolWords.swap, systemImage: "arrow.left.arrow.right")
            }
            .buttonStyle(KeyStyle(wide: true))
            .accessibilityIdentifier("tools.swap")
        }
    }
}

/// What a closed figure is made of: the line around it, and the colour inside with its strength.
struct FillChoices: View {
    @Bindable var tools: ToolState
    @State private var picking = false
    /// How strong a colour is the first time it fills: what is written over it reads well.
    private static let soft: CGFloat = 0.3

    var body: some View {
        let fill = tools.style.fill, row = tools.style.colours(of: .shapes)
        VStack(alignment: .leading, spacing: 0) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Size.control, maximum: Size.control), spacing: 0)], alignment: .leading, spacing: 0) {
                Button { tools.style.fill = nil } label: {
                    Image(systemName: "circle.slash").font(.iconTool).foregroundStyle(Color.text2)
                        .overlay { if fill == nil { Circle().strokeBorder(Color.text, lineWidth: Size.ring).padding(-Space.s1) } }
                        .frame(width: Size.control, height: Size.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(ToolWords.noFill)
                .accessibilityAddTraits(fill == nil ? .isSelected : [])
                ForEach(row.indices, id: \.self) { index in
                    let chosen = fill.map { Color(ink: Array($0.prefix(3))) == Color(ink: Array(row[index].prefix(3))) } ?? false
                    Button { set(row[index]) } label: { Swatch(colour: Color(ink: tools.shown(row[index])), chosen: chosen) }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("\(ToolWords.fill) \(index + 1)")
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                        .accessibilityIdentifier("tools.fill.\(index)")
                }
                Button { picking = true } label: { PlusMark() }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(ToolWords.otherColour)
            }
            if let fill {
                Slider(value: Binding(get: { fill.count > 3 ? fill[3] : 1 }, set: { tools.style.fill = Array(fill.prefix(3)) + [$0] }), in: 0.1...1)
                    .frame(minHeight: Size.control)
                    .accessibilityLabel(ToolWords.opacity)
                Toggle(isOn: $tools.style.outlined) { Text(ToolWords.outlined).font(.app(.body)).foregroundStyle(Color.text) }
                    .frame(minHeight: Size.control)
            }
        }
        .sheet(isPresented: $picking) {
            ColourPicker(colour: tools.shown(fill ?? row[0])) { set(tools.kept($0)) }.presentationDetents([.medium, .large])
        }
    }

    private func set(_ colour: [CGFloat]) {
        tools.style.fill = Array(colour.prefix(3)) + [tools.style.fill.flatMap { $0.count > 3 ? $0[3] : nil } ?? Self.soft]
    }
}

/// Covers every strip of tape in the notebook, or opens them all.
struct CoverKey: View {
    let canvas: CanvasHandle?
    @State private var covers: Bool?

    var body: some View {
        Button {
            canvas?.view?.things.setAllTapes(open: covers == true)
            covers = canvas?.view?.things.tapesCover
        } label: {
            Label(covers == false ? ToolWords.coverAll : ToolWords.openAll, systemImage: covers == false ? "eye.slash" : "eye")
        }
        .buttonStyle(KeyStyle(wide: true))
        .disabled(covers == nil)
        .onAppear { covers = canvas?.view?.things.tapesCover }
        .accessibilityIdentifier("tools.cover")
    }
}
