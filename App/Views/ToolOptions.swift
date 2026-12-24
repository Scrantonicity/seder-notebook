import SwiftUI

/// The choices of the tool in hand that its row has no room for, in the panel the last key of the row
/// opens: what `ToolKind.panel` names, from the top down. A colour, a width and a fill open alone, each
/// from its own key. Every choice is kept by the tools themselves as it is made.
struct ToolOptions: View {
    /// As wide as a row of eight colours; narrower where the window is, and the row then runs on to
    /// a second one.
    static let width = 8 * Size.control + 2 * Space.s4

    @Bindable var tools: ToolState
    /// The pages, for what is done to all the tape on them.
    var canvas: CanvasHandle?
    /// Its colours alone, the chosen one of its widths alone, or the fill alone.
    var only: ToolOption?
    /// The pages of colours are open under a row of colours that stands among other choices.
    @State private var picks = false

    var body: some View {
        let kind = tools.tool
        ViewThatFits(in: .vertical) {
            choices(kind)
            ScrollView { choices(kind) }
        }
        .frame(minWidth: 6 * Size.control + 2 * Space.s4, idealWidth: Self.width, maxWidth: Self.width)
        .tint(switchTint)
        .accessibilityIdentifier("tools.options")
    }

    private func choices(_ kind: ToolKind) -> some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            ForEach(only.map { [$0] } ?? kind.panel.filter { tools.style.shows($0) }, id: \.self) { option in
                switch option {
                case .width: widths(kind)
                case .colour: colours(kind)
                case .line: LineChoice(tools: tools)
                case .smoothing: Choice(title: ToolWords.smoothing, values: Smoothing.allCases, name: \.name, selection: $tools.style.smoothing)
                case .eraserMode: Choice(title: ToolWords.eraserMode, values: EraserMode.allCases, name: \.name, selection: $tools.style.eraser)
                case .opacity:
                    section(ToolWords.opacity) {
                        Slider(value: $tools.style.opacity, in: 0.1...1)
                            .tint(switchTint)
                            .frame(minHeight: Size.control)
                            .accessibilityLabel(ToolWords.opacity)
                    }
                case .alwaysStraight: toggle(ToolWords.alwaysStraight, $tools.style.alwaysStraight)
                case .followsText: toggle(ToolWords.followsText, $tools.style.followsText)
                case .onlyMarker: toggle(ToolWords.onlyMarker, $tools.style.onlyMarker)
                case .backToPen: toggle(ToolWords.backToPen, $tools.style.backToPen)
                case .save: save
                case .figure: section(ToolWords.figure) { grid { FigureKeys(tools: tools) } }
                case .sides: Choice(title: ToolWords.sides, values: Array(ShapeBody.polygonSides), name: { "\($0)" }, selection: $tools.style.sides)
                case .route: Choice(title: ToolWords.route, values: ShapeBody.Route.allCases, name: \.name, selection: $tools.style.route)
                case .heads: HeadChoices(tools: tools)
                case .fill: section(ToolWords.fill) { FillChoices(tools: tools) }
                case .pattern:
                    section(ToolWords.pattern) {
                        grid {
                            ForEach(TapeBody.Pattern.allCases, id: \.self) { pattern in
                                MarkKey(name: pattern.name, chosen: tools.style.pattern == pattern) { tools.style.pattern = pattern } mark: {
                                    TapeMark(pattern: pattern, colour: tools.style.ink(of: kind))
                                }
                            }
                        }
                    }
                case .trail: Choice(values: [false, true], name: { $0 ? ToolWords.dot : ToolWords.trail }, selection: $tools.style.dot)
                case .cover: CoverKey(canvas: canvas)
                case .loop: Choice(title: ToolWords.loop, values: [false, true], name: { $0 ? ToolWords.boxLoop : ToolWords.freeLoop }, selection: $tools.style.boxed)
                }
            }
        }
        .padding(Space.s4)
    }

    private func grid(@ViewBuilder _ keys: () -> some View) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Size.control, maximum: Size.control), spacing: 0)], alignment: .leading, spacing: 0, content: keys)
    }

    private var switchTint: Color { Color.accent }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Heading(title: title)
            content()
        }
    }

    /// The three widths, and how wide the chosen one is. For the eraser these are its sizes.
    private func widths(_ kind: ToolKind) -> some View {
        section(kind == .eraser ? ToolWords.size : ToolWords.width) {
            if only != .width { WidthDots(tools: tools) }
            if kind != .eraser { WidthSetter(tools: tools) }
            if tools.style.sizes != nil {
                Button(ToolWords.ownWidths) { tools.resetWidths() }
                    .buttonStyle(KeyStyle(wide: true))
                    .accessibilityIdentifier("tools.width.reset")
            }
        }
    }

    /// The tool's row of colours with a key for one more, and under it the pages of colours: a tap
    /// there puts a colour in the place of the chosen one.
    private func colours(_ kind: ToolKind) -> some View {
        let open = only == .colour || picks
        return VStack(alignment: .leading, spacing: Space.s3) {
            LazyVGrid(columns: ColourGrid.columns, alignment: .leading, spacing: 0) {
                ColourKeys(tools: tools, onAgain: only == .colour ? nil : { withAnimation(Motion.move) { picks.toggle() } })
                if tools.style.colours(of: kind).count < ToolKind.mostColours {
                    Button {
                        tools.addColour()
                        withAnimation(Motion.move) { picks = true }
                    } label: { PlusMark() }
                        .buttonStyle(PressStyle(isKey: true))
                        .accessibilityLabel(ToolWords.addColour)
                        .accessibilityIdentifier("tools.colour.add")
                }
            }
            if open {
                Color.divide.frame(height: Size.hair)
                ColourGrid(tools: tools)
            }
            if open, tools.style.row != nil {
                Button(ToolWords.ownColours) { tools.resetColours() }
                    .buttonStyle(KeyStyle(wide: true))
                    .accessibilityIdentifier("tools.colour.reset")
            }
        }
    }

    private func toggle(_ title: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title).font(.app(.body)).foregroundStyle(Color.text)
        }
        .tint(switchTint)
        .frame(minHeight: Size.control)
    }

    /// The saved pens, a tap each, and the key by which the one in hand joins them. Off once it is
    /// there, and when they are eight.
    private var save: some View {
        let saving = tools.saving
        return VStack(alignment: .leading, spacing: Space.s2) {
            if !tools.savedPens.isEmpty {
                section(ToolWords.savedPens) { grid { ForEach(tools.savedPens, id: \.self) { PenKey(pen: $0, tools: tools) } } }
            }
            Button(saving == .saved ? ToolWords.penSaved : ToolWords.savePen) { tools.savePen() }
                .buttonStyle(KeyStyle(wide: true))
                .disabled(saving != .open)
                .accessibilityIdentifier("tools.savePen")
            if saving == .full {
                Text(ToolWords.pensFull).font(.app(.note)).foregroundStyle(Color.text2)
            }
        }
    }
}

/// The three widths of the tool in hand, each a dot as large as it is; the chosen one wears a ring.
/// A second tap on it asks how wide it is. For the eraser they are its sizes, and they count only when
/// it takes a part of a stroke: an eraser that takes whole strokes has no size.
struct WidthDots: View {
    let tools: ToolState
    var upright = false
    /// Whether the setter stands open from the chosen dot. Nil where a second tap does nothing.
    var setting: Binding<Bool>?
    /// The room of each.
    var cell = CGSize(width: Size.control, height: Size.control)

    static func count(for tools: ToolState) -> Bool {
        tools.tool != .eraser || tools.style.eraser == .part
    }

    var body: some View {
        let (kind, style) = (tools.tool, tools.style)
        let name = kind == .eraser ? ToolWords.size : ToolWords.width
        let widths = style.widths(of: kind), sets = kind != .eraser
        let along = upright ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        along {
            ForEach(widths.indices, id: \.self) { index in
                let chosen = style.customWidth == nil && style.width == index
                let dot = Self.dot(widths[index], of: kind)
                Button { if chosen, sets { setting?.wrappedValue = true } else { tools.chooseWidth(index) } } label: {
                    Circle().fill(Color.icon)
                        .frame(width: dot, height: dot)
                        .frame(width: Size.swatch, height: Size.swatch)
                        .background(Color.field, in: Circle())
                        .modifier(ChosenRing(on: chosen))
                        .frame(width: cell.width, height: cell.height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(isKey: true))
                .popover(isPresented: Binding(get: { chosen && setting?.wrappedValue == true }, set: { if !$0 { setting?.wrappedValue = false } })) {
                    ToolOptions(tools: tools, only: .width)
                        .presentationCompactAdaptation(.popover)
                        .environment(\.layoutDirection, .rightToLeft)
                }
                .accessibilityLabel("\(name) \(index + 1)")
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("tools.width.\(index)")
            }
        }
        .disabled(!Self.count(for: tools))
        .opacity(Self.count(for: tools) ? 1 : 0.35)
        .animation(Motion.move, value: self.widths(tools))
    }

    private func widths(_ tools: ToolState) -> [CGFloat] { tools.style.widths(of: tools.tool) }

    /// How large the dot of a width is: from the thinnest the tool has to the thickest, by how many
    /// times thicker, as the eye tells lines apart.
    static func dot(_ width: CGFloat, of kind: ToolKind) -> CGFloat {
        let all = kind.allWidths, ends = Size.widthDots
        guard let thin = all.first, let thick = all.last, thin > 0, thick > thin, width > 0 else { return ends.lowerBound }
        let share = min(max(log(width / thin) / log(thick / thin), 0), 1)
        return ends.lowerBound + (ends.upperBound - ends.lowerBound) * share
    }
}

/// How wide the chosen one of the three widths is: a line as it will be drawn, and a slider that
/// goes from step to step.
struct WidthSetter: View {
    let tools: ToolState
    /// Felt only under the finger that drags it: a width also changes with the tool.
    @State private var drags = false

    var body: some View {
        let kind = tools.tool, steps = kind.allWidths, width = tools.style.width(of: kind)
        let place = steps.indices.min { abs(steps[$0] - width) < abs(steps[$1] - width) } ?? 0
        HStack(spacing: Space.s3) {
            WidthLine(width: width, colour: Color(ink: tools.shown(kind.colours.isEmpty ? [0, 0, 0, 1] : tools.style.ink(of: kind))))
            Slider(value: Binding(get: { Double(place) }, set: { tools.setWidth(steps[min(max(Int($0.rounded()), 0), steps.count - 1)]) }),
                   in: 0...Double(max(steps.count - 1, 1)), step: 1) { drags = $0 }
                .tint(.accent)
                .accessibilityLabel(ToolWords.width)
                .accessibilityValue(name(width))
                .accessibilityIdentifier("tools.width.slider")
            Text(name(width))
                .font(.app(.note, .medium)).monospacedDigit()
                .foregroundStyle(Color.text2)
                .frame(width: Space.s7)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Size.control)
        .felt(.selection, place) { _, _ in drags }
    }

    private func name(_ width: CGFloat) -> String { Double(width).formatted(.number.precision(.fractionLength(0...1))) }
}

/// What the tool's line is: for the pen by the pencil's pressure, or one width all along; dashes; dots.
struct LineChoice: View {
    @Bindable var tools: ToolState

    var body: some View {
        if tools.tool == .ballPen {
            Choice(title: ToolWords.line, values: PenLine.allCases, name: \.name, selection: $tools.style.penLine)
        } else {
            Choice(title: ToolWords.line, values: LineStyle.allCases, name: \.name, selection: $tools.style.line)
        }
    }
}

/// The row of colours of the tool in hand, a key each; the chosen one wears a ring.
struct ColourKeys: View {
    let tools: ToolState
    /// Only the first so many of the row; nil for all of it.
    var first: Int?
    /// Whether the pages of colours stand open from the chosen one: a second tap on it. Nil where
    /// that does nothing.
    var changes: Binding<Bool>?
    /// The room of each.
    var cell = CGSize(width: Size.control, height: Size.control)
    /// In place of that, what a second tap does in a panel.
    var onAgain: (() -> Void)?
    /// The colour of the row that is being changed for another.
    @State private var changing: Int?

    var body: some View {
        let style = tools.style, colours = style.colours(of: tools.tool)
        ForEach(colours.indices.prefix(first ?? colours.count), id: \.self) { index in
            let chosen = style.customColour == nil && style.colour == index
            Button {
                if !chosen { tools.chooseColour(index) } else if let onAgain { onAgain() } else { changes?.wrappedValue = true }
            } label: {
                Swatch(colour: Color(ink: tools.shown(colours[index])), chosen: chosen, cell: cell)
            }
                .buttonStyle(PressStyle(isKey: true))
                .popover(isPresented: Binding(get: { chosen && changes?.wrappedValue == true }, set: { if !$0 { changes?.wrappedValue = false } })) {
                    ToolOptions(tools: tools, only: .colour)
                        .presentationCompactAdaptation(.popover)
                        .environment(\.layoutDirection, .rightToLeft)
                }
                .contextMenu {
                    Button(ToolWords.editColour, icon: "paintpalette") { changing = index }
                    Button(ToolWords.remove, icon: "trash", role: .destructive) { tools.removeColour(index) }
                        .disabled(colours.count < 2)
                }
                .sheet(isPresented: Binding(get: { changing == index }, set: { if !$0 { changing = nil } })) {
                    ColourPicker(colour: tools.shown(colours[index])) { tools.changeColour(index, to: tools.kept($0)) }
                        .presentationDetents([.medium, .large])
                }
                .accessibilityLabel("\(ToolWords.colour) \(index + 1)")
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("tools.colour.\(index)")
        }
    }
}

/// A line as wide as the tool draws, within the room of a key.
private struct WidthLine: View {
    let width: CGFloat
    let colour: Color

    var body: some View {
        Capsule().fill(colour)
            .overlay { Capsule().strokeBorder(Color.edge) }
            .frame(width: Size.control, height: min(max(width, 1), Size.swatch))
            .frame(width: Size.control, height: Size.control)
    }
}

private struct Heading: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.app(.note, .medium))
            .foregroundStyle(Color.text3)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One of a few, side by side, each said in a word: the chosen one stands on the surface.
struct Choice<Value: Hashable>: View {
    /// Said over the choice; nil where the place it stands in says it.
    var title: String?
    let values: [Value]
    let name: (Value) -> String
    @Binding var selection: Value

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            if let title { Heading(title: title) }
            HStack(spacing: 0) {
                ForEach(values, id: \.self) { value in
                    let chosen = value == selection
                    Button { selection = value } label: {
                        Text(name(value))
                            .font(.app(.label, chosen ? .medium : .regular))
                            .foregroundStyle(chosen ? Color.text : Color.text2)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: Size.control)
                            .background {
                                if chosen {
                                    RoundedRectangle(cornerRadius: Radius.small).fill(Color.box)
                                        .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Color.edge) }
                                        .padding(Space.s1)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle(isKey: true))
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
        }
    }
}

/// The system's colour picker, with its eyedropper. A colour is handed on once it is chosen,
/// not at every step of a drag across the colours.
struct ColourPicker: UIViewControllerRepresentable {
    let colour: [CGFloat]
    let picked: ([CGFloat]) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(picked: picked) }

    func makeUIViewController(context: Context) -> UIColorPickerViewController {
        let picker = UIColorPickerViewController()
        picker.supportsAlpha = false
        picker.selectedColor = UIColor(Color(ink: Array(colour.prefix(3))))
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIColorPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIColorPickerViewControllerDelegate {
        let picked: ([CGFloat]) -> Void
        /// The colour a drag is on, until the drag ends or the picker closes.
        private var passing: UIColor?

        init(picked: @escaping ([CGFloat]) -> Void) { self.picked = picked }

        func colorPickerViewController(_ picker: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
            if continuously {
                passing = color
            } else {
                passing = nil
                hand(color)
            }
        }

        func colorPickerViewControllerDidFinish(_ picker: UIColorPickerViewController) {
            if let passing { hand(passing) }
            passing = nil
        }

        private func hand(_ color: UIColor) {
            var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
            guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return }
            // A colour from a wider range than the screen's own is brought into it.
            picked([red, green, blue].map { min(max($0, 0), 1) } + [1])
        }
    }
}
