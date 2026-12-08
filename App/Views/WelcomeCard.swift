import SwiftUI

/// Over the library at the first launch: two sentences, a way into the notebook to try the
/// pen in, and a way to put the card away. It asks for nothing and is shown once.
struct WelcomeCard: View {
    let open: () -> Void
    let later: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("המחברת מוכנה")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            Text("כותבים בעט, וכל קו נשמר באייפד מיד. אפשר להתחיל בדף לדוגמה ולמחוק אותו אחר כך.")
                .foregroundStyle(.secondary)
                .lineSpacing(4)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            // Side by side, or one under the other in a window too narrow for both.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 4) { keys }
                VStack(alignment: .leading, spacing: 4) { keys }
            }
            .padding(.top, 10)
        }
        .padding(24)
        .frame(maxWidth: 420, alignment: .leading)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.15)) }
        .shadow(color: .black.opacity(0.14), radius: 24, y: 12)
        .padding(24)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var keys: some View {
        Button(action: open) { Label("לנסות בדף לדוגמה", systemImage: "pencil.tip").lineLimit(1) }
            .buttonStyle(KeyStyle(filled: true))
            .accessibilityIdentifier("welcome.open")
        Button(action: later) {
            Text("אחר כך")
                .font(.body.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .modifier(TapTarget())
        }
        .accessibilityIdentifier("welcome.later")
    }
}

/// The word on the notebook the app made for trying things out, wherever its name is shown.
struct SampleTag: View {
    var size: CGFloat = 12.5

    var body: some View {
        Text("לדוגמה")
            .font(.app(size, .medium))
            .foregroundStyle(Color.text2)
            .padding(.horizontal, 7)
            .frame(minHeight: size + 9.5)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 3))
            .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(Color.edge) }
    }
}
