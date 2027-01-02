import SwiftUI

/// The way to an account, for whoever learns for a degree and has none: a strip on the last screen
/// of the opening, and one line on the first screen once three notebooks were written in. Whichever
/// was answered, it is not offered again.
extension SederDesk {
    /// On the platform's own page, in the sheet of signing in. What is done there stays there.
    func showSignUp(in sheet: SignInSheet) {
        Launch.toolDefaults.set(true, forKey: OpeningAnswers.wasOffered)
        let page = connection.address.appending(path: Self.signUp.page)
        Task {
            if let browser = Launch.browser { _ = try? await browser(page) } else { _ = try? await sheet.open(page) }
        }
    }
}

/// The line on the first screen, or what stands there while it is not due: one thing is offered at a time.
struct SignUpOffer<Instead: View>: View {
    @Environment(NotebookStore.self) private var store
    @Environment(CopyDesk.self) private var copies: CopyDesk?
    let desk: SederDesk?
    @ViewBuilder let instead: Instead
    @AppStorage(OpeningAnswers.wasOffered, store: Launch.toolDefaults) private var offered = false
    @AppStorage(BackupLine.key) private var backupTold = false
    @AppStorage(BackupLine.dateKey) private var backupToldAt = 0.0
    @State private var sheet = SignInSheet()

    var body: some View {
        if let desk, !offered, !desk.connection.notebook.isSederReady, !BackupLine.stands(copies, store, told: backupTold, at: backupToldAt), SederDesk.offersSignUp(store, state: desk.connection.state, settings: Launch.toolDefaults) {
            OfferLine(text: "ללמוד גם עם Seder? הקורסים, השיעורים והמצגות יגיעו לכאן לבד.", way: SederDesk.signUp.way, key: "library.signUp", later: "אחר כך") {
                desk.showSignUp(in: sheet)
            } close: { offered = true }
        } else { instead }
    }
}

/// The strip at the end of the opening.
struct SignUpStrip: View {
    let fit: OpeningFit
    let act: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s5) {
                words.fixedSize()
                Spacer(minLength: 0)
                way.fixedSize()
            }
            VStack(alignment: .leading, spacing: Space.s1) { words; way }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, fit.at(32))
        .padding(.vertical, Space.s3)
        .frame(minHeight: fit.at(96))
        .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.surface, style: .continuous))
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("ללמוד גם עם Seder?").font(fit.type(.name, .bold)).foregroundStyle(Color.text)
            Text("הקורסים, השיעורים והמצגות יגיעו לכאן לבד.").font(fit.type(.note)).foregroundStyle(Color.text2)
        }
        .multilineTextAlignment(.leading)
        .openingWords()
        .accessibilityElement(children: .combine)
    }

    private var way: some View {
        Button(action: act) { Text(SederDesk.signUp.way).modifier(OpeningLink(fit: fit)) }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("opening.signUp")
    }
}
