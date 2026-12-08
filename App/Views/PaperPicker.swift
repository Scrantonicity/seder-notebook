import SwiftUI

/// Paper by its look, then its colour. A choice takes effect at once.
struct PaperPicker: View {
    @Binding var paper: Paper
    @Binding var color: PaperColor
    /// The samples are a few small drawings; each is made once.
    private static var samples: [String: UIImage] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            // As wide as drawn where four fit; the five there are share the row.
            HStack(alignment: .top, spacing: Space.s2) {
                ForEach(Paper.allCases) { tile($0) }
            }
            .padding(.horizontal, -Space.s1)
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

    private func sample(_ paper: Paper) -> UIImage {
        let key = "\(paper.rawValue)-\(color.rawValue)"
        if let image = Self.samples[key] { return image }
        let image = PaperRenderer.sample(paper, color: color, width: 96)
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
