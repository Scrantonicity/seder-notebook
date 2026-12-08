import SwiftUI

/// The bar of writing tools that floats over the page: undo and redo, the six tools, the saved
/// pens, and a key for what is used less. The tool in hand stands on a step of the surface; a
/// second tap on it opens its choices. The student drags the bar to the top or the bottom of
/// the page, and it stays there.
struct ToolBar: View {
    /// The name of the page area's coordinate space, in which the bar is dragged.
    static let area = "tools.area"

    let tools: ToolState
    let canvas: CanvasHandle
    let layout: ToolBarLayout
    @Binding var dock: ToolBarDock
    @Binding var open: ToolBarOpen
    /// How high the page area is: the bar docks in the half it is let go in.
    let areaHeight: CGFloat
    let onSettings: () -> Void
    /// How far the bar has been dragged from where it is docked.
    @GestureState private var dragged: CGFloat = 0

    var body: some View {
        HStack(spacing: 0) {
            if layout.undo {
                history
                divider
            }
            ForEach(ToolKind.allCases, id: \.self) { kind in
                ToolKey(kind: kind, inHand: tools.tool == kind,
                        colour: kind.inkType == nil ? nil : Color(ink: tools.style(of: kind).ink(of: kind))) {
                    open.tap(kind, in: tools)
                }
                .popover(isPresented: Binding(get: { open.options == kind }, set: { if !$0, open.options == kind { open.options = nil } })) {
                    ToolOptions(tools: tools)
                        .presentationCompactAdaptation(.popover)
                        .environment(\.layoutDirection, .rightToLeft)
                }
            }
            if layout.pens > 0 {
                divider
                ForEach(tools.savedPens, id: \.self) { PenKey(pen: $0, tools: tools) { open.close() } }
            }
            if layout.undo { divider }
            BarKey(ToolWords.more, "ellipsis", on: open.more) {
                let wasOpen = open.more
                open.close()
                open.more = !wasOpen
            }
            .accessibilityIdentifier("tools.more")
            .popover(isPresented: $open.more) {
                MorePanel(tools: tools, canvas: canvas, layout: layout, dock: $dock, open: $open, onSettings: onSettings)
                    .presentationCompactAdaptation(.popover)
                    .environment(\.layoutDirection, .rightToLeft)
            }
        }
        .padding(.horizontal, ToolBarLayout.padding)
        .frame(height: ToolBarLayout.key)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.surface))
        .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
        // What the bar is held by.
        .overlay(alignment: .top) {
            Capsule().fill(Color.outline)
                .frame(width: Size.grip.width, height: Size.grip.height)
                .padding(.vertical, Space.nudge)
                .accessibilityHidden(true)
        }
        .modifier(Lifted())
        // The whole bar takes a touch: none falls through between its keys onto the page.
        .contentShape(Rectangle())
        .offset(y: dragged)
        .simultaneousGesture(drag)
        .padding(.vertical, ToolBarLayout.margin)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tools.bar")
    }

    private var history: some View {
        Group {
            BarKey(ToolWords.undo, "arrow.uturn.left") { canvas.view?.undo() }
                .disabled(!canvas.canUndo)
                .accessibilityIdentifier("tools.undo")
            BarKey(ToolWords.redo, "arrow.uturn.right") { canvas.view?.redo() }
                .disabled(!canvas.canRedo)
                .accessibilityIdentifier("tools.redo")
        }
    }

    private var divider: some View {
        Color.hair
            .frame(width: Size.hair, height: Space.s6)
            .padding(.horizontal, (ToolBarLayout.divider - Size.hair) / 2)
    }

    /// The bar follows the finger up and down, and docks in the half of the page area it is
    /// let go in, or thrown towards.
    private var drag: some Gesture {
        DragGesture(minimumDistance: Space.s3, coordinateSpace: .named(Self.area))
            .updating($dragged) { value, dragged, _ in dragged = value.translation.height }
            .onEnded { value in
                let to = ToolBarDock.after(dragEndingAt: value.predictedEndLocation.y, in: areaHeight)
                withAnimation(Motion.calm) { dock = to }
            }
    }
}

/// A writing tool in the bar. Under a tool that writes, a short line of the colour it writes in.
private struct ToolKey: View {
    let kind: ToolKind
    let inHand: Bool
    /// Nil for the eraser and the lasso.
    let colour: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ToolIcon(kind: kind)
                .modifier(BarKeyLook(on: inHand))
                .overlay(alignment: .bottom) {
                    if let colour {
                        Capsule().fill(colour)
                            .overlay { Capsule().strokeBorder(Color.edge) }
                            .frame(width: Size.inkLine.width, height: Size.inkLine.height)
                            .padding(.bottom, Space.s2)
                    }
                }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(kind.name)
        .accessibilityAddTraits(inHand ? .isSelected : [])
        .accessibilityIdentifier("tools.\(kind.rawValue)")
    }
}

/// The picture of a tool: the system's, and for the ball pen, which the system has none of, a
/// pen drawn in the same weight.
struct ToolIcon: View {
    let kind: ToolKind

    var body: some View {
        switch kind {
        case .ballPen:
            BallPen()
                .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .frame(width: 20, height: 20)
                // Leaning the way the system's pencil leans, whichever way the screen reads.
                .environment(\.layoutDirection, .leftToRight)
                .accessibilityHidden(true)
        case .fountainPen: Image(systemName: "pencil.tip")
        case .pencil: Image(systemName: "pencil")
        case .highlighter: Image(systemName: "highlighter")
        case .eraser: Image(systemName: "eraser")
        case .lasso: Image(systemName: "lasso")
        }
    }
}

/// A ball pen leaning as the system's pencil does: a barrel with a round end and a clip, and
/// a cone that ends in the ball.
private struct BallPen: Shape {
    func path(in rect: CGRect) -> Path {
        // Drawn upright, its point down, in a box of 20 by 20 about the middle; then leant.
        var pen = Path()
        pen.addRoundedRect(in: CGRect(x: -2.6, y: -9.5, width: 5.2, height: 12.5), cornerSize: CGSize(width: 2.4, height: 2.4))
        pen.move(to: CGPoint(x: -2.4, y: 3))
        pen.addLine(to: CGPoint(x: 0, y: 9.5))
        pen.addLine(to: CGPoint(x: 2.4, y: 3))
        pen.move(to: CGPoint(x: 2.6, y: -6.5))
        pen.addLine(to: CGPoint(x: 5, y: -6.5))
        pen.addLine(to: CGPoint(x: 5, y: -1))
        let scale = min(rect.width, rect.height) / 20
        return pen.applying(CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: scale, y: scale).rotated(by: .pi / 4))
    }
}

/// A round patch of a colour; the chosen one wears a ring.
struct Swatch: View {
    let colour: Color
    var chosen = false

    var body: some View {
        Circle().fill(colour)
            .overlay { Circle().strokeBorder(Color.edge) }
            .frame(width: Size.swatch, height: Size.swatch)
            .padding(Space.s1)
            .overlay { if chosen { Circle().strokeBorder(Color.text, lineWidth: Size.ring) } }
            .frame(width: Size.control, height: Size.control)
            .contentShape(Rectangle())
    }
}

/// A saved pen: a tap takes it, a long press offers to remove it.
struct PenKey: View {
    let pen: FavouritePen
    let tools: ToolState
    /// Called once the pen is in hand.
    var taken: () -> Void = {}

    var body: some View {
        let kind = ToolKind(inkType: pen.inkType)
        Button {
            tools.take(pen)
            taken()
        } label: {
            Swatch(colour: Color(ink: pen.colour), chosen: tools.pen == pen)
        }
        .buttonStyle(PressStyle())
        .contextMenu {
            Button(ToolWords.remove, systemImage: "trash", role: .destructive) { tools.forget(pen) }
        }
        .accessibilityLabel("\(ToolWords.savedPen): \(kind.name)")
        .accessibilityAddTraits(tools.pen == pen ? .isSelected : [])
        .accessibilityIdentifier("tools.savedPen")
    }
}

/// What is behind the key for more: the saved pens where the bar has no room for them, undo
/// and redo in a sliver, the ruler, where the bar is docked, and the pen and finger settings.
private struct MorePanel: View {
    let tools: ToolState
    let canvas: CanvasHandle
    let layout: ToolBarLayout
    @Binding var dock: ToolBarDock
    @Binding var open: ToolBarOpen
    let onSettings: () -> Void
    /// The settings were asked for: they open once this panel is gone.
    @State private var toSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if layout.pensFolded {
                Text(ToolWords.savedPens)
                    .font(.app(.note, .medium))
                    .foregroundStyle(Color.text3)
                    .padding(.horizontal, Space.s4)
                    .padding(.top, Space.s3)
                    .accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Size.control), spacing: 0)], alignment: .leading, spacing: 0) {
                    ForEach(tools.savedPens, id: \.self) { PenKey(pen: $0, tools: tools) }
                }
                .padding(.horizontal, Space.s2)
                .padding(.bottom, Space.s1)
                line
            }
            if !layout.undo {
                row(ToolWords.undo, "arrow.uturn.left", enabled: canvas.canUndo) { canvas.view?.undo() }
                row(ToolWords.redo, "arrow.uturn.right", enabled: canvas.canRedo) { canvas.view?.redo() }
                line
            }
            row(ToolWords.ruler, "ruler", on: canvas.rulerOn) { canvas.view?.toggleRuler() }
                .accessibilityIdentifier("tools.ruler")
            row(dock.other.moveName, dock == .top ? "arrow.down.to.line" : "arrow.up.to.line") {
                open.close()
                withAnimation(Motion.calm) { dock = dock.other }
            }
            .accessibilityIdentifier("tools.dock")
            row(ToolWords.settings, "hand.draw") {
                toSettings = true
                open.close()
            }
            .accessibilityIdentifier("tools.settings")
        }
        .padding(.vertical, Space.s2)
        .frame(width: 264)
        // A sheet cannot come up while this panel is still going away.
        .onDisappear { if toSettings { onSettings() } }
    }

    private var line: some View {
        Color.hair.frame(height: Size.hair).padding(.vertical, Space.s1)
    }

    private func row(_ title: String, _ icon: String, on: Bool = false, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s3) {
                Image(systemName: icon).font(.iconRow).foregroundStyle(Color.text2).frame(width: Size.iconColumn)
                Text(title).font(.app(.body)).foregroundStyle(Color.text)
                Spacer(minLength: Space.s3)
                if on { Image(systemName: "checkmark").font(.iconSmall).foregroundStyle(Color.text2) }
            }
            .padding(.horizontal, Space.s4)
            .frame(height: Size.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
