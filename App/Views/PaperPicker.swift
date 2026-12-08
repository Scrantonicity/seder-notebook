import SwiftUI

/// Paper by its look, then its colour. A choice takes effect at once.
struct PaperPicker: View {
    @Binding var paper: Paper
    @Binding var color: PaperColor
    /// The samples are a few small drawings; each is made once.
    private static var samples: [String: UIImage] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // As wide as drawn where four fit; the five there are share the row.
            HStack(alignment: .top, spacing: 8) {
                ForEach(Paper.allCases) { tile($0) }
            }
            .padding(.horizontal, -5)
            VStack(alignment: .leading, spacing: 5) {
                Text("צבע הנייר: \(color.title)")
                    .font(.app(14, .medium))
                    .foregroundStyle(Color.text2)
                HStack(spacing: 2) {
                    ForEach(PaperColor.allCases) { dot($0) }
                }
                .padding(.horizontal, -5)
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
            VStack(spacing: 5) {
                Image(uiImage: sample(option))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color(UIColor.pageEdge)) }
                    // The frame of the chosen paper stands clear of it, so it shows on any colour.
                    .padding(5)
                    .overlay { if chosen { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.keyFill, lineWidth: 2) } }
                Text(option.title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .marked(chosen, size: 14.5)
                    .foregroundStyle(chosen ? Color.text : Color.text2)
            }
            .frame(maxWidth: 95)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("paper.\(option.rawValue)")
    }

    private func dot(_ option: PaperColor) -> some View {
        let chosen = color == option
        return Button { color = option } label: {
            Circle()
                .fill(Color(option.fill))
                .overlay { Circle().strokeBorder(Color.edge) }
                .frame(width: 44, height: 44)
                .padding(5)
                .overlay { if chosen { Circle().strokeBorder(Color.keyFill, lineWidth: 2) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("paperColor.\(option.rawValue)")
    }
}
