import SwiftUI

/// The pages of colours, sixteen to a page: first the ready ones, then three pages the student fills
/// with their own, the same for every tool. A tap puts a colour in the place of the chosen one in
/// the tool's row. The wheel opens the iPad's picker, with its eyedropper and its codes, and what is
/// picked there joins the student's own.
struct ColourGrid: View {
    static let columns = [GridItem(.adaptive(minimum: Size.control, maximum: Size.control), spacing: 0)]
    private static let onPage = 16
    private static let pages = 1 + ToolState.mostOwnColours / onPage

    let tools: ToolState
    @State private var page: Int? = 0
    @State private var picking: Picking?

    /// What the picker is open for: a new colour, or another in the place of one of the student's.
    private struct Picking: Identifiable {
        var place: Int?
        var id: Int { place ?? -1 }
    }

    var body: some View {
        VStack(spacing: Space.s2) {
            HStack {
                Text(page == 0 ? ToolWords.readyColours : ToolWords.myColours)
                    .font(.app(.note, .medium))
                    .foregroundStyle(Color.text3)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { picking = Picking() } label: {
                    Circle().fill(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
                        .overlay { Circle().fill(Color(.systemBackground)).padding(Space.s2 - 1) }
                        .frame(width: Size.swatch, height: Size.swatch)
                        .frame(width: Size.control, height: Size.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(isKey: true))
                .accessibilityLabel(ToolWords.newColour)
                .accessibilityIdentifier("tools.colour.other")
            }
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(0..<Self.pages, id: \.self) { index in
                        LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 0) { places(index) }
                            .containerRelativeFrame(.horizontal)
                            .id(index)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)
            HStack(spacing: Space.s2) {
                ForEach(0..<Self.pages, id: \.self) { index in
                    Circle().fill(index == page ? Color.icon : Color.divide).frame(width: Size.dot - 1, height: Size.dot - 1)
                }
            }
            .animation(Motion.quick, value: page)
            .accessibilityHidden(true)
        }
        .sheet(item: $picking) { picking in
            let own = picking.place.map { tools.ownColours[$0] }
            ColourPicker(colour: tools.shown(own ?? tools.style.ink(of: tools.tool))) { picked in
                let colour = tools.kept(picked)
                tools.keepColour(colour, at: picking.place)
                tools.setColour(colour)
                page = (picking.place ?? tools.ownColours.count - 1) / Self.onPage + 1
            }
            .presentationDetents([.medium, .large])
        }
    }

    @ViewBuilder private func places(_ index: Int) -> some View {
        if index == 0 {
            ForEach(ToolKind.readyColours.indices, id: \.self) { key(ToolKind.readyColours[$0]) }
        } else {
            let own = tools.ownColours
            ForEach((index - 1) * Self.onPage..<index * Self.onPage, id: \.self) { place in
                if own.indices.contains(place) {
                    key(own[place]).contextMenu {
                        Button(ToolWords.editColour, systemImage: "paintpalette") { picking = Picking(place: place) }
                        Button(ToolWords.remove, systemImage: "trash", role: .destructive) { withAnimation(Motion.move) { tools.forgetColour(at: place) } }
                    }
                } else if place == own.count {
                    Button { picking = Picking() } label: { PlusMark() }
                        .buttonStyle(PressStyle(isKey: true))
                        .accessibilityLabel(ToolWords.newColour)
                } else {
                    Circle().strokeBorder(Color.divide, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .frame(width: Size.swatch, height: Size.swatch)
                        .frame(width: Size.control, height: Size.control)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private func key(_ colour: [CGFloat]) -> some View {
        let now = tools.shown(tools.style.ink(of: tools.tool)).prefix(3)
        let chosen = zip(now, tools.shown(colour)).allSatisfy { abs($0 - $1) < 0.002 }
        return Button { tools.setColour(colour) } label: { Swatch(colour: Color(ink: tools.shown(Array(colour.prefix(3)))), chosen: chosen) }
            .buttonStyle(PressStyle(isKey: true))
            .accessibilityLabel(Words.colour(colour))
            .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
