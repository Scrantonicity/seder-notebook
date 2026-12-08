import SwiftUI

/// Over the library at the first launch: two sentences, a way into the notebook to try the
/// pen in, and a way to put the card away. It asks for nothing and is shown once.
struct WelcomeCard: View {
    let open: () -> Void
    let later: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("המחברת מוכנה")
                .font(.app(.heading, .medium))
                .foregroundStyle(Color.text)
                .accessibilityAddTraits(.isHeader)
            Text("כותבים בעט, וכל קו נשמר באייפד מיד. אפשר להתחיל בדף לדוגמה ולמחוק אותו אחר כך.")
                .font(.app(.label))
                .foregroundStyle(Color.text2)
                .lineSpacing(5)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            // Side by side, or one under the other in a window too narrow for both.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s2) { keys }
                VStack(alignment: .leading, spacing: Space.s1) { keys }
            }
            .padding(.top, Space.s2)
        }
        .padding(.horizontal, Space.s6)
        .padding(.top, Space.s6)
        .padding(.bottom, Space.s4)
        .frame(maxWidth: 420, alignment: .leading)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.surface))
        .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
        .modifier(Lifted())
        .padding(Space.s6)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var keys: some View {
        Button(action: open) { Label("לנסות בדף לדוגמה", systemImage: "pencil.tip").lineLimit(1) }
            .labelStyle(.titleAndIcon)
            .buttonStyle(KeyStyle(filled: true))
            .accessibilityIdentifier("welcome.open")
        Button(action: later) {
            Text("אחר כך")
                .lineLimit(1)
                .modifier(LinkLook())
        }
        .accessibilityIdentifier("welcome.later")
    }
}

/// The word on the notebook the app made for trying things out, wherever its name is shown.
struct SampleTag: View {
    var body: some View {
        Text("לדוגמה")
            .font(.app(.small, .medium))
            .foregroundStyle(Color.text2)
            .padding(.horizontal, Space.s2)
            .frame(minHeight: Space.s5)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.small))
            .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Color.edge) }
    }
}
