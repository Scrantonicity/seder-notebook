import SwiftUI

/// The box of writing tools that floats over the page. A tap takes a tool: its picture fills with
/// its ink, and the line of that colour slides under it. A second tap on the tool in hand opens its
/// choices inside the box, which grows by a row and stays open while the student writes. After the
/// tools stand the keys that put something on the page; the arrow turns to the rest. The student
/// drags the box to any side of the page and it stays there; at the right and the left it stands
/// upright.
struct ToolBar: View {
    let tools: ToolState
    let canvas: CanvasHandle
    let layout: ToolBarLayout
    @Binding var dock: ToolBarDock
    @Binding var open: ToolBarOpen
    /// How large the page area is: the box docks at the side it is let go nearest to.
    let area: CGSize
    let notebookID: UUID
    /// The keys that put something on the page, as `NotebookView` has them.
    let adding: [BarItem]
    let sound: SoundDesk?
    /// Asks for the list of recordings.
    let onRecordings: () -> Void
    /// How far the box has been dragged from where it is docked.
    @GestureState private var dragged = CGSize.zero
    @State private var arranging = false
    @Namespace private var line

    var body: some View {
        let isOpen = open.options != nil && tools.tool.hasStrip
        let first = dock == .bottom || dock == .left
        let across = layout.upright ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        let shape = RoundedRectangle(cornerRadius: Radius.surface, style: .continuous)
        across {
            if isOpen, first { choices }
            row
                .environment(\.layoutDirection, .rightToLeft)
                // Before the keys': a drag that starts on a key moves the box and is no tap on the key.
                // One in the choices is not of the box: it may be on the slider.
                .highPriorityGesture(drag)
                // The finger's way to the right is to the right.
                .environment(\.layoutDirection, .leftToRight)
            if isOpen, !first { choices }
        }
        // The choices come in as the box makes room for them, and not over its edge.
        .clipShape(shape)
        .modifier(FloatBox())
        // The whole box takes a touch: none falls through between its keys onto the page.
        .contentShape(shape)
        .environment(\.layoutDirection, .rightToLeft)
        .offset(dragged)
        // Let go, it springs to its place.
        .animation(dragged == .zero ? Motion.move : Motion.held, value: dragged)
        .animation(Motion.move, value: open)
        .animation(Motion.quick, value: tools.hand)
        .onChange(of: tools.hand) { _, tool in open.toolChanged(to: tool) }
        .sheet(isPresented: $arranging, onDismiss: { canvas.view?.showTools() }) {
            ToolOrderSheet(tools: tools).environment(\.layoutDirection, .rightToLeft)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tools.bar")
    }

    private var row: some View {
        let upright = layout.upright, pages = layout.pages(of: tools, adding: adding), page = min(open.page, pages.count - 1)
        let along = upright ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        let guest = page == 0 ? tools.guest.map(BarItem.tool) : nil
        // The guest stands past the line, beside the arrow.
        let items = pages[page].filter { $0 != guest }, last = pages[page].last == guest ? guest : nil
        let room = CGFloat(pages[0].count - (last == nil ? 0 : 1)) * ToolBarLayout.key
        return along {
            along {
                ForEach(items, id: \.self, content: key)
                Spacer(minLength: 0)
            }
            // A page with fewer keys keeps the box's size: the arrow stays under the finger.
            .frame(width: upright ? nil : room, height: upright ? room : nil)
            .id(page)
            .transition(.asymmetric(insertion: .move(edge: page > 0 ? .trailing : .leading), removal: .move(edge: page > 0 ? .leading : .trailing)).combined(with: .opacity))
            BarLine(upright: upright)
            if let last { key(last) }
            let isLast = page == pages.count - 1
            Button { open.turn(of: pages.count) } label: {
                Image(icon: upright ? "chevron.down" : "chevron.left")
                    .font(.iconRow)
                    .foregroundStyle(Color.icon)
                    .rotationEffect(.degrees(isLast ? 180 : 0))
                    .modifier(BarPlace(upright: upright))
            }
            .buttonStyle(PressStyle(isKey: true))
            .accessibilityLabel(isLast ? ToolWords.mainTools : ToolWords.otherTools)
            .accessibilityIdentifier("tools.page")
        }
        .padding(upright ? .vertical : .horizontal, ToolBarLayout.padding)
        .frame(width: upright ? ToolBarLayout.height : nil, height: upright ? nil : ToolBarLayout.height)
        .clipped()
    }

    @ViewBuilder private func key(_ item: BarItem) -> some View {
        let upright = layout.upright, mode = canvas.objects.mode
        switch item {
        case .tool(let slot):
            let kind = slot.kind, on = tools.hand == slot && mode == .ink
            GlyphKey(slot.name, kind.glyph, on: on, ink: kind.colours.isEmpty ? nil : Color(ink: tools.shown(tools.style(of: slot).ink(of: kind))),
                     line: line, upright: upright) { take(slot) }
                .accessibilityIdentifier("tools.\(slot.rawValue)")
        case .text:
            GlyphKey("טקסט", .text, on: mode == .text, line: line, upright: upright) {
                open.close()
                canvas.objects.mode = mode == .text ? .ink : .text
            }
            .accessibilityIdentifier("tools.text")
        case .insert:
            InsertKey(objects: canvas.objects, upright: upright)
        case .record:
            if let sound { RecordKey(desk: sound, notebookID: notebookID, upright: upright, list: onRecordings) }
        case .play:
            if let sound { PlayKey(desk: sound, notebookID: notebookID, upright: upright) }
        case .window:
            GlyphKey(WindowWords.title, .window, on: canvas.writing.isOpen, line: line, upright: upright) {
                withAnimation(Motion.calm) {
                    if canvas.writing.isOpen { canvas.writing.close() } else if let view = canvas.view { canvas.writing.open(on: view) }
                }
            }
            .accessibilityIdentifier("tools.window")
        case .ruler:
            GlyphKey(ToolWords.ruler, .ruler, on: canvas.rulerOn, line: line, upright: upright) { canvas.view?.toggleRuler() }
                .accessibilityIdentifier("tools.ruler")
        case .arrange:
            Button { arranging = true } label: {
                Image(icon: "gearshape").font(.iconBar).foregroundStyle(Color.icon).modifier(BarPlace(upright: upright))
            }
            .buttonStyle(PressStyle(isKey: true))
            .accessibilityLabel(ToolWords.arrange)
            .accessibilityIdentifier("tools.arrange")
        }
    }

    /// A tool taken while a text is typed, or things are chosen, brings the page back to the pen.
    private func take(_ slot: ToolSlot) {
        let objects = canvas.objects
        guard objects.mode == .ink, objects.doing != .typing else {
            canvas.view?.things.letGo()
            objects.mode = .ink
            open.close()
            _ = tools.tap(slot)
            return
        }
        open.tap(slot, in: tools)
    }

    /// The choices of the tool in hand, with a line between them and the tools.
    private var choices: some View {
        let upright = layout.upright, first = dock == .bottom || dock == .left
        let across = upright ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        let length = layout.length
        return across {
            if !first { Color.divide.frame(width: upright ? Size.hair : nil, height: upright ? nil : Size.hair) }
            ToolStrip(tools: tools, canvas: canvas, open: $open, upright: upright, colours: layout.colours)
                .frame(width: upright ? ToolBarLayout.stripHeight : length, height: upright ? length : ToolBarLayout.stripHeight)
            if first { Color.divide.frame(width: upright ? Size.hair : nil, height: upright ? nil : Size.hair) }
        }
        .frame(width: upright ? nil : length, height: upright ? length : nil)
        .transition(Motion.opens(from: handKey(length)))
    }

    /// Where in its choices the key of the tool in hand touches them: from the left, and from the top.
    private func handKey(_ length: CGFloat) -> UnitPoint {
        let before = layout.pages(of: tools, adding: adding)[0].firstIndex(of: .tool(tools.hand)) ?? 0
        let along = min((ToolBarLayout.padding + (CGFloat(before) + 0.5) * ToolBarLayout.key) / max(length, 1), 1)
        return switch dock {
        case .top: UnitPoint(x: 1 - along, y: 0)
        case .bottom: UnitPoint(x: 1 - along, y: 1)
        case .right: UnitPoint(x: 1, y: along)
        case .left: UnitPoint(x: 0, y: along)
        }
    }

    /// The box follows the finger, and docks at the side of the page area it is let go nearest
    /// to, or thrown towards.
    private var drag: some Gesture {
        DragGesture(minimumDistance: Space.s3, coordinateSpace: .global)
            .updating($dragged) { value, dragged, _ in dragged = value.translation }
            .onEnded { value in
                let to = dock.after(value.predictedEndTranslation, in: area)
                withAnimation(Motion.move) { dock = to }
            }
    }
}

extension ToolBarDock {
    /// Where the box stands in a page area that reads from right to left.
    var alignment: Alignment {
        switch self {
        case .bottom: .bottom
        case .top: .top
        case .right: .leading
        case .left: .trailing
        }
    }

    /// The side of the page an upright box takes for itself. The page lies beside it, so nothing
    /// that is written is ever under it.
    var beside: EdgeInsets {
        EdgeInsets(top: 0, leading: self == .right ? ToolBarLayout.top : 0, bottom: 0, trailing: self == .left ? ToolBarLayout.top : 0)
    }
}

/// The place of a key in a box of keys: as high as the box, and narrower.
struct BarPlace: ViewModifier {
    var upright = false

    func body(content: Content) -> some View {
        content
            .frame(width: upright ? ToolBarLayout.height : ToolBarLayout.key, height: upright ? ToolBarLayout.key : ToolBarLayout.height)
            .contentShape(Rectangle())
    }
}

/// A key of a box: a picture, drawn darker while it is on, over a short line in the colour of its ink.
struct GlyphKey: View {
    let title: String
    let glyph: Glyph
    let on: Bool
    let ink: Color?
    /// The line under the one key that is on slides from one to another within a box.
    let line: Namespace.ID?
    let upright: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.layoutDirection) private var direction

    init(_ title: String, _ glyph: Glyph, on: Bool = false, ink: Color? = nil, line: Namespace.ID? = nil, upright: Bool = false, action: @escaping () -> Void) {
        (self.title, self.glyph, self.on, self.ink, self.line, self.upright, self.action) = (title, glyph, on, ink, line, upright, action)
    }

    var body: some View {
        // Away from the line under it, which in an upright box is at its right.
        let drawn = on && line != nil ? -Motion.drawn : 0
        Button(action: action) {
            GlyphView(glyph: glyph, on: on, ink: ink)
                .environment(\.layoutDirection, direction)
                .offset(x: upright ? drawn : 0, y: upright ? 0 : drawn)
                // To the left in every language.
                .environment(\.layoutDirection, .leftToRight)
                .animation(Motion.quick, value: on)
                .modifier(BarPlace(upright: upright))
                .opacity(isEnabled ? 1 : 0.38)
        }
        .buttonStyle(PressStyle(isKey: true))
        // Not part of what gives under the finger: it slides on its own.
        .overlay(alignment: upright ? .leading : .bottom) {
            if on, let line {
                Capsule().fill(ink ?? .iconOn)
                    .overlay { Capsule().strokeBorder(Color.edge, lineWidth: 0.5) } // yellow on white is seen too
                    .frame(width: upright ? Size.under.height : Size.under.width, height: upright ? Size.under.width : Size.under.height)
                    .matchedGeometryEffect(id: "line", in: line)
                    .padding(upright ? .leading : .bottom, Space.s1)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A line between two groups of keys of the box.
private struct BarLine: View {
    var upright = false

    var body: some View {
        Color.divide
            .frame(width: upright ? Space.s5 : Size.hair, height: upright ? Size.hair : Space.s5)
            .padding(upright ? .vertical : .horizontal, (ToolBarLayout.divider - Size.hair) / 2)
            .accessibilityHidden(true)
    }
}

/// The ring around the one of a row that is chosen: it closes on it with a little spring.
struct ChosenRing: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        content
            .overlay {
                Circle().strokeBorder(Color.accent, lineWidth: Size.thinRing)
                    .padding(-Size.ringGap)
                    .scaleEffect(on || Motion.isStill ? 1 : 1.3)
                    .opacity(on ? 1 : 0)
            }
            .animation(Motion.open, value: on)
    }
}

/// "+" on a soft patch: the way to one more of what stands before it.
struct PlusMark: View {
    var chosen = false
    var cell = CGSize(width: Size.control, height: Size.control)

    var body: some View {
        Image(icon: "plus")
            .font(.iconSmall)
            .foregroundStyle(Color.icon)
            .frame(width: Size.swatch, height: Size.swatch)
            .background(Color.field, in: Circle())
            .modifier(ChosenRing(on: chosen))
            .frame(width: cell.width, height: cell.height)
            .contentShape(Rectangle())
    }
}

/// The choices a hand makes while it writes, in a row of the box: a pen's first colours with a key to
/// the rest, its three widths, and a line drawn as it draws, which opens all it has; what the eraser
/// takes and how much; the figures, with a key to the rest; how the lasso goes around. One tap each.
struct ToolStrip: View {
    @Bindable var tools: ToolState
    let canvas: CanvasHandle
    @Binding var open: ToolBarOpen
    /// In a box that stands upright: a key under a key, and pictures without their words.
    var upright = false
    /// How many colours have room.
    var colours = ToolBarLayout.stripColours.whole

    private var cell: CGSize { upright ? CGSize(width: Size.control, height: Size.choice) : CGSize(width: Size.choice, height: Size.control) }
    /// A row with less room has nothing between its groups but the line.
    private var tight: Bool { colours < ToolBarLayout.stripColours.whole }

    var body: some View {
        let way: Axis.Set = upright ? .vertical : .horizontal
        ViewThatFits(in: way) {
            keys(words: !upright)
            keys(words: false)
            ScrollView(way) { keys(words: !upright) }.scrollIndicators(.hidden)
        }
        // The page closes the panel once the hand is on it.
        .onChange(of: open.panel, initial: true) { canvas.closePanel = $1 == nil ? nil : { open.panel = nil } }
        .onDisappear { canvas.closePanel = nil }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tools.strip")
    }

    /// `words`: what the eraser takes and how the lasso goes around, also in words.
    private func keys(words: Bool) -> some View {
        let kind = tools.tool, style = tools.style
        let along = upright ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return along {
            switch kind {
            case .ballPen, .fountainPen, .calligraphy, .pencil, .highlighter, .tape, .laser:
                group {
                    ColourKeys(tools: tools, canvas: canvas, first: style.quickColours(of: kind, most: colours), changes: opens(.colour), cell: cell)
                    Button { open.panel = .colours } label: { PlusMark(chosen: style.usesOtherColour(of: kind, most: colours), cell: cell) }
                        .buttonStyle(PressStyle(isKey: true))
                        .accessibilityLabel(ToolWords.otherColour)
                        .accessibilityIdentifier("tools.strip.more")
                        .modifier(StripPanel(panel: .colours, tools: tools, canvas: canvas, open: $open))
                }
                divide
                group { widths }
            case .eraser:
                group { widths }
                divide
                group {
                    pill(EraserMode.whole.name, "scribble", words, style.eraser == .whole) { tools.style.eraser = .whole }
                    pill(EraserMode.part.name, "circle.dashed", words, style.eraser == .part) { tools.style.eraser = .part }
                }
            case .lasso:
                group {
                    pill(ToolWords.freeLoop, "lasso", words, !style.boxed) { tools.style.boxed = false }
                    pill(ToolWords.boxLoop, "rectangle.dashed", words, style.boxed) { tools.style.boxed = true }
                }
            case .shapes:
                group {
                    FigureKeys(tools: tools, figures: Figure.quick(colours, with: style.figure))
                    Button { open.panel = .figures } label: { PlusMark() }
                        .buttonStyle(PressStyle(isKey: true))
                        .accessibilityLabel(ToolWords.otherFigures)
                        .accessibilityIdentifier("tools.strip.figures")
                        .modifier(StripPanel(panel: .figures, tools: tools, canvas: canvas, open: $open))
                }
            case .hand:
                EmptyView()
            }
            if kind == .shapes {
                divide
                Button { open.panel = .fill } label: { fill(style) }
                    .buttonStyle(PressStyle(isKey: true))
                    .accessibilityLabel(ToolWords.fill)
                    .accessibilityIdentifier("tools.strip.fill")
                    // A line and an arrow have nothing to fill; the key keeps its place.
                    .disabled(!style.shows(.fill))
                    .opacity(style.shows(.fill) ? 1 : 0.35)
                    .modifier(StripPanel(panel: .fill, tools: tools, canvas: canvas, open: $open))
            }
            if kind != .lasso, kind != .hand {
                if kind != .shapes { divide }
                Button { open.panel = .all } label: { look(kind, style) }
                    .buttonStyle(PressStyle(isKey: true))
                    .accessibilityLabel(ToolWords.otherWidths)
                    .accessibilityIdentifier("tools.strip.all")
                    .modifier(StripPanel(panel: .all, tools: tools, canvas: canvas, open: $open))
            }
        }
        .frame(minWidth: upright ? ToolBarLayout.stripHeight : nil, minHeight: upright ? nil : ToolBarLayout.stripHeight)
    }

    private var widths: some View {
        WidthKeys(tools: tools, cell: upright ? CGSize(width: Size.control, height: ToolBarLayout.key) : CGSize(width: ToolBarLayout.key, height: Size.control))
    }

    private func opens(_ panel: ToolBarOpen.Panel) -> Binding<Bool> {
        Binding(get: { open.panel == panel }, set: { if $0 { open.panel = panel } else if open.panel == panel { open.panel = nil } })
    }

    private func group(@ViewBuilder _ keys: () -> some View) -> some View {
        let along = upright ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return along { keys() }.padding(upright ? .vertical : .horizontal, tight ? 0 : Space.s2)
    }

    /// From one edge of the row to the other.
    private var divide: some View {
        Color.divide.frame(width: upright ? ToolBarLayout.stripHeight : Size.hair, height: upright ? Size.hair : ToolBarLayout.stripHeight)
    }

    /// What fills the figures: its colour, or the sign for none.
    @ViewBuilder private func fill(_ style: ToolStyle) -> some View {
        if let fill = style.fill {
            Swatch(colour: Color(ink: tools.shown(fill)))
        } else {
            Image(icon: "circle.slash").font(.iconRow).foregroundStyle(Color.icon)
                .frame(width: Size.control, height: Size.control)
                .contentShape(Rectangle())
        }
    }

    /// The line the tool draws, or for the others what stands for all their choices.
    private func look(_ kind: ToolKind, _ style: ToolStyle) -> some View {
        Group {
            switch kind {
            case .tape: TapeMark(pattern: style.pattern, colour: style.ink(of: kind)).scaleEffect(0.8)
            case .ballPen, .fountainPen, .calligraphy, .pencil, .highlighter: LineMark(line: style.line, even: style.even || !kind.thickens, width: WidthSlider.shown(style, of: kind, zoom: canvas.zoom))
            default: Image(icon: "slider.horizontal.3").font(.iconRow).foregroundStyle(Color.icon)
            }
        }
        .frame(minWidth: kind == .shapes || tight ? Size.control : Size.field, maxWidth: upright ? nil : .infinity, minHeight: Size.control)
        .contentShape(Rectangle())
    }

    /// One of two ways, a picture and, where there is room, a word.
    private func pill(_ title: String, _ icon: String, _ words: Bool, _ chosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s1) {
                Image(icon: icon).font(.iconPill)
                if words { Text(title).font(.app(.small, .medium)).fixedSize() }
            }
            .foregroundStyle(chosen ? Color.iconOn : Color.icon)
            .padding(.horizontal, words ? Space.s3 : 0)
            .frame(minWidth: Size.pill, minHeight: Size.pill)
            .background(Color.field.opacity(chosen ? 1 : 0), in: RoundedRectangle(cornerRadius: Radius.key))
            .animation(Motion.quick, value: chosen)
            .padding(.horizontal, words ? Space.s1 : 0)
            .frame(minWidth: Size.control, minHeight: Size.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(isKey: true))
        .accessibilityLabel(title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// The three widths of the tool in hand, thin first, each a dot, larger for a thicker line; the chosen one
/// wears a ring, as a colour does, and none does while a saved pen draws with a width of its own. For
/// the eraser they are its sizes, which count only when it takes a part of a stroke.
private struct WidthKeys: View {
    let tools: ToolState
    /// The room of each.
    let cell: CGSize

    var body: some View {
        let kind = tools.tool, style = tools.style, widths = style.widths(of: kind), counts = style.hasWidth(kind)
        let dots = style.widthDots(of: kind, most: Size.swatch - Space.s2)
        ForEach(style.widthKeys(of: kind), id: \.self) { place in
            let chosen = style.chosenWidth == place
            Button { tools.chooseWidth(place) } label: {
                Circle().fill(Color.icon)
                    .frame(width: dots[place], height: dots[place])
                    .frame(width: Size.swatch, height: Size.swatch)
                    .background(Color.field, in: Circle())
                    .modifier(ChosenRing(on: chosen))
                    .frame(width: cell.width, height: cell.height)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(isKey: true))
            .accessibilityLabel("\(kind == .eraser ? ToolWords.size : ToolWords.width) \(WidthSlider.said(widths[place]))")
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .accessibilityIdentifier("tools.width.\(place)")
        }
        .disabled(!counts)
        .opacity(counts ? 1 : 0.35)
    }
}

/// The panel a key of the row of choices opens, from that key.
private struct StripPanel: ViewModifier {
    let panel: ToolBarOpen.Panel
    let tools: ToolState
    let canvas: CanvasHandle
    @Binding var open: ToolBarOpen

    /// What the panel shows when it is not all there is to choose.
    private var only: ToolOption? {
        switch panel {
        case .colours: .colour
        case .fill: .fill
        case .figures: .figure
        case .all, .colour: nil
        }
    }

    func body(content: Content) -> some View {
        content.popover(isPresented: Binding(get: { open.panel == panel }, set: { if !$0, open.panel == panel { open.panel = nil } })) {
            ToolOptions(tools: tools, canvas: canvas, only: only)
                .background { PageUnder(canvas: canvas) }
                .presentationCompactAdaptation(.popover)
                .environment(\.layoutDirection, .rightToLeft)
        }
    }
}

/// A short wave drawn as the tool draws its lines: thick and thin by the hand, of one width, in dashes or in dots.
struct LineMark: View {
    let line: LineStyle
    var even = false
    /// How thick, where it is pressed: the sample's own, or the tool's, which fills a key.
    var width: CGFloat?

    var body: some View {
        let thick = width ?? (line == .solid && !even ? 5 : 3.4)
        let dash: [CGFloat] = switch line {
        case .solid: []
        case .dashed: [8, thick + 3.6]
        case .dotted: [0.1, thick + 3.6]
        }
        let pressed = line == .solid && !even
        // Its ends as thin as the pen's are where the hand hardly presses. A very thick line has no room in the key to grow thin.
        let ends = pressed ? width == nil ? 0.32 * thick : min(thick, max(0.5 * thick, 1.6 * thick - 20)) : thick
        // A thick one is shorter, for its round ends to stay in the key.
        // And gentler: in a steep bend a line is not as thick as it is high, and a thick one runs into itself.
        let side = Size.control, inset = max(3, ends / 2 + 1), across = (side - 2 * inset) / 46, high = 0.4 * across
        let fit: CGAffineTransform = width == nil ? .identity : CGAffineTransform(translationX: inset - 3, y: side / 2 - 10)
            .translatedBy(x: 3, y: 10).scaledBy(x: across, y: high).translatedBy(x: -3, y: -10)
        // In its middle the wave falls 5 for each 6, so the band is that much higher than it is thick.
        let band = width == nil ? (thick - ends) / 2 : thick / 2 * hypot(1, 0.4 * 5 / 6) / high
        return ZStack {
            // Pressed in its middle: the same wave twice, a little apart, and what is between them.
            if pressed { wave(band).applying(fit).fill(Color.icon) }
            wave(0).applying(fit).stroke(Color.icon, style: StrokeStyle(lineWidth: ends, lineCap: .round, lineJoin: .round, dash: dash))
        }
            .frame(width: width == nil ? 52 : side, height: width == nil ? 20 : side)
            .environment(\.layoutDirection, .leftToRight)
            .accessibilityHidden(true)
    }

    /// The wave, or the band around it that is `by` wide to each side between its ends.
    private func wave(_ by: CGFloat) -> Path {
        let (a, b, c) = (CGPoint(x: 3, y: 13), CGPoint(x: 30, y: 10), CGPoint(x: 49, y: 7))
        var wave = Path()
        wave.move(to: a)
        wave.addCurve(to: CGPoint(x: b.x, y: b.y - by), control1: CGPoint(x: 14, y: 1 - by), control2: CGPoint(x: 24, y: 5 - by))
        wave.addCurve(to: c, control1: CGPoint(x: 36, y: 15 - by), control2: CGPoint(x: 44, y: 15 - by))
        guard by > 0 else { return wave }
        wave.addCurve(to: CGPoint(x: b.x, y: b.y + by), control1: CGPoint(x: 44, y: 15 + by), control2: CGPoint(x: 36, y: 15 + by))
        wave.addCurve(to: a, control1: CGPoint(x: 24, y: 5 + by), control2: CGPoint(x: 14, y: 1 + by))
        return wave
    }
}

/// A round patch of a colour; the chosen one wears a ring.
struct Swatch: View {
    let colour: Color
    var chosen = false
    var cell = CGSize(width: Size.control, height: Size.control)

    var body: some View {
        Circle().fill(colour)
            .overlay { Circle().strokeBorder(Color.edge, lineWidth: 0.5) }
            .frame(width: Size.swatch, height: Size.swatch)
            .modifier(ChosenRing(on: chosen))
            .frame(width: cell.width, height: cell.height)
            .contentShape(Rectangle())
    }
}

/// A saved pen: a tap takes it, a long press offers to remove it.
struct PenKey: View {
    let pen: FavouritePen
    let tools: ToolState

    var body: some View {
        let kind = ToolKind(inkType: pen.inkType)
        let inHand = tools.pen == pen
        Button { tools.take(pen) } label: {
            GlyphView(glyph: kind.glyph, on: true, ink: Color(ink: tools.shown(pen.colour)))
                .frame(width: Size.control, height: Size.control)
                .background { if inHand { RoundedRectangle(cornerRadius: Radius.key).fill(Color.field) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(isKey: true))
        .contextMenu {
            Button(ToolWords.remove, icon: "trash", role: .destructive) { tools.forget(pen) }
        }
        .accessibilityLabel("\(ToolWords.savedPen): \(kind.name)")
        .accessibilityAddTraits(inHand ? .isSelected : [])
        .accessibilityIdentifier("tools.savedPen")
    }
}
