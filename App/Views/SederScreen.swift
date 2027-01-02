import SwiftUI
import UIKit

/// The connection to the learning platform: what comes from it, who is connected and since when it
/// is so, and the way out. Only in a build that was given an address (`SederDesk.ofThisBuild`).
struct SederScreen: View {
    static let title = "Seder"
    let desk: SederDesk
    @Environment(\.openURL) private var openURL
    @State private var sheet = SignInSheet()
    @State private var isBusy = false
    @State private var trouble: String?

    private var connection: SederConnection { desk.connection }

    /// How it stands, on the row that leads here.
    static func brief(_ state: SederConnection.State) -> String {
        switch state {
        case .connected: "מחובר"
        case .needsSignIn: "צריך להתחבר שוב"
        case .signedOut, .closedByInstitution: "לא מחובר"
        }
    }

    var body: some View {
        Form {
            switch connection.state {
            case .signedOut:
                Section("מה יגיע מ-Seder") {
                    SettingRow(icon: "calendar", title: "שיעורים", text: "השיעורים של היום, עם הקובץ מוכן לכתיבה.")
                    SettingRow(icon: "clock", title: "מועדים", text: "הגשות ומבחנים, ליד המועדים שלך.")
                    SettingRow(icon: "doc.text", title: "קבצים של הקורסים", text: "כל קובץ נפתח כמחברת.")
                }
                Section { signIn("להתחבר ל-Seder") } footer: { Text(Words.unseen) }
            case .needsSignIn:
                Section { signIn("להתחבר שוב") } header: { Text("צריך להתחבר שוב") } footer: { Text("מה שכבר הגיע נשאר כאן. \(Words.unseen)") }
                leaving
            case .closedByInstitution:
                Section { Text("החיבור ל-Seder לא פתוח במוסד שלך. מה שכבר הגיע נשאר כאן.") }
                leaving
            case .connected:
                Section {
                    if let me = desk.kept.me {
                        LabeledContent("המוסד", value: me.institution.name)
                        LabeledContent("עודכן", value: Words.moment(desk.kept.asked))
                    } else {
                        Text("השיעורים והקבצים יגיעו כשתהיה רשת.")
                    }
                } footer: { Text(Words.unseen) }
                if connection.missingConsent != nil {
                    Section {
                        Button("לאישור באתר של Seder") { openURL(connection.address.appending(path: "privacy")) }
                            .accessibilityIdentifier("seder.consent")
                    } header: { Text("חסר אישור שלך") } footer: { Text("בלי האישור Seder לא יכול לשלוח לכאן את הקבצים.") }
                }
                leaving
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Self.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func signIn(_ title: String) -> some View {
        Button { connect() } label: {
            HStack {
                Text(title)
                Spacer(minLength: Space.s3)
                if isBusy { ProgressView().accessibilityLabel("מתחברים") }
            }
            .contentShape(Rectangle())
        }
        .disabled(isBusy)
        .accessibilityIdentifier("seder.connect")
        if let trouble { Text(trouble).foregroundStyle(Color.caution) }
    }

    private var leaving: some View {
        Section {
            Button("לנתק") { Task { await desk.disconnect() } }
                .accessibilityIdentifier("seder.disconnect")
        } footer: { Text("המחברות שלך נשארות באייפד.") }
    }

    private func connect() {
        (isBusy, trouble) = (true, nil)
        Task {
            do {
                try await desk.connect(device: UIDevice.current.name) { [sheet] in try await sheet.open($0) }
            } catch is CancellationError { // chosen on the platform's page, or the page was closed
            } catch is SederConnection.NothingToConnect { // said on that page
            } catch { trouble = Words.connecting(error) }
            isBusy = false
        }
    }
}

/// On the first screen, once the platform asks who this is again: what it sent stays, and gets old.
struct SederAgain: View {
    let desk: SederDesk
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @State private var open = false
    @State private var told = false

    var body: some View {
        VStack(spacing: 0) {
            if desk.connection.state == .needsSignIn, !told {
                OfferLine(text: "כדי להתעדכן מ-Seder צריך להתחבר שוב.", way: "להתחבר", key: "library.seder") { open = true } close: { told = true }
            }
        }
        .sheet(isPresented: $open) {
            VStack(spacing: 0) {
                SheetBar(title: SederScreen.title) {
                    RoundKey("סגירה", "xmark", raised: true) { open = false }
                } trailing: { EmptyView() }
                SederScreen(desk: desk)
            }
            .background(Color.ground)
            .frame(idealWidth: Space.steps(145), idealHeight: Space.steps(110))
            .fittedSheet()
            .presented(with: store, thumbnails)
        }
    }
}

extension Words {
    static let unseen = "\u{200F}Seder לא רואה מה שכותבים במחברת, חוץ מדפים שבחרת להחזיר לאתר." // the mark keeps a line that begins in Latin letters right to left

    /// Why connecting did not work, and what to do.
    static func connecting(_ error: any Error) -> String {
        switch error as? PenError {
        case .offline: "אין חיבור לרשת. אפשר לנסות שוב כשיהיה."
        case .tooOften(let wait) where wait > 60: "אפשר לנסות שוב בעוד \(Int((wait / 60).rounded(.up))) דקות."
        case .tooOften: "אפשר לנסות שוב בעוד דקה."
        default: "ההתחברות לא הושלמה. אפשר לנסות שוב."
        }
    }
}
