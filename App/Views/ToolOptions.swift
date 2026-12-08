import SwiftUI

/// The choices of the tool in hand, in the panel a second tap on it opens: what `ToolKind.options`
/// names, from the top down. Every choice is kept by the tools themselves as it is made.
struct ToolOptions: View {
    /// As wide as the row of eight colours and the key for another colour; narrower where the
    /// window is, and the row then runs on to a second one.
    static let width = 9 * Size.control + 2 * Space.s4

    @Bindable var tools: ToolState
    @Environment(\.colorScheme) private var colorScheme
    @State private var picking = false

    var body: some View {
        let kind = tools.tool
        VStack(alignment: .leading, spacing: Space.s4) {
            ForEach(kind.options, id: \.self) { option in
                switch option {
                case .width: widths(kind)
                case .colour: colours(kind)
                case .line: Choice(title: ToolWords.line, values: LineStyle.allCases, name: \.name, selection: $tools.style.line)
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
                case .backToPen: toggle(ToolWords.backToPen, $tools.style.backToPen)
                case .save: save
                }
            }
        }
        .padding(Space.s4)
        .frame(minWidth: 6 * Size.control + 2 * Space.s4, idealWidth: Self.width, maxWidth: Self.width)
        .sheet(isPresented: $picking) {
            ColourPicker(colour: tools.style.ink(of: kind)) { tools.setColour($0) }
                .presentationDetents([.medium, .large])
        }
        .accessibilityIdentifier("tools.options")
    }

    /// A switch that is on is dark blue; on a dark screen the system's own colour reads better.
    private var switchTint: Color? { colorScheme == .dark ? nil : Color.ink }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Heading(title: title)
            content()
        }
    }

    /// The three widths as dots, and a slider for any width between the thinnest and the
    /// thickest. For the eraser these are its sizes.
    private func widths(_ kind: ToolKind) -> some View {
        let counts = WidthDots.count(for: tools)
        return section(kind == .eraser ? ToolWords.size : ToolWords.width) {
            HStack(spacing: Space.s2) {
                WidthDots(tools: tools)
                Slider(value: Binding(get: { tools.style.width(of: kind) }, set: { tools.setWidth($0) }), in: kind.widthRange)
                    .tint(switchTint)
                    .disabled(!counts)
                    .opacity(counts ? 1 : 0.35)
                    .accessibilityLabel(kind == .eraser ? ToolWords.size : ToolWords.width)
            }
        }
    }

    /// The tool's row of colours, a key for any other colour, and the colours last picked that way.
    private func colours(_ kind: ToolKind) -> some View {
        let style = tools.style
        return section(ToolWords.colour) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Size.control, maximum: Size.control), spacing: 0)], alignment: .leading, spacing: 0) {
                ColourKeys(tools: tools)
                Button { picking = true } label: {
                    Image(systemName: "plus")
                        .font(.iconSmall)
                        .foregroundStyle(Color.text2)
                        .frame(width: Size.swatch, height: Size.swatch)
                        .overlay { Circle().strokeBorder(Color.outline) }
                        .frame(width: Size.control, height: Size.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(ToolWords.otherColour)
                .accessibilityIdentifier("tools.colour.other")
                ForEach(Array(tools.recentColours.enumerated()), id: \.offset) { _, colour in
                    let chosen = style.customColour.map { Color(ink: Array($0.prefix(3))) == Color(ink: Array(colour.prefix(3))) } ?? false
                    Button { tools.setColour(colour) } label: { Swatch(colour: Color(ink: Array(colour.prefix(3))), chosen: chosen) }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel(ToolWords.otherColour)
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                }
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

    /// The pen in hand joins the row of saved pens. Off once it is there, and when the row is full.
    private var save: some View {
        let saving = tools.saving
        return VStack(alignment: .leading, spacing: Space.s2) {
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

/// The three widths of the tool in hand as dots, thin to thick; the chosen one wears a ring.
/// For the eraser they are its sizes, and they count only when it takes a part of a stroke:
/// an eraser that takes whole strokes has no size.
struct WidthDots: View {
    let tools: ToolState

    static func count(for tools: ToolState) -> Bool {
        tools.tool != .eraser || tools.style.eraser == .part
    }

    var body: some View {
        let (kind, style) = (tools.tool, tools.style)
        let name = kind == .eraser ? ToolWords.size : ToolWords.width
        HStack(spacing: 0) {
            ForEach(kind.widths.indices, id: \.self) { index in
                let chosen = style.customWidth == nil && style.width == index
                let dot = Size.widthDots[min(index, Size.widthDots.count - 1)]
                Button { tools.chooseWidth(index) } label: {
                    Circle().fill(Color.text)
                        .frame(width: dot, height: dot)
                        .frame(width: Size.swatch + 2 * Space.s1, height: Size.swatch + 2 * Space.s1)
                        .overlay { if chosen { Circle().strokeBorder(Color.text, lineWidth: Size.ring) } }
                        .frame(width: Size.control, height: Size.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("\(name) \(index + 1)")
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("tools.width.\(index)")
            }
        }
        .disabled(!Self.count(for: tools))
        .opacity(Self.count(for: tools) ? 1 : 0.35)
    }
}

/// The row of colours of the tool in hand, a key each; the chosen one wears a ring.
struct ColourKeys: View {
    let tools: ToolState

    var body: some View {
        let (kind, style) = (tools.tool, tools.style)
        ForEach(kind.colours.indices, id: \.self) { index in
            let chosen = style.customColour == nil && style.colour == index
            Button { tools.chooseColour(index) } label: { Swatch(colour: Color(ink: kind.colours[index]), chosen: chosen) }
                .buttonStyle(PressStyle())
                .accessibilityLabel("\(ToolWords.colour) \(index + 1)")
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("tools.colour.\(index)")
        }
    }
}

/// The small palette the pencil asks for at its tip: the six tools, and the three widths and
/// the colours of the one in hand.
struct PencilPalette: View {
    let tools: ToolState

    var body: some View {
        let kind = tools.tool
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(ToolKind.allCases, id: \.self) { kind in
                    ToolKey(kind: kind, inHand: tools.tool == kind,
                            colour: kind.inkType == nil ? nil : Color(ink: tools.style(of: kind).ink(of: kind))) { tools.tap(kind) }
                }
            }
            if !kind.widths.isEmpty { WidthDots(tools: tools) }
            if !kind.colours.isEmpty { HStack(spacing: 0) { ColourKeys(tools: tools) } }
        }
        .padding(Space.s2)
        .environment(\.layoutDirection, .rightToLeft)
        .accessibilityIdentifier("tools.palette")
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
private struct Choice<Value: Hashable>: View {
    let title: String
    let values: [Value]
    let name: (Value) -> String
    @Binding var selection: Value

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Heading(title: title)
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
                                    RoundedRectangle(cornerRadius: Radius.small).fill(Color(.systemBackground))
                                        .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Color.edge) }
                                        .padding(Space.s1)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.surface))
        }
    }
}

/// The system's colour picker, with its eyedropper. A colour is handed on once it is chosen,
/// not at every step of a drag across the colours.
private struct ColourPicker: UIViewControllerRepresentable {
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
