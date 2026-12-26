import PencilKit
import SwiftUI

/// The choices of the tool in hand that its row has no room for, in the panel the last key of the row
/// opens: what `ToolKind.panel` names, from the top down. A colour and a fill open alone, each
/// from its own key. Every choice is kept by the tools themselves as it is made.
struct ToolOptions: View {
    /// As wide as a row of eight colours; narrower where the window is, and the row then runs on to
    /// a second one.
    static let width = 8 * Size.control + 2 * Space.s4

    @Bindable var tools: ToolState
    /// The pages, for what is done to all the tape on them.
    var canvas: CanvasHandle?
    /// Its colours alone, or the fill alone.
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
                case .smoothing: Choice(title: ToolWords.smoothing, values: Smoothing.allCases, name: \.name, selection: $tools.style.smoothing) { AnyView(SmoothMark(level: $0)) }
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

    /// For the eraser it is its size.
    private func widths(_ kind: ToolKind) -> some View {
        section(kind == .eraser ? ToolWords.size : ToolWords.width) { WidthSlider(tools: tools, zoom: canvas?.zoom ?? 1) }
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

/// How wide the tool in hand draws: a track that grows from thin to thick with a mark at each of its
/// stops, a knob with a dot of the ink, as large as the width is, and the width's number beside it. The
/// knob goes from stop to stop, each with a tick in the pencil. Thin is at the right, or at the top. For the
/// eraser it is its size, which counts only when it takes a part of a stroke: one that takes whole strokes has none.
struct WidthSlider: View {
    let tools: ToolState
    /// How much larger than the paper itself the page is shown.
    var zoom: CGFloat = 1
    var upright = false
    /// How long it is with its number; nil for all the room there is.
    var length: CGFloat?
    /// Felt only under the finger that drags it: a width also changes with the tool.
    @State private var drags = false

    var body: some View {
        let kind = tools.tool, width = tools.style.width(of: kind), share = kind.sliding(width)
        let counts = kind != .eraser || tools.style.eraser == .part
        let along = upright ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        let number = Double(width).formatted(.number.precision(.fractionLength(0...1)))
        along {
            track(kind, width, share)
            Text(number)
                .font(.app(.small, .medium)).monospacedDigit()
                .foregroundStyle(drags ? Color.text : Color.text2)
                .lineLimit(1).fixedSize()
                .frame(width: Self.number, height: upright ? Self.numberHeight : nil)
        }
        .disabled(!counts)
        .opacity(counts ? 1 : 0.35)
        .felt(.selection, width) { _, _ in drags }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind == .eraser ? ToolWords.size : ToolWords.width)
        .accessibilityValue(number)
        .accessibilityAdjustableAction { tools.setWidth(kind.stop(after: width, up: $0 == .increment)) }
        .accessibilityIdentifier("tools.width")
    }

    /// The room of the number: its longest, "2.5" or "80", does not move the slider.
    static let number: CGFloat = 26
    /// And its height, under a slider that stands upright.
    private static let numberHeight = Space.s5

    private func track(_ kind: ToolKind, _ width: CGFloat, _ share: Double) -> some View {
        GeometryReader { room in
            let size = room.size, knob = Size.widthKnob, long = max((upright ? size.height : size.width) - knob, 1)
            let along = knob / 2 + long * (upright ? share : 1 - share)
            WidthTrack(upright: upright).fill(Color.field)
                .overlay { WidthTrack(upright: upright).stroke(Color.edge, lineWidth: 0.5) }
            Path { marks in
                let last = max(kind.allWidths.count - 1, 1)
                for stop in 0...last {
                    let at = knob / 2 + long * CGFloat(stop) / CGFloat(last)
                    marks.addEllipse(in: CGRect(x: (upright ? size.width / 2 : at) - 1, y: (upright ? at : size.height / 2) - 1, width: 2, height: 2))
                }
            }
            .fill(Color.text3)
            Circle().fill(Color.box)
                .overlay { Circle().strokeBorder(Color.edge, lineWidth: 0.5) }
                .modifier(Lifted(high: false))
                .overlay {
                    let dot = Self.shown(tools.style, of: kind, zoom: zoom)
                    Circle().fill(kind.colours.isEmpty ? Color.icon : Color(ink: tools.shown(tools.style.ink(of: kind))))
                        .overlay { if dot > 3 { Circle().strokeBorder(Color.edge, lineWidth: 0.5) } } // yellow on white is seen too
                        .frame(width: dot, height: dot)
                }
                .frame(width: knob, height: knob)
                .scaleEffect(drags && !Motion.isStill ? 1.15 : 1)
                .position(x: upright ? size.width / 2 : along, y: upright ? along : size.height / 2)
                .animation(Motion.quick, value: drags)
                .animation(Motion.quick, value: width)
            Color.clear.contentShape(Rectangle())
                .highPriorityGesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        drags = true
                        let share = ((upright ? drag.location.y : drag.location.x) - knob / 2) / long
                        tools.setWidth(kind.width(at: upright ? share : 1 - share))
                    }
                    .onEnded { _ in drags = false })
        }
        .environment(\.layoutDirection, .leftToRight) // the places are the finger's: from the left
        .frame(width: upright ? Size.control : length.map { $0 - Self.number }, height: upright ? length.map { $0 - Self.numberHeight } : Size.control)
    }

    /// How thick a line of this width is on the screen, on a page as large as it is now: the dot on
    /// the slider and the line beside it are both as thick as that. What is thicker than their place is
    /// shown as thick as the place allows.
    static func shown(_ style: ToolStyle, of kind: ToolKind, zoom: CGFloat) -> CGFloat {
        min(drawn(style, of: kind) * (kind == .eraser ? 1 : zoom), Size.widthShown) // the eraser is as large on the screen at every zoom
    }

    /// And on the paper, under a hand that presses neither lightly nor firmly.
    static func drawn(_ style: ToolStyle, of kind: ToolKind) -> CGFloat {
        let width = style.width(of: kind)
        return switch style.ink(for: kind) {
        case .pen: PenPressure.middle(width)
        case .monoline: 2 * width
        default: width
        }
    }
}

/// Thin at one end and thick at the other.
private struct WidthTrack: Shape {
    let upright: Bool

    func path(in rect: CGRect) -> Path {
        let (thin, thick, inset) = (CGFloat(1.5), CGFloat(5), Size.widthKnob / 2)
        var path = Path()
        // Lying, from its thick end at the left to its thin one at the right.
        let long = upright ? rect.height : rect.width, middle = (upright ? rect.width : rect.height) / 2
        path.addArc(center: CGPoint(x: inset, y: middle), radius: thick, startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
        path.addArc(center: CGPoint(x: long - inset, y: middle), radius: thin, startAngle: .degrees(270), endAngle: .degrees(90), clockwise: false)
        path.closeSubpath()
        // Standing, thin is at the top.
        return upright ? path.applying(CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: long)) : path
    }
}

/// What the tool's line is, each as it looks: for the pen by the pencil's pressure, or one width all along; dashes; dots.
struct LineChoice: View {
    @Bindable var tools: ToolState

    var body: some View {
        if tools.tool == .ballPen {
            Choice(title: ToolWords.line, values: PenLine.allCases, name: \.name, selection: $tools.style.penLine) { line in
                switch line {
                case .pressed: AnyView(LineMark(line: .solid))
                case .even: AnyView(LineMark(line: .solid, even: true))
                case .dashed: AnyView(LineMark(line: .dashed))
                case .dotted: AnyView(LineMark(line: .dotted))
                }
            }
        } else {
            Choice(title: ToolWords.line, values: LineStyle.allCases, name: \.name, selection: $tools.style.line) { AnyView(LineMark(line: $0, even: !tools.tool.thickens)) }
        }
    }
}

/// A line of an unsteady hand, as each step of the smoothing leaves it.
private struct SmoothMark: View {
    let level: Smoothing

    var body: some View {
        let shakes: CGFloat = switch level {
        case .off: 2.6
        case .low: 1.5
        case .medium: 0.7
        case .high: 0
        }
        Path { path in
            let hand: [CGFloat] = [0, 1, -0.8, 0.6, -1, 0.9, -0.5, 1, -0.9, 0.4, -1, 0.7, 0]
            let points = hand.indices.map { CGPoint(x: 3 + 46 * CGFloat($0) / CGFloat(hand.count - 1), y: 10 - 5 * sin(CGFloat($0) / CGFloat(hand.count - 1) * 2 * .pi) + hand[$0] * shakes) }
            path.move(to: points[0])
            for (a, b) in zip(points, points.dropFirst()) { path.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a) }
            path.addLine(to: points[points.count - 1])
        }
        .stroke(Color.icon, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        .frame(width: 52, height: 20)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// The row of colours of the tool in hand, a key each; the chosen one wears a ring.
struct ColourKeys: View {
    let tools: ToolState
    /// The page under the panel that a second tap opens: writing on it closes the panel.
    var canvas: CanvasHandle?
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
                        .background { PageUnder(canvas: canvas) }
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

/// In a panel over the page: the pencil that comes down on the page writes at once, and that closes
/// the panel (`CanvasHandle.closePanel`). Without it the first touch is only the one that closes.
struct PageUnder: UIViewControllerRepresentable {
    let canvas: CanvasHandle?

    func makeUIViewController(context: Context) -> Finder { Finder(canvas) }
    func updateUIViewController(_ finder: Finder, context: Context) {}

    final class Finder: UIViewController {
        private weak var canvas: CanvasHandle?

        init(_ canvas: CanvasHandle?) {
            self.canvas = canvas
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            guard let page = canvas?.view else { return }
            var top: UIViewController = self
            while let parent = top.parent { top = parent }
            top.popoverPresentationController?.passthroughViews = [page]
        }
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

/// One of a few, side by side, each said in a word or drawn: the chosen one stands on the surface.
struct Choice<Value: Hashable>: View {
    /// Said over the choice; nil where the place it stands in says it.
    var title: String?
    let values: [Value]
    let name: (Value) -> String
    @Binding var selection: Value
    /// Each as it looks, in place of its word.
    var mark: ((Value) -> AnyView)?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            if let title { Heading(title: title) }
            HStack(spacing: 0) {
                ForEach(values, id: \.self) { value in
                    let chosen = value == selection
                    Button { selection = value } label: {
                        Group {
                            if let mark { mark(value) } else {
                                Text(name(value))
                                    .font(.app(.label, chosen ? .medium : .regular))
                                    .foregroundStyle(chosen ? Color.text : Color.text2)
                                    .lineLimit(1)
                            }
                        }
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
                    .accessibilityLabel(name(value))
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
