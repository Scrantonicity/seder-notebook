import SwiftUI

/// The arc a squeeze of the pencil opens around its tip, one white band: undo at one end, redo at the other,
/// each set apart by a line, and between them the five tools of the student's choice. A tap on a tool takes
/// it, and what it has to choose slides out from behind the band onto a second one (`ArcState`).
/// A tip that passes over the keys, in the air or along the bands, feels each, and where it lifts is chosen;
/// lifted off them, the arc goes back into the tip.
struct PencilArcView: View {
    let state: ArcState
    let room: CGRect
    let close: () -> Void
    @State private var isOpen = false
    /// The key the tip is over, when it does something.
    @State private var under: ArcKey?
    /// Where the pencil is when it came over that key.
    @State private var tip: CGPoint?
    /// The width is being slid.
    @State private var slides = false

    private static let place = "arc"
    /// The panel that takes the arcs' place while a colour is looked for on the pages of colours.
    static let pages = CGSize(width: 8 * Size.control + 2 * Space.s2, height: 6 * Size.control + 2 * Space.s2)
    private var tools: ToolState { state.tools }
    private var plan: ArcPlan { state.plan }

    var body: some View {
        let panel = plan.panel(Self.pages, in: self.room)
        GeometryReader { room in
            let centre = unit(plan.centre, in: room.size)
            ZStack(alignment: .topLeading) {
                Color.clear
                if state.more == .pages {
                    colours
                        .frame(width: panel.width, height: panel.height)
                        .modifier(FloatBox())
                        .environment(\.layoutDirection, .rightToLeft)
                        .position(x: panel.midX, y: panel.midY)
                        .transition(Motion.opens(from: centre))
                } else {
                    // Under the tools: it comes out from behind them, and goes back there.
                    if let around = state.around {
                        choices(around, centre)
                            .transition(Motion.opens(from: centre, seed: 0.8))
                    }
                    ZStack(alignment: .topLeading) {
                        Color.clear
                        row(state.inner, on: plan)
                        if state.more != nil {
                            caption.position(plan.point(38)).transition(.opacity)
                        }
                    }
                    .transition(Motion.opens(from: centre))
                }
            }
            .coordinateSpace(.named(Self.place))
            .onContinuousHover(coordinateSpace: .named(Self.place)) { hover in
                if case .active(let at) = hover { follow(at) } else { follow(nil) }
            }
            .modifier(ArcTouch(way: Self.way, moved: { moved($0, $1) }, lifted: { ended($0, $1) }, isOff: state.more == .pages))
            // Out of the pencil's tip.
            .scaleEffect(isOpen ? 1 : Motion.seed, anchor: centre)
            .opacity(isOpen ? 1 : 0)
        }
        // The places are the screen's: from the left, whatever the language.
        .environment(\.layoutDirection, .leftToRight)
        .animation(Motion.move, value: state.more)
        .animation(Motion.move, value: tools.tool)
        .animation(Motion.give, value: under)
        .felt(.selection, under, at: tip) { $1 != nil }
        .felt(.success, state.picked)
        .felt(.selection, tools.style.width(of: tools.tool)) { _, _ in slides }
        .onAppear { withAnimation(Motion.open) { isOpen = true } }
        .overlay(alignment: .bottomLeading) { Text(state.heard.joined(separator: " ")).font(.system(size: 6)).accessibilityIdentifier("arc.heard") }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tools.palette")
    }

    private func unit(_ point: CGPoint, in size: CGSize) -> UnitPoint { UnitPoint(x: point.x / max(size.width, 1), y: point.y / max(size.height, 1)) }

    /// It came down on the slider, and slides it wherever it goes from there.
    private func isSlide(_ drag: DragGesture.Value) -> Bool { state.more == .slider && !plan.takes(drag.startLocation) }

    static var way: Int { UserDefaults.standard.integer(forKey: "arcTry") }

    private func moved(_ which: String, _ drag: DragGesture.Value) {
        state.heard.append("\(which)\(Int(drag.location.x))")
        moved(drag)
    }

    private func ended(_ which: String, _ drag: DragGesture.Value) {
        state.heard.append("\(which)END\(Int(drag.location.x))")
        let slid = slides
        if slides { state.slide(to: drag.location) }
        lifted()
        if which == "s", Self.way == 0 || slid { return }
        if slid { return }
        let key = state.key(at: drag.location)
        if Self.way == 1, key == state.key(at: drag.startLocation) { return } // the button's own tap
        if let key { state.choose(key) } else if !state.takes(drag.location) { close() }
    }

    private func moved(_ drag: DragGesture.Value) {
        guard isSlide(drag) else { return follow(drag.location) }
        slides = true
        state.slide(to: drag.location)
    }

    private func lifted() {
        slides = false
        follow(nil)
    }

    private func follow(_ tip: CGPoint?) {
        let key = tip.flatMap { state.key(at: $0) }
        if key != under { (self.tip, under) = (tip, key) }
    }

    // MARK: The bands and their keys

    /// What the tool in hand has to choose. The band stays, longer or shorter, and its keys change on it.
    private func choices(_ around: ArcPlan, _ centre: UnitPoint) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ArcBand(plan: around)
            Group {
                if state.more == .slider { ArcSlider(state: state, plan: around, slides: slides) } else {
                    ZStack(alignment: .topLeading) {
                        Color.clear
                        row(state.outer, on: around, banded: false)
                    }
                }
            }
            .id(Shown(tool: state.more == .kinds ? nil : tools.tool, more: state.more))
            .transition(Motion.opens(from: centre))
        }
    }

    /// The keys of one tool, and of one of its choices, are not those of another. From pen to pen the pens stay.
    private struct Shown: Hashable { let tool: ToolKind?, more: ArcState.More? }

    @ViewBuilder private func row(_ keys: [ArcKey], on plan: ArcPlan, banded: Bool = true) -> some View {
        if banded { ArcBand(plan: plan) }
        if let under, let index = keys.firstIndex(of: under) {
            Circle().fill(Color.field)
                .frame(width: plan.ring.band - Space.s1, height: plan.ring.band - Space.s1)
                .position(plan.keys[index])
                // It slides from key to key; with less motion it fades from one to the other.
                .id(Motion.isStill ? index : 0)
                .transition(.opacity)
                .accessibilityHidden(true)
        }
        ForEach(plan.lines.indices, id: \.self) { index in
            Color.divide
                .frame(width: Space.s6, height: Size.hair)
                .rotationEffect(.radians(plan.lines[index].angle))
                .position(plan.lines[index].at)
                .accessibilityHidden(true)
        }
        ForEach(Array(zip(keys, plan.keys)), id: \.0) { key, place in
            self.key(key, width: plan.ring.step)
                .modifier(UnderTip(on: under == key))
                .position(place)
        }
    }

    @ViewBuilder private func key(_ key: ArcKey, width: CGFloat) -> some View {
        if case .empty(let index) = key {
            Menu { ArcToolMenu(tools: tools, index: index) } label: { ArcEmpty() }
                .disabled(tools.arc.followsBar)
                .accessibilityLabel(ArcWords.empty)
        } else {
            let on = state.isOn(key), isLive = state.isLive(key)
            ArcPress(plain: Self.way == 4, act: { state.heard.append("TAP"); state.choose(key) }) {
                mark(key, on: on)
                    .frame(width: min(width, Size.control), height: Size.control)
                    .background {
                        // A colour in hand has a ring, and all else a soft ground.
                        if !key.isColour {
                            Circle().fill(Color.field).padding(-Space.nudge / 2)
                                .opacity(on ? 1 : 0)
                                .animation(Motion.quick, value: on)
                        }
                    }
                    .contentShape(Circle())
            }
            .disabled(!isLive)
            .opacity(isLive ? 1 : 0.38)
            .animation(Motion.quick, value: isLive)
            .accessibilityLabel(name(key))
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("arc.\(key.id)")
        }
    }

    @ViewBuilder private func mark(_ key: ArcKey, on: Bool) -> some View {
        let kind = tools.tool, style = tools.style
        switch key {
        case .undo: GlyphView(glyph: .undo)
        case .redo: GlyphView(glyph: .redo)
        case .tool(let kind), .pen(let kind): GlyphView(glyph: kind.glyph, on: on, ink: ink(of: kind), inked: true)
        case .width(let index):
            Circle().fill(ink(of: kind) ?? Color.icon)
                .overlay { Circle().strokeBorder(Color.edge, lineWidth: 0.5) }
                .frame(width: dots[index], height: dots[index])
        case .colour(let index): Swatch(colour: Color(ink: tools.shown(style.colours(of: kind)[index])), chosen: on, cell: CGSize(width: Size.control, height: Size.control))
        case .moreColours, .allColours: PlusMark(chosen: on)
        case .eraser(let mode): Image(icon: mode == .whole ? "scribble" : "circle.dashed").font(.iconRow).foregroundStyle(on ? Color.iconOn : Color.icon)
        case .boxed(let boxed): Image(icon: boxed ? "rectangle.dashed" : "lasso").font(.iconRow).foregroundStyle(on ? Color.iconOn : Color.icon)
        case .line(let line): LineMark(line: line.style, even: line == .even || !kind.thickens).scaleEffect(0.55).frame(width: Space.s7)
        case .empty: EmptyView()
        }
    }

    /// The colour a tool writes in now; nil for one that has none.
    private func ink(of kind: ToolKind) -> Color? { kind.colours.isEmpty ? nil : Color(ink: tools.shown(tools.style(of: kind).ink(of: kind))) }

    /// The three widths as they are on the page. Where the thickest has no room they are all as much smaller.
    private var dots: [CGFloat] { ArcKey.dots(tools.style, of: tools.tool, zoom: state.zoom) }

    private func name(_ key: ArcKey) -> String {
        switch key {
        case .undo: ToolWords.undo
        case .redo: ToolWords.redo
        case .tool(let kind), .pen(let kind): kind.name
        case .empty: ArcWords.empty
        case .width(let index): "\(tools.tool == .eraser ? ToolWords.size : ToolWords.width) \(Self.number(tools.style.widths(of: tools.tool)[index]))"
        case .colour(let index): "\(ToolWords.colour) \(index + 1)"
        case .moreColours: ToolWords.otherColour
        case .allColours: ArcWords.allColours
        case .eraser(let mode): mode.name
        case .boxed(let boxed): boxed ? ToolWords.boxLoop : ToolWords.freeLoop
        case .line(let line): line == .pressed && tools.tool != .ballPen ? LineStyle.solid.name : line.name
        }
    }

    static func number(_ width: CGFloat) -> String { Double(width).formatted(.number.precision(.fractionLength(0...1))) }

    /// The tool in hand by its name, and under it what of it is being chosen, in the hole of the arc. The pencil
    /// writes there as on the rest of the page.
    private var caption: some View {
        VStack(spacing: 0) {
            Text(tools.tool.name).font(.app(.small, .medium)).foregroundStyle(Color.text)
            if state.more == .slider {
                Text(Self.number(tools.style.width(of: tools.tool))).font(.app(.small)).monospacedDigit().foregroundStyle(Color.text2)
            } else if let chosen = state.outer.first(where: { $0.isWay && state.isOn($0) }) {
                Text(name(chosen)).font(.app(.small)).foregroundStyle(Color.text2)
            }
        }
        .lineLimit(1).fixedSize()
        .padding(.horizontal, Space.s2).padding(.vertical, Space.nudge)
        .background(Color.box, in: RoundedRectangle(cornerRadius: Radius.key, style: .continuous))
        .environment(\.layoutDirection, .rightToLeft)
        .contentTransition(.opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: The pages of colours

    /// The tool's own row, where a second tap changes nothing, and the pages under it: a tap there puts a colour in the
    /// place of the chosen one.
    private var colours: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ColourKeys(tools: tools, onAgain: {})
                Spacer(minLength: 0)
            }
            ColourGrid(tools: tools).frame(height: 4 * Size.control, alignment: .top)
            HStack {
                Spacer()
                Button(ArcWords.done) { state.done() }
                    .font(.app(.label, .medium)).foregroundStyle(Color.text2)
                    .frame(minWidth: Size.control, minHeight: Size.control)
                    .accessibilityIdentifier("arc.done")
            }
        }
        .padding(.horizontal, Space.s2)
    }
}

extension ArcKey {
    var isColour: Bool { switch self { case .colour, .moreColours, .allColours: true; default: false } }
    /// A way the tool works, which a word says better than its picture.
    var isWay: Bool { switch self { case .eraser, .boxed, .line: true; default: false } }

    var id: String {
        switch self {
        case .undo: "undo"
        case .redo: "redo"
        case .tool(let kind): kind.rawValue
        case .empty(let index): "empty.\(index)"
        case .width(let index): "width.\(index)"
        case .colour(let index): "colour.\(index)"
        case .moreColours: "colours"
        case .allColours: "colours.all"
        case .eraser(let mode): "eraser.\(mode.rawValue)"
        case .boxed(let boxed): boxed ? "lasso.box" : "lasso.free"
        case .pen(let kind): "pen.\(kind.rawValue)"
        case .line(let line): "line.\(line)"
        }
    }

    /// How large the dots of the three widths are: as thick as each is on a page this large, or all of them so much
    /// smaller that the thickest has room and they still differ.
    static func dots(_ style: ToolStyle, of kind: ToolKind, zoom: CGFloat) -> [CGFloat] {
        let drawn = kind.widths.indices.map { index in
            var own = style
            (own.width, own.customWidth) = (index, nil)
            return own.drawn(of: kind) * (kind == .eraser ? 1 : zoom)
        }
        let fit = min(1, Size.swatch / max(drawn.max() ?? 1, 1))
        // A thin pen's widths are all less than can be told apart: each has a least size of its own.
        return drawn.enumerated().map { index, dot in max(dot * fit, 2.5 + 3.5 * CGFloat(index)) }
    }
}

extension PenLine {
    var style: LineStyle {
        switch self {
        case .pressed, .even: .solid
        case .dashed: .dashed
        case .dotted: .dotted
        }
    }
}

/// What the keys stand on: round at its ends, half a key past the first and the last. It grows and shrinks
/// with the number of its keys.
private struct ArcBand: View {
    let plan: ArcPlan

    var body: some View {
        ArcLine(centre: plan.centre, radius: plan.ring.radius, from: plan.from, to: plan.to)
            .stroke(Color.box, style: StrokeStyle(lineWidth: plan.ring.band, lineCap: .round))
            .modifier(Lifted())
            .accessibilityHidden(true)
    }
}

private struct ArcLine: Shape {
    let centre: CGPoint, radius: CGFloat
    var from: CGFloat, to: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(from, to) }
        set { (from, to) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        Path { $0.addArc(center: centre, radius: radius, startAngle: .radians(from), endAngle: .radians(to), clockwise: to < from) }
    }
}

/// The widths along the outer arc, thin at the right: a mark at each stop, larger as the width is, and a knob with a dot
/// of the ink. The knob goes from stop to stop under the tip, each with a tick in the pencil. The touch is the arc's own.
private struct ArcSlider: View {
    let state: ArcState
    let plan: ArcPlan
    let slides: Bool

    var body: some View {
        let tools = state.tools, kind = tools.tool, width = tools.style.width(of: kind), last = max(kind.allWidths.count - 1, 1)
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(0...last, id: \.self) { stop in
                let share = Double(stop) / Double(last), side = 2 + 5 * share
                Circle().fill(Color.text3).frame(width: side, height: side).position(plan.place(at: share))
            }
            Circle().fill(Color.box)
                .overlay { Circle().strokeBorder(Color.edge, lineWidth: 0.5) }
                .modifier(Lifted(high: false))
                .overlay {
                    let dot = min(WidthSlider.shown(tools.style, of: kind, zoom: state.zoom), Size.control - Space.s4)
                    Circle().fill(kind.colours.isEmpty ? Color.icon : Color(ink: tools.shown(tools.style.ink(of: kind))))
                        .overlay { if dot > 3 { Circle().strokeBorder(Color.edge, lineWidth: 0.5) } }
                        .frame(width: dot, height: dot)
                }
                .frame(width: Size.control - Space.s2, height: Size.control - Space.s2)
                // The knob is the slider to VoiceOver: the marks around it fill the whole page.
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(kind == .eraser ? ToolWords.size : ToolWords.width)
                .accessibilityValue(PencilArcView.number(width))
                .accessibilityAdjustableAction { tools.setWidth(kind.stop(after: width, up: $0 == .increment)) }
                .accessibilityIdentifier("arc.slider")
                .scaleEffect(slides && !Motion.isStill ? 1.15 : 1)
                .position(plan.place(at: kind.sliding(width)))
                .animation(Motion.quick, value: slides)
                .animation(Motion.quick, value: width)
        }
        // Without this the page-wide stack takes the place of the knob, its one element, and a touch that asks for the slider lands beside it.
        .accessibilityElement(children: .contain)
    }
}

struct ArcPress<L: View>: View {
    let plain: Bool, act: () -> Void
    @ViewBuilder let label: () -> L
    var body: some View {
        if plain { label().accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton).accessibilityAction(.default, act) } else {
            Button(action: act) { label() }.buttonStyle(PressStyle(isKey: true))
        }
    }
}

struct ArcTouch: ViewModifier {
    let way: Int
    let moved: (String, DragGesture.Value) -> Void, lifted: (String, DragGesture.Value) -> Void
    let isOff: Bool
    private var mask: GestureMask { isOff ? .subviews : .all }
    private func drag(_ name: String, _ least: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: least, coordinateSpace: .named("arc")).onChanged { moved(name, $0) }.onEnded { lifted(name, $0) }
    }
    func body(content: Content) -> some View {
        switch way {
        case 1: content.simultaneousGesture(drag("s", 0), including: mask)
        case 4: content.gesture(drag("g", 0), including: mask)
        default: content.simultaneousGesture(drag("s", 0), including: mask).highPriorityGesture(drag("h", Space.s3), including: mask)
        }
    }
}

/// A key grows a little while the tip is over it.
private struct UnderTip: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View { content.scaleEffect(on ? Motion.underTip : 1) }
}

/// A place of the arc that holds nothing.
private struct ArcEmpty: View {
    var body: some View {
        Circle().strokeBorder(Color.outline, style: StrokeStyle(lineWidth: Size.hair, dash: [Space.s1, Space.s1]))
            .frame(width: Size.control, height: Size.control)
            .contentShape(Circle())
    }
}

/// The tools one place of the arc can hold, and none.
private struct ArcToolMenu: View {
    let tools: ToolState
    let index: Int

    var body: some View {
        ForEach(ToolKind.allCases.filter(\.isHere), id: \.self) { kind in
            Button(kind.name, icon: kind.icon) { tools.arc.put(kind, at: index) }
        }
        Button(ArcWords.empty, icon: "circle.dashed") { tools.arc.put(nil, at: index) }
    }
}

/// The places of the arc, to change with a tap or a drag.
struct ArcSettings: View {
    @Bindable var tools: ToolState

    var body: some View {
        let slots = tools.arc.shown(bar: tools.kinds)
        Form {
            Section {
                HStack(spacing: 0) {
                    ForEach(slots.indices, id: \.self) { index in
                        Menu { ArcToolMenu(tools: tools, index: index) } label: {
                            if let kind = slots[index] {
                                GlyphView(glyph: kind.glyph)
                                    .frame(width: Size.control, height: Size.control)
                                    .background(Color.field, in: Circle())
                                    .contentShape(Circle())
                            } else { ArcEmpty() }
                        }
                        .draggable(String(index))
                        .dropDestination(for: String.self) { items, _ in
                            guard let from = items.first.flatMap(Int.init), slots.indices.contains(from) else { return false }
                            withAnimation(Motion.quick) { tools.arc.move(from, to: index) }
                            return true
                        }
                        .accessibilityLabel(slots[index]?.name ?? ArcWords.empty)
                        .accessibilityValue(ArcWords.place(index + 1, of: slots.count))
                        .accessibilityIdentifier("arcSettings.\(index)")
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, Space.s2)
                .disabled(tools.arc.followsBar)
                .opacity(tools.arc.followsBar ? 0.5 : 1)
                Toggle(ArcWords.followsBar, isOn: $tools.arc.followsBar)
                    .accessibilityIdentifier("arcSettings.followsBar")
            } footer: { Text(ArcWords.hint) }
            Section { Button(ToolWords.ownOrder) { tools.arc = PencilArc() }.disabled(tools.arc == PencilArc()) }
        }
        .navigationTitle(ArcWords.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
