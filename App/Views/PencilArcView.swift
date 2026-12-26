import SwiftUI

/// The two last keys of the arc: what they change of the tool in hand.
enum ArcLook: CaseIterable {
    case width, line

    /// The panel that takes the arc's place while a choice is made.
    /// With the pages of colours open (`picks`) it is higher.
    static func size(picks: Bool) -> CGSize {
        CGSize(width: 8 * Size.control + 2 * Space.s2, height: (picks ? 7 : 3) * Size.control + 2 * Space.s2)
    }

    /// Whether the tool has a choice of this kind.
    func isOf(_ kind: ToolKind) -> Bool {
        switch self {
        case .width: !kind.widths.isEmpty || !kind.colours.isEmpty
        case .line: kind.options.contains(.line)
        }
    }
}

/// The arc a squeeze of the pencil opens around its tip, one white band: undo, set apart by a line;
/// the five tools of the student's choice; and the width, with the colour, and the kind of line of the
/// one in hand. A tool, a colour or a line that was chosen closes it; undo leaves it open for the next one, and
/// so do the slider of widths and the pages of colours.
/// A tip that passes over the keys, in the air or along the band, feels each, and where it lifts is chosen;
/// lifted off the band, the arc goes back into the tip.
struct PencilArcView: View {
    @Bindable var tools: ToolState
    let canvas: CanvasHandle?
    let plan: ArcPlan
    let room: CGRect
    let shown: ArcLayer.Shown
    let close: () -> Void
    @State private var isOpen = false
    /// The key the tip is over, when it does something.
    @State private var under: Int?
    /// Where the pencil is when it came over that key.
    @State private var tip: CGPoint?

    private static let place = "arc"
    private var slots: [ToolKind?] { tools.arc.shown(bar: tools.kinds) }

    var body: some View {
        let slots = slots, panel = plan.panel(ArcLook.size(picks: shown.picks), in: self.room)
        GeometryReader { room in
            ZStack(alignment: .topLeading) {
                Color.clear
                if let look = shown.look {
                    choices(look)
                        .frame(width: panel.width, height: panel.height)
                        .modifier(FloatBox())
                        .environment(\.layoutDirection, .rightToLeft)
                        .position(x: panel.midX, y: panel.midY)
                        .transition(Motion.opens(from: unit(plan.keys[slots.count + (look == .width ? 1 : 2)], in: room.size)))
                } else {
                    band
                    if let under {
                        Circle().fill(Color.field)
                            .frame(width: Size.control, height: Size.control)
                            .position(plan.keys[under])
                            // It slides from key to key; with less motion it fades from one to the other.
                            .id(Motion.isStill ? under : 0)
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
                    GlyphKey(ToolWords.undo, .undo) { choose(0) }
                        .disabled(!isLive(0))
                        .accessibilityIdentifier("arc.undo")
                        .modifier(UnderTip(on: under == 0))
                        .position(plan.keys[0])
                    ForEach(slots.indices, id: \.self) { index in
                        slot(slots[index], at: index)
                            .modifier(UnderTip(on: under == index + 1))
                            .position(plan.keys[index + 1])
                    }
                    ForEach(ArcLook.allCases, id: \.self) { look in
                        let index = slots.count + (look == .width ? 1 : 2), on = isLive(index)
                        Button { choose(index) } label: { mark(look).modifier(ArcPlace()) }
                            .buttonStyle(PressStyle(isKey: true))
                            .disabled(!on)
                            .opacity(on ? 1 : 0.38)
                            .accessibilityLabel(look == .width ? ArcWords.look : ToolWords.line)
                            .accessibilityIdentifier(look == .width ? "arc.width" : "arc.line")
                            .modifier(UnderTip(on: under == index))
                            .position(plan.keys[index])
                    }
                }
            }
            .coordinateSpace(.named(Self.place))
            .onContinuousHover(coordinateSpace: .named(Self.place)) { hover in
                if case .active(let at) = hover { follow(at) } else { follow(nil) }
            }
            // From the touch itself, beside the tap of the key it came down on.
            .simultaneousGesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.place))
                .onChanged { follow($0.location) }
                .onEnded { _ in follow(nil) }, including: shown.look == nil ? .all : .subviews)
            // One that moves on along the band is no tap on the key it started from.
            .highPriorityGesture(DragGesture(minimumDistance: Space.s3, coordinateSpace: .named(Self.place)).onEnded { drag in
                if let key = plan.key(at: drag.location) { choose(key) } else { close() }
            }, including: shown.look == nil ? .all : .subviews)
            // Out of the pencil's tip.
            .scaleEffect(isOpen ? 1 : Motion.seed, anchor: unit(plan.centre, in: room.size))
            .opacity(isOpen ? 1 : 0)
        }
        // The places are the screen's: from the left, whatever the language.
        .environment(\.layoutDirection, .leftToRight)
        .animation(Motion.move, value: shown.look)
        .animation(Motion.move, value: shown.picks)
        .animation(Motion.give, value: under)
        .felt(.selection, under, at: tip) { $1 != nil }
        .onAppear { withAnimation(Motion.open) { isOpen = true } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tools.palette")
    }

    private func unit(_ point: CGPoint, in size: CGSize) -> UnitPoint { UnitPoint(x: point.x / max(size.width, 1), y: point.y / max(size.height, 1)) }

    // MARK: The keys, by their order along the band

    private func follow(_ tip: CGPoint?) {
        let key = (shown.look == nil ? tip.flatMap { plan.key(at: $0) } : nil).flatMap { isLive($0) ? $0 : nil }
        if key != under { (self.tip, under) = (tip, key) }
    }

    /// The key has something to do now.
    private func isLive(_ key: Int) -> Bool {
        if key == 0 { return canvas?.canUndo == true }
        if key <= slots.count { return slots[key - 1] != nil }
        return ArcLook.allCases[key - slots.count - 1].isOf(tools.tool)
    }

    private func choose(_ key: Int) {
        guard isLive(key) else { return }
        if key == 0 { canvas?.view?.undo() } else if key <= slots.count {
            guard let kind = slots[key - 1] else { return }
            tools.tap(kind)
            close()
        } else {
            under = nil
            shown.look = ArcLook.allCases[key - slots.count - 1]
        }
    }

    /// What the keys stand on: round at its ends, half a key past the first and the last.
    private var band: some View {
        Path { path in
            path.addArc(center: plan.centre, radius: ArcPlan.radius, startAngle: .radians(plan.ends.from), endAngle: .radians(plan.ends.to),
                        clockwise: plan.ends.to < plan.ends.from)
        }
        .stroke(Color.box, style: StrokeStyle(lineWidth: ArcPlan.band, lineCap: .round))
        .modifier(Lifted())
        .accessibilityHidden(true)
    }

    @ViewBuilder private func slot(_ kind: ToolKind?, at index: Int) -> some View {
        if let kind {
            let inHand = tools.tool == kind
            let ink = kind.colours.isEmpty ? nil : Color(ink: tools.shown(tools.style(of: ToolSlot(kind)).ink(of: kind)))
            Button { choose(index + 1) } label: { GlyphView(glyph: kind.glyph, on: inHand, ink: ink).modifier(ArcPlace()) }
                .buttonStyle(PressStyle(isKey: true))
                .accessibilityLabel(kind.name)
                .accessibilityAddTraits(inHand ? .isSelected : [])
                .accessibilityIdentifier("arc.\(kind.rawValue)")
        } else {
            Menu { ArcToolMenu(tools: tools, index: index) } label: { ArcEmpty() }
                .disabled(tools.arc.followsBar)
                .accessibilityLabel(ArcWords.empty)
        }
    }

    /// The width as a dot of the ink on a soft patch, and the line as the tool draws it.
    @ViewBuilder private func mark(_ look: ArcLook) -> some View {
        let (kind, style) = (tools.tool, tools.style)
        if look == .line { LineMark(line: style.line, even: style.even || !kind.thickens).scaleEffect(0.55).frame(width: Space.s7) } else {
            Circle().fill(kind.colours.isEmpty ? Color.icon : Color(ink: tools.shown(style.ink(of: kind))))
                .overlay { Circle().strokeBorder(Color.edge, lineWidth: 0.5) }
                .frame(width: dot(style), height: dot(style))
                .frame(width: Size.swatch, height: Size.swatch)
                .background(Color.field, in: Circle())
        }
    }

    private func dot(_ style: ToolStyle) -> CGFloat {
        min(WidthSlider.shown(style, of: tools.tool, zoom: canvas?.zoom ?? 1), Size.swatch)
    }

    /// A colour of the row or a line closes the arc: the pencil goes on with it. A width is slid, and one of
    /// the pages' colours is tried, so they leave it open.
    @ViewBuilder private func choices(_ look: ArcLook) -> some View {
        VStack(spacing: 0) {
            if look == .line {
                LineChoice(tools: tools)
            } else {
                if !tools.tool.widths.isEmpty { WidthSlider(tools: tools, zoom: canvas?.zoom ?? 1) }
                if !tools.tool.colours.isEmpty {
                    HStack(spacing: 0) {
                        ColourKeys(tools: tools, first: 7, onAgain: { shown.picks.toggle() })
                        Button { shown.picks.toggle() } label: { PlusMark(chosen: shown.picks) }
                            .buttonStyle(PressStyle(isKey: true))
                            .accessibilityLabel(ToolWords.otherColour)
                            .accessibilityIdentifier("arc.colours")
                    }
                    if shown.picks { ColourGrid(tools: tools).frame(height: 4 * Size.control, alignment: .top) }
                }
            }
            HStack {
                Spacer()
                Group {
                    if shown.picks {
                        Button(ArcWords.done, action: close)
                            .font(.app(.label, .medium)).foregroundStyle(Color.text2)
                            .frame(minWidth: Size.control, minHeight: Size.control)
                    } else {
                        BarKey(ArcWords.back, "chevron.right") { shown.look = nil }
                    }
                }
                    .accessibilityIdentifier("arc.back")
            }
        }
        .padding(.horizontal, Space.s2)
        .onChange(of: tools.style) { if !shown.picks, $1.sizes == $0.sizes, $1.customWidth == $0.customWidth { close() } }
    }
}

/// A key grows a little while the tip is over it.
private struct UnderTip: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View { content.scaleEffect(on ? Motion.underTip : 1) }
}

/// A key on the band.
private struct ArcPlace: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(width: Size.control, height: Size.control).contentShape(Circle())
    }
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
