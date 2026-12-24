import SwiftUI

/// The bar of writing tools that floats over the page: undo and redo, the six tools standing
/// in it as the things they are, the quick strip of the tool in hand (its first colours and
/// its widths, a tap each), the saved pens, and a key for what is used less. The tool in hand
/// stands higher than the others, on a step of the surface; a second tap on it opens all its
/// choices. The student drags the bar to any side of the page, and it stays there: at the right
/// and the left it stands upright. An arrow turns it to the tools that do not stand in it.
struct ToolBar: View {
    let tools: ToolState
    let canvas: CanvasHandle
    let layout: ToolBarLayout
    @Binding var dock: ToolBarDock
    @Binding var open: ToolBarOpen
    /// How large the page area is: the bar docks at the side it is let go nearest to.
    let area: CGSize
    let onSettings: () -> Void
    /// How far the bar has been dragged from where it is docked.
    @GestureState private var dragged = CGSize.zero

    var body: some View {
        // Under 900 points the strip is a row of its own, at the bar's side towards the page.
        let stripRow = layout.strip != .inRow && layout.strip != .away && tools.tool.hasStrip
        let stripFirst = dock == .bottom || dock == .left
        let across = layout.upright ? AnyLayout(HStackLayout(spacing: ToolBarLayout.gap)) : AnyLayout(VStackLayout(spacing: ToolBarLayout.gap))
        across {
            if stripRow, stripFirst { strip }
            row
            if stripRow, !stripFirst { strip }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .offset(dragged)
        // Before the keys': a drag that starts on a key moves the bar and is no tap on the key.
        .highPriorityGesture(drag)
        // The finger's way to the right is to the right.
        .environment(\.layoutDirection, .leftToRight)
        .onChange(of: tools.hand) { _, tool in open.toolChanged(to: tool) }
        .padding(layout.upright ? .horizontal : .vertical, ToolBarLayout.margin)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tools.bar")
    }

    private var row: some View {
        let upright = layout.upright, pages = tools.pages(most: layout.tools), page = open.page % pages.count
        let along = upright ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return along {
            if layout.undo {
                BigKey(title: ToolWords.undo, icon: "arrow.uturn.left", upright: upright) { canvas.view?.undo() }
                    .disabled(!canvas.canUndo)
                    .accessibilityIdentifier("tools.undo")
                BigKey(title: ToolWords.redo, icon: "arrow.uturn.right", upright: upright) { canvas.view?.redo() }
                    .disabled(!canvas.canRedo)
                    .accessibilityIdentifier("tools.redo")
                divider
            }
            ForEach(pages[page], id: \.self) { slot in
                let kind = slot.kind
                ToolKey(kind: kind, inHand: tools.hand == slot,
                        colour: kind.colours.isEmpty ? nil : Color(ink: tools.shown(tools.style(of: slot).ink(of: kind))),
                        name: slot.name, id: slot.rawValue, upright: upright) {
                    open.tap(slot, in: tools)
                }
                .popover(isPresented: Binding(get: { open.options == slot }, set: { if !$0, open.options == slot { open.options = nil } })) {
                    ToolOptions(tools: tools, canvas: canvas)
                        .presentationCompactAdaptation(.popover)
                        .environment(\.layoutDirection, .rightToLeft)
                }
            }
            // A page with fewer tools keeps the bar's size: no key moves under the hand.
            let empty = CGFloat(pages[0].count - pages[page].count)
            if empty > 0 { Color.clear.frame(width: upright ? ToolBarLayout.height : empty * ToolBarLayout.key, height: upright ? empty * ToolBarLayout.step : ToolBarLayout.height) }
            if layout.turns {
                let last = page == pages.count - 1
                BigKey(title: last ? ToolWords.mainTools : ToolWords.otherTools, icon: upright ? (last ? "chevron.up" : "chevron.down") : (last ? "chevron.right" : "chevron.left"),
                       on: page > 0, upright: upright) {
                    withAnimation(Motion.quick) { open.turn(of: pages.count) }
                }
                .accessibilityIdentifier("tools.page")
            }
            if layout.strip == .inRow {
                // With the lasso in hand its room stays, empty: no key moves under the hand.
                divider.opacity(tools.tool.hasStrip ? 1 : 0)
                ZStack(alignment: .leading) {
                    Color.clear
                    if tools.tool.hasStrip { ToolStrip(tools: tools) { open.showOptions(in: tools) } }
                }
                .frame(width: ToolBarLayout.fullStrip)
            }
            if layout.saves {
                divider
                ForEach(tools.savedPens.prefix(layout.pens), id: \.self) { PenKey(pen: $0, tools: tools, tip: true) { open.close() } }
                // The pen in hand joins the row.
                let canSave = tools.saving == .open && tools.tool.options.contains(.save)
                Button { tools.savePen() } label: { SaveMark(kind: tools.tool.options.contains(.save) ? tools.tool : .ballPen) }
                    .buttonStyle(PressStyle())
                    .disabled(!canSave)
                    .opacity(canSave ? 1 : 0.35)
                    .accessibilityLabel(ToolWords.savePen)
                    .accessibilityIdentifier("tools.savePen.bar")
            }
            if layout.undo || upright { divider }
            BigKey(title: ToolWords.more, icon: "ellipsis", on: open.more, upright: upright) {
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
        .padding(upright ? .vertical : .horizontal, layout.padding)
        .frame(width: upright ? ToolBarLayout.height : nil, height: upright ? nil : ToolBarLayout.height)
        .modifier(BarSurface())
        // The whole row takes a touch: none falls through between its keys onto the page. Beside
        // a strip that is narrower than the bar the page shows, and the pencil writes there.
        .contentShape(Rectangle())
        // What the bar is held by.
        .overlay(alignment: .top) {
            Capsule().fill(Color.outline)
                .frame(width: Size.grip.width, height: Size.grip.height)
                .padding(.vertical, Space.nudge)
                .accessibilityHidden(true)
        }
    }

    /// The quick strip as a row of its own.
    private var strip: some View {
        let upright = layout.upright
        return ToolStrip(tools: tools, widths: layout.strip != .short, upright: upright) { open.showOptions(in: tools) }
            .padding(upright ? .vertical : .horizontal, layout.padding)
            .frame(width: upright ? ToolBarLayout.stripHeight : nil, height: upright ? nil : ToolBarLayout.stripHeight)
            .modifier(BarSurface())
            .contentShape(Rectangle().inset(by: -ToolBarLayout.gap)) // and the gap between it and the bar
    }

    private var divider: some View { BarLine(upright: layout.upright) }

    /// The bar follows the finger, and docks at the side of the page area it is let go nearest
    /// to, or thrown towards.
    private var drag: some Gesture {
        DragGesture(minimumDistance: Space.s3, coordinateSpace: .global)
            .updating($dragged) { value, dragged, _ in dragged = value.translation }
            .onEnded { value in
                let to = dock.after(value.predictedEndTranslation, in: area)
                withAnimation(Motion.calm) { dock = to }
            }
    }
}

extension ToolBarDock {
    /// Where the bar stands in a page area that reads from right to left.
    var alignment: Alignment {
        switch self {
        case .bottom: .bottom
        case .top: .top
        case .right: .leading
        case .left: .trailing
        }
    }

    /// The side of the page an upright bar `width` wide takes for itself. The page lies beside
    /// it, so nothing that is written is ever under it.
    func beside(_ width: CGFloat) -> EdgeInsets {
        let room = width + 2 * ToolBarLayout.margin
        return EdgeInsets(top: 0, leading: self == .right ? room : 0, bottom: 0, trailing: self == .left ? room : 0)
    }
}

/// A line between two groups of keys of the bar.
private struct BarLine: View {
    var upright = false

    var body: some View {
        Color.hair
            .frame(width: upright ? Space.s8 : Size.hair, height: upright ? Size.hair : Space.s8)
            .padding(upright ? .vertical : .horizontal, (ToolBarLayout.divider - Size.hair) / 2)
    }
}

/// What the bar and its strip are made of: the system's material, a line around it, and the
/// one soft shadow of what floats over the page.
private struct BarSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.surface))
            .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
            .modifier(Lifted())
    }
}

/// A key of the bar that is no tool: a picture, a key wide and as high as the bar (in an upright
/// bar, a key high and as wide as it).
private struct BigKey: View {
    let title: String
    let icon: String
    var on = false
    var upright = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .labelStyle(.iconOnly)
                .font(.iconTool)
                .foregroundStyle(on ? Color.text : Color.text2)
                .frame(width: upright ? ToolBarLayout.height : ToolBarLayout.key, height: upright ? ToolBarLayout.key : ToolBarLayout.height)
                .background {
                    if on { RoundedRectangle(cornerRadius: Radius.key).fill(Color.field).padding(upright ? .horizontal : .vertical, Space.s2).padding(upright ? .vertical : .horizontal, Space.nudge) }
                }
                .contentShape(Rectangle())
                .opacity(isEnabled ? 1 : 0.35)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The key that saves the pen in hand: the place of the next saved pen, still empty, under a "+".
private struct SaveMark: View {
    let kind: ToolKind

    var body: some View {
        ToolPicture(kind: kind, colour: Color.toolBody)
            .opacity(0.45)
            .offset(y: Size.tool.height - Size.penTip)
            .frame(width: ToolBarLayout.key, height: ToolBarLayout.height, alignment: .bottom)
            .clipped()
            .overlay(alignment: .top) {
                Image(systemName: "plus").font(.iconSmall).foregroundStyle(Color.text2).padding(.top, Space.s3)
            }
            .contentShape(Rectangle())
    }
}

/// "+" in a ring: the way to one more of what stands before it.
struct PlusMark: View {
    var chosen = false

    var body: some View {
        Image(systemName: "plus")
            .font(.iconSmall)
            .foregroundStyle(Color.text2)
            .frame(width: Size.swatch, height: Size.swatch)
            .overlay { Circle().strokeBorder(Color.outline) }
            .padding(Space.s1)
            .overlay { if chosen { Circle().strokeBorder(Color.text, lineWidth: Size.ring) } }
            .frame(width: Size.control, height: Size.control)
            .contentShape(Rectangle())
    }
}

/// A writing tool in the bar, drawn as the thing it is, its tip in the colour it writes in.
/// The tool in hand stands whole, on a step of the surface; the others stand a little lower,
/// their feet under the bar's edge, and a little dimmed.
struct ToolKey: View {
    let kind: ToolKind
    let inHand: Bool
    /// Nil for a tool that has no colour.
    let colour: Color?
    /// What it is called where there is more than one of its kind.
    var name: String?
    var id: String?
    /// In an upright bar a key is lower, and the foot of the tool is cut off.
    var upright = false
    let action: () -> Void

    var body: some View {
        let cut = upright ? ToolBarLayout.height - ToolBarLayout.step : 0
        Button(action: action) {
            ToolPicture(kind: kind, colour: colour)
                .opacity(inHand ? 1 : 0.7)
                .offset(y: cut + (inHand ? 0 : Size.toolRise))
                .frame(width: upright ? ToolBarLayout.height : ToolBarLayout.key, height: ToolBarLayout.height - cut, alignment: .bottom)
                .background {
                    if inHand { RoundedRectangle(cornerRadius: Radius.key).fill(Color.field).padding(.top, upright ? Space.nudge : Space.s1).padding(.horizontal, upright ? Space.s2 : Space.nudge) }
                }
                .clipped()
                .contentShape(Rectangle())
                .animation(Motion.quick, value: inHand)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(name ?? kind.name)
        .accessibilityAddTraits(inHand ? .isSelected : [])
        .accessibilityIdentifier("tools.\(id ?? kind.rawValue)")
    }
}

/// The quick strip of the tool in hand: the first colours of its row with a key to all its
/// choices, and its three widths. One tap each. For the eraser: what it takes, and its sizes.
struct ToolStrip: View {
    @Bindable var tools: ToolState
    /// Without them where there is no room: they are in the tool's panel.
    var widths = true
    /// Beside a bar that is upright: a key under a key. What the eraser takes is then in its panel.
    var upright = false
    /// The key after the colours: opens the tool's panel, where the rest of them are.
    let more: () -> Void

    var body: some View {
        let kind = tools.tool
        let along = upright ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        along {
            if kind == .eraser, !upright {
                Choice(values: EraserMode.allCases, name: \.name, selection: $tools.style.eraser)
                    .frame(width: ToolBarLayout.shortStrip)
            } else {
                ColourKeys(tools: tools, first: tools.style.quickColours(of: kind))
                Button(action: more) { PlusMark(chosen: tools.style.usesOtherColour(of: kind)) }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(kind == .eraser ? ToolWords.eraserMode : ToolWords.otherColour)
                    .accessibilityIdentifier("tools.strip.more")
            }
            if widths {
                BarLine(upright: upright)
                WidthDots(tools: tools, upright: upright)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tools.strip")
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

/// A saved pen: a tap takes it, a long press offers to remove it. In the bar it shows as the
/// tip of its kind of pen in its colour, a little higher when it is the pen in hand; in a
/// panel, as a round patch of its colour.
struct PenKey: View {
    let pen: FavouritePen
    let tools: ToolState
    var tip = false
    /// Called once the pen is in hand.
    var taken: () -> Void = {}

    var body: some View {
        let kind = ToolKind(inkType: pen.inkType)
        let inHand = tools.pen == pen
        Button {
            tools.take(pen)
            taken()
        } label: {
            if tip {
                ToolPicture(kind: kind, colour: Color(ink: tools.shown(pen.colour)))
                    .opacity(inHand ? 1 : 0.7)
                    .offset(y: Size.tool.height - Size.penTip - (inHand ? Size.toolRise : 0))
                    .frame(width: ToolBarLayout.key, height: ToolBarLayout.height, alignment: .bottom)
                    .clipped()
                    .contentShape(Rectangle())
                    .animation(Motion.quick, value: inHand)
            } else {
                Swatch(colour: Color(ink: tools.shown(pen.colour)), chosen: inHand)
            }
        }
        .buttonStyle(PressStyle())
        .contextMenu {
            Button(ToolWords.remove, systemImage: "trash", role: .destructive) { tools.forget(pen) }
        }
        .accessibilityLabel("\(ToolWords.savedPen): \(kind.name)")
        .accessibilityAddTraits(inHand ? .isSelected : [])
        .accessibilityIdentifier("tools.savedPen")
    }
}

/// What is behind the key for more: the saved pens where the bar has no room for them, undo
/// and redo in a sliver, the tools that are not in the bar, the ruler, where the bar is docked,
/// and the pen and finger settings.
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
        // Where the bar has an arrow to them they are behind that.
        let folded = layout.turns ? [] : tools.away(most: layout.tools)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(folded, id: \.self) { slot in
                row(slot.name, slot.kind.icon) {
                    open.close()
                    tools.tap(slot)
                }
                .accessibilityIdentifier("tools.more.\(slot.rawValue)")
            }
            if !folded.isEmpty { line }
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
            row(MeasureWords.title, "ruler.fill", on: tools.measuring != nil) {
                open.close()
                if tools.measuring == nil { canvas.measures.begin(with: tools) } else { tools.stopMeasuring() }
            }
            .accessibilityIdentifier("tools.measure")
            row(WindowWords.title, "rectangle.and.pencil.and.ellipsis", on: canvas.writing.isOpen) {
                open.close()
                withAnimation(Motion.calm) {
                    if canvas.writing.isOpen { canvas.writing.close() } else if let view = canvas.view { canvas.writing.open(on: view) }
                }
            }
            .accessibilityIdentifier("tools.window")
            Choice(title: ToolWords.place, values: [ToolBarDock.right, .top, .bottom, .left], name: \.moveName,
                   selection: Binding(get: { dock }, set: { side in
                       open.close()
                       withAnimation(Motion.calm) { dock = side }
                   }))
                .padding(.horizontal, Space.s4)
                .padding(.vertical, Space.s1)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("tools.dock")
            row(ToolWords.settings, "gearshape") {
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
