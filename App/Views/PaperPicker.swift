import SwiftUI

/// Paper by its look, then its colour. A choice takes effect at once.
struct PaperPicker: View {
    @Binding var paper: Paper
    @Binding var color: PaperColor
    /// The samples are a few small drawings; each is made once.
    private static var samples: [String: UIImage] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(Paper.allCases) { tile($0) }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("צבע הנייר: \(color.title)")
                    .font(.subheadline.weight(.medium))
                HStack(spacing: 6) {
                    ForEach(PaperColor.allCases) { dot($0) }
                }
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
            VStack(spacing: 10) {
                Image(uiImage: sample(option))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.13)) }
                    // The frame of the chosen paper stands clear of it, so it shows on any colour.
                    .padding(4)
                    .overlay { if chosen { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary, lineWidth: 2.5) } }
                Text(option.title)
                    .font(.subheadline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .marked(chosen)
            }
            .frame(maxWidth: .infinity)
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
                .overlay { Circle().strokeBorder(Color.primary.opacity(0.15)) }
                .frame(width: 38, height: 38)
                .padding(5)
                .overlay { if chosen { Circle().strokeBorder(Color.primary, lineWidth: 2) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("paperColor.\(option.rawValue)")
    }
}
