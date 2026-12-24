import SwiftUI

/// Over the library at the first launch: a sentence, a way into the notebook to try the
/// pen in, and a way to put the card away. It asks for nothing and is shown once.
struct WelcomeCard: View {
    let open: () -> Void
    let later: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack {
                Text("המחברת מוכנה")
                    .font(.appTitle(.heading))
                    .foregroundStyle(Color.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Space.s3)
                RoundKey("אחר כך", "xmark", action: later).accessibilityIdentifier("welcome.later")
            }
            Text("אפשר לנסות את העט בדף לדוגמה, ולמחוק אותו אחר כך.")
                .font(.app(.label))
                .foregroundStyle(Color.text2)
                .lineSpacing(5)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.s4) {
                Button(action: open) { Text("לדף לדוגמה").lineLimit(1) }
                    .buttonStyle(KeyStyle(filled: true))
                    .accessibilityIdentifier("welcome.open")
                RestoreLink()
            }
            .padding(.top, Space.s2)
        }
        .padding(Space.s5)
        .frame(maxWidth: 420, alignment: .leading)
        .modifier(FloatBox())
        .padding(Space.s6)
        .accessibilityElement(children: .contain)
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
            .background(Color.box, in: RoundedRectangle(cornerRadius: Radius.small))
            .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Color.edge) }
    }
}
