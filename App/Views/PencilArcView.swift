import SwiftUI

/// The two last keys of the arc: what they change of the tool in hand.
enum ArcLook: CaseIterable {
    case width, line

    /// The panel that takes the arc's place while a choice is made.
    static let size = CGSize(width: 8 * Size.control + 2 * Space.s2, height: 3 * Size.control + 2 * Space.s2)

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
/// one in hand. A tool, a width or a line that was chosen closes it; undo leaves it open for the next one.
struct PencilArcView: View {
    @Bindable var tools: ToolState
    let canvas: CanvasHandle?
    let plan: ArcPlan
    let panel: CGRect
    let shown: ArcLayer.Shown
    let close: () -> Void
    @State private var isOpen = false

    var body: some View {
        let slots = tools.arc.shown(bar: tools.kinds)
        GeometryReader { room in
            ZStack(alignment: .topLeading) {
                Color.clear
                if let look = shown.look {
                    choices(look)
                        .frame(width: panel.width, height: panel.height)
                        .modifier(FloatBox())
                        .environment(\.layoutDirection, .rightToLeft)
                        .position(x: panel.midX, y: panel.midY)
                        .transition(.scale(scale: Motion.isStill ? 1 : 0.9).combined(with: .opacity))
                } else {
                    band
                    ForEach(plan.lines.indices, id: \.self) { index in
                        Color.divide
                            .frame(width: Space.s6, height: Size.hair)
                            .rotationEffect(.radians(plan.lines[index].angle))
                            .position(plan.lines[index].at)
                            .accessibilityHidden(true)
                    }
                    GlyphKey(ToolWords.undo, .undo) { canvas?.view?.undo() }
                        .disabled(canvas?.canUndo != true)
                        .accessibilityIdentifier("arc.undo")
                        .position(plan.keys[0])
                    ForEach(slots.indices, id: \.self) { index in
                        slot(slots[index], at: index)
                            .position(plan.keys[index + 1])
                    }
                    ForEach(ArcLook.allCases, id: \.self) { look in
                        let on = look.isOf(tools.tool)
                        Button { shown.look = look } label: { mark(look).modifier(ArcPlace()) }
                            .buttonStyle(PressStyle(isKey: true))
                            .disabled(!on)
                            .opacity(on ? 1 : 0.38)
                            .accessibilityLabel(look == .width ? ArcWords.look : ToolWords.line)
                            .accessibilityIdentifier(look == .width ? "arc.width" : "arc.line")
                            .position(plan.keys[slots.count + (look == .width ? 1 : 2)])
                    }
                }
            }
            // Out of the pencil's tip.
            .scaleEffect(isOpen ? 1 : Motion.seed, anchor: UnitPoint(x: plan.centre.x / max(room.size.width, 1), y: plan.centre.y / max(room.size.height, 1)))
            .opacity(isOpen ? 1 : 0)
        }
        // The places are the screen's: from the left, whatever the language.
        .environment(\.layoutDirection, .leftToRight)
        .animation(Motion.move, value: shown.look)
        .onAppear { withAnimation(Motion.open) { isOpen = true } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tools.palette")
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
            Button {
                tools.tap(kind)
                close()
            } label: { GlyphView(glyph: kind.glyph, on: inHand, ink: ink).modifier(ArcPlace()) }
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
        if look == .line { LineMark(line: style.line).scaleEffect(0.55).frame(width: Space.s7) } else {
            Circle().fill(kind.colours.isEmpty ? Color.icon : Color(ink: tools.shown(style.ink(of: kind))))
                .overlay { Circle().strokeBorder(Color.edge, lineWidth: 0.5) }
                .frame(width: dot(style), height: dot(style))
                .frame(width: Size.swatch, height: Size.swatch)
                .background(Color.field, in: Circle())
        }
    }

    private func dot(_ style: ToolStyle) -> CGFloat {
        style.customWidth.map { min(max($0, Size.dot), Size.swatch - Space.s1) } ?? Size.widthDots[min(max(style.width, 0), Size.widthDots.count - 1)]
    }

    /// A choice closes the arc: the pencil goes on with it.
    @ViewBuilder private func choices(_ look: ArcLook) -> some View {
        let before = tools.style
        VStack(spacing: 0) {
            if look == .line {
                Choice(title: ToolWords.line, values: LineStyle.allCases, name: \.name, selection: $tools.style.line)
            } else {
                if !tools.tool.colours.isEmpty { HStack(spacing: 0) { ColourKeys(tools: tools, first: 8) } }
                if !tools.tool.widths.isEmpty { WidthDots(tools: tools) }
            }
            HStack {
                Spacer()
                Button(ArcWords.back) { shown.look = nil }
                    .font(.app(.label, .medium)).foregroundStyle(Color.text2)
                    .frame(minWidth: Size.control, minHeight: Size.control)
                    .accessibilityIdentifier("arc.back")
            }
        }
        .padding(.horizontal, Space.s2)
        .onChange(of: tools.style) { if $1 != before { close() } }
    }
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
        ForEach(ToolKind.allCases, id: \.self) { kind in
            Button(kind.name, systemImage: kind.icon) { tools.arc.put(kind, at: index) }
        }
        Button(ArcWords.empty, systemImage: "circle.dashed") { tools.arc.put(nil, at: index) }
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
