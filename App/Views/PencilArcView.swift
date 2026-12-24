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

/// The arc a squeeze of the pencil opens around its tip: undo, set apart by a line; the five tools
/// of the student's choice; and the width, with the colour, and the kind of line of the one in
/// hand. A tool, a width or a line that was chosen closes it; undo leaves it open for the next one.
struct PencilArcView: View {
    @Bindable var tools: ToolState
    let canvas: CanvasHandle?
    let plan: ArcPlan
    let panel: CGRect
    let shown: ArcLayer.Shown
    let close: () -> Void

    var body: some View {
        let slots = tools.arc.shown(bar: tools.shown())
        ZStack(alignment: .topLeading) {
            Color.clear
            if let look = shown.look {
                choices(look)
                    .frame(width: panel.width, height: panel.height)
                    .modifier(ArcSurface())
                    .environment(\.layoutDirection, .rightToLeft)
                    .position(x: panel.midX, y: panel.midY)
                    .transition(.opacity)
            } else {
                ForEach(plan.lines.indices, id: \.self) { index in
                    Capsule().fill(Color.outline)
                        .frame(width: Space.s5, height: Size.hair)
                        .rotationEffect(.radians(plan.lines[index].angle))
                        .position(plan.lines[index].at)
                        .accessibilityHidden(true)
                }
                key(ToolWords.undo, "arrow.uturn.left") { canvas?.view?.undo() }
                    .disabled(canvas?.canUndo != true)
                    .opacity(canvas?.canUndo == true ? 1 : 0.4)
                    .accessibilityIdentifier("arc.undo")
                    .position(plan.keys[0])
                ForEach(slots.indices, id: \.self) { index in
                    slot(slots[index], at: index)
                        .position(plan.keys[index + 1])
                }
                ForEach(ArcLook.allCases, id: \.self) { look in
                    let on = look.isOf(tools.tool)
                    Button { shown.look = look } label: { face(on: false) { mark(look) } }
                        .buttonStyle(PressStyle())
                        .disabled(!on)
                        .opacity(on ? 1 : 0.4)
                        .accessibilityLabel(look == .width ? ArcWords.look : ToolWords.line)
                        .accessibilityIdentifier(look == .width ? "arc.width" : "arc.line")
                        .position(plan.keys[slots.count + (look == .width ? 1 : 2)])
                }
            }
        }
        // The places are the screen's: from the left, whatever the language.
        .environment(\.layoutDirection, .leftToRight)
        .animation(Motion.quick, value: shown.look)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tools.palette")
    }

    @ViewBuilder private func slot(_ kind: ToolKind?, at index: Int) -> some View {
        if let kind {
            let inHand = tools.tool == kind
            Button {
                tools.tap(kind)
                close()
            } label: { face(on: inHand) { Image(systemName: kind.icon).font(.iconBar) } }
                .buttonStyle(PressStyle())
                .accessibilityLabel(kind.name)
                .accessibilityAddTraits(inHand ? .isSelected : [])
                .accessibilityIdentifier("arc.\(kind.rawValue)")
        } else {
            Menu { ArcToolMenu(tools: tools, index: index) } label: { ArcEmpty() }
                .disabled(tools.arc.followsBar)
                .accessibilityLabel(ArcWords.empty)
        }
    }

    @ViewBuilder private func mark(_ look: ArcLook) -> some View {
        let (kind, style) = (tools.tool, tools.style)
        if look == .line { Image(systemName: "line.diagonal").font(.iconBar) } else {
            Circle().fill(kind.colours.isEmpty ? Color.text : Color(ink: tools.shown(style.ink(of: kind))))
                .overlay { Circle().strokeBorder(Color.edge) }
                .frame(width: dot(style), height: dot(style))
        }
    }

    private func dot(_ style: ToolStyle) -> CGFloat {
        style.customWidth.map { min(max($0, Size.dot), Size.swatch) } ?? Size.widthDots[min(max(style.width, 0), Size.widthDots.count - 1)] + Space.s1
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

    private func key(_ name: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { face(on: false) { Image(systemName: icon).font(.iconBar) } }
            .buttonStyle(PressStyle())
            .accessibilityLabel(name)
    }

    private func face(on: Bool, @ViewBuilder _ mark: () -> some View) -> some View {
        mark()
            .foregroundStyle(on ? Color(.systemBackground) : Color.text)
            .frame(width: Size.control, height: Size.control)
            .background(on ? Color.keyFill : .clear, in: Circle())
            .background(.regularMaterial, in: Circle())
            .overlay { Circle().strokeBorder(Color.edge) }
            .contentShape(Circle())
    }
}

private struct ArcSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.surface))
            .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
            .modifier(Lifted())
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
        let slots = tools.arc.shown(bar: tools.shown())
        Form {
            Section {
                HStack(spacing: 0) {
                    ForEach(slots.indices, id: \.self) { index in
                        Menu { ArcToolMenu(tools: tools, index: index) } label: {
                            if let kind = slots[index] {
                                Image(systemName: kind.icon).font(.iconBar).foregroundStyle(Color.text)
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
