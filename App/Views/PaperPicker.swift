import SwiftUI

/// Paper by its look, the distance between its lines, then its colour. A choice takes effect at once.
struct PaperPicker: View {
    @Binding var paper: Paper
    @Binding var color: PaperColor
    @Binding var spacing: LineSpacing
    /// The samples are a few small drawings; each is made once.
    private static var samples: [String: UIImage] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            // As wide as drawn where four fit; the five there are share the row.
            HStack(alignment: .top, spacing: Space.s2) {
                ForEach(Paper.allCases) { tile($0) }
            }
            .padding(.horizontal, -Space.s1)
            // A page with no lines has nothing between them.
            VStack(alignment: .leading, spacing: Space.s1) {
                Text("מרווח בין השורות: \(spacing.title)")
                    .font(.app(.note, .medium))
                    .foregroundStyle(Color.text2)
                Slider(value: step, in: 0...Double(LineSpacing.allCases.count - 1), step: 1)
                    .frame(minHeight: Size.control)
                    .accessibilityLabel("מרווח בין השורות")
                    .accessibilityValue(spacing.title)
                    .accessibilityIdentifier("paper.spacing")
            }
            .disabled(paper == .blank)
            VStack(alignment: .leading, spacing: Space.s1) {
                Text("צבע הנייר: \(color.title)")
                    .font(.app(.note, .medium))
                    .foregroundStyle(Color.text2)
                HStack(spacing: Space.nudge) {
                    ForEach(PaperColor.allCases) { dot($0) }
                }
                .padding(.horizontal, -Space.s1)
            }
        }
    }

    /// The spacing by its place from close to far.
    private var step: Binding<Double> {
        Binding(get: { Double(LineSpacing.allCases.firstIndex(of: spacing) ?? 0) }, set: { value in
            let chosen = LineSpacing.allCases[Int(value.rounded())]
            if chosen != spacing { spacing = chosen }
        })
    }

    private func sample(_ paper: Paper) -> UIImage {
        let key = "\(paper.rawValue)-\(color.rawValue)-\(spacing.rawValue)"
        if let image = Self.samples[key] { return image }
        let image = PaperRenderer.sample(paper, color: color, spacing: spacing, width: 96)
        Self.samples[key] = image
        return image
    }

    private func tile(_ option: Paper) -> some View {
        let chosen = paper == option
        return Button { paper = option } label: {
            VStack(spacing: Space.s1) {
                Image(uiImage: sample(option))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.key))
                    .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color(UIColor.pageEdge)) }
                    // The frame of the chosen paper stands clear of it, so it shows on any colour.
                    .padding(Space.s1)
                    .overlay { if chosen { RoundedRectangle(cornerRadius: Radius.key + Space.s1).strokeBorder(Color.keyFill, lineWidth: Size.ring) } }
                Text(option.title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .font(.app(.label, chosen ? .medium : .regular))
                    .foregroundStyle(chosen ? Color.text : Color.text2)
            }
            .frame(maxWidth: Space.steps(24))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("paper.\(option.rawValue)")
    }

    private func dot(_ option: PaperColor) -> some View {
        let chosen = color == option
        return Button { color = option } label: {
            Circle()
                .fill(Color(option.fill))
                .overlay { Circle().strokeBorder(Color.edge) }
                .frame(width: Size.control, height: Size.control)
                .padding(Space.s1)
                .overlay { if chosen { Circle().strokeBorder(Color.keyFill, lineWidth: Size.ring) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("paperColor.\(option.rawValue)")
    }
}

/// The sheet of a new page, and which way it lies.
struct SheetPicker: View {
    @Binding var size: PaperSize
    @Binding var sideways: Bool

    var body: some View {
        HStack(spacing: Space.s2) {
            Text("גודל הדף").font(.app(.note, .medium)).foregroundStyle(Color.text2)
            Picker("גודל הדף", selection: $size) {
                ForEach(PaperSize.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .frame(minHeight: Size.control)
            .accessibilityIdentifier("paper.size")
            Spacer(minLength: 0)
            Picker("כיוון הדף", selection: $sideways) {
                Text("לאורך").tag(false)
                Text("לרוחב").tag(true)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .accessibilityIdentifier("paper.sideways")
        }
    }
}
