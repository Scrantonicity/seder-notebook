import SwiftUI
import UIKit

/// The connection to the learning platform: what comes from it, who is connected and since when it
/// is so, and the way out. For whoever has an account of the notebook alone, that account instead.
/// Only in a build that was given an address (`SederDesk.ofThisBuild`).
struct SederScreen: View {
    static let title = "Seder"
    let desk: SederDesk
    @Environment(\.openURL) private var openURL
    @State private var sheet = SignInSheet()
    private enum Work { case connecting, deleting }
    @State private var busy: Work?
    @State private var trouble: String?
    /// What became of signing out or of deleting. It stays until the screen is left.
    @State private var told: String?
    @State private var isLeaving = false
    @State private var isDeleting = false
    /// The platform has a way to delete its account from here.
    @State private var canDelete = false

    private var connection: SederConnection { desk.connection }
    private var notebook: NotebookAccount { desk.connection.notebook }

    /// The row that leads here: who is signed in with an account of the notebook, and the platform otherwise.
    static func row(_ desk: SederDesk) -> SettingRow {
        let notebook = desk.connection.notebook
        return switch notebook.state {
        case .none: SettingRow(icon: "link", title: title, value: brief(desk.connection.state))
        case .signedIn: SettingRow(icon: "person.crop.circle", title: Words.account, value: notebook.me?.name ?? notebook.me?.address ?? "מחובר")
        case .needsSignIn: SettingRow(icon: "person.crop.circle", title: Words.account, value: Words.signInAgain)
        }
    }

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
            if let told { Section { Text(told).accessibilityIdentifier("account.told") } }
            if notebook.state == .none { platform } else { account }
        }
        .formStyle(.grouped)
        .navigationTitle(notebook.state == .none ? Self.title : Words.account)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: connection.state) {
            guard !Launch.isPlatform else { return canDelete = Launch.sample?.hasPrefix("platform-delete") == true }
            guard connection.state != .signedOut else { return canDelete = false }
            canDelete = await connection.canDelete()
        }
        .task {
            guard let sample = Launch.sample, ["platform-account-leaving", "platform-account-deleting", "platform-delete-asking"].contains(sample) else { return }
            try? await Task.sleep(for: .seconds(2)) // a question asked while the screen is still coming in is not shown
            if sample == "platform-account-leaving" { isLeaving = true } else { isDeleting = true }
        }
    }

    @ViewBuilder private var platform: some View {
        if let day = desk.erasedOn { Section { Text(Words.erased(on: day)).accessibilityIdentifier("seder.erased") } }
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

    // MARK: An account of the notebook alone

    @ViewBuilder private var account: some View {
        let isHere = notebook.state == .signedIn
        Section {
            if let name = notebook.me?.name { LabeledContent("השם", value: name) }
            if let address = notebook.me?.address { LabeledContent("המייל") { Text(address).lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.4) } } // on two lines it gets a hyphen that is not in it
            if isHere, notebook.me?.name == nil, notebook.me?.address == nil { Text("מחובר") }
            if !isHere { signIn("להיכנס שוב") }
        } header: { if !isHere { Text(Words.signInAgain) } } footer: { Text(isHere ? "המחברות נשמרות באייפד. החשבון לא שומר עותק שלהן." : Words.notebooksStay) }
        if isHere, notebook.isSederReady {
            Section { signIn("להיכנס ל-Seder") } header: { Text("יש לך גם חשבון ב-Seder") } footer: { Text("אחרי כניסה נוספת הקורסים יגיעו לכאן.") }
        }
        Section {
            Button("יציאה") { isLeaving = true }
                .accessibilityIdentifier("account.signOut")
                .alert("לצאת מהחשבון?", isPresented: $isLeaving) {
                    Button("יציאה", role: .destructive) { signOut() }
                    Button("ביטול", role: .cancel) {}
                } message: { Text("\(Words.notebooksStay) אפשר להיכנס שוב בכל זמן.") }
            if isHere {
                deleting("למחוק את החשבון?", "החשבון יימחק מיד, ואי אפשר לבטל את זה. \(Words.notebooksStay)") {
                    try await notebook.delete()
                    return "החשבון נמחק. המחברות נשארו באייפד."
                }
            }
        }
    }

    private func signOut() {
        tell("יצאת מהחשבון. המחברות נשארו באייפד.")
        Task { await notebook.signOut() }
    }

    /// `act` says what became of it.
    private func deleting(_ question: String, _ what: String, _ act: @escaping () async throws -> String?) -> some View {
        Button(role: .destructive) { isDeleting = true } label: {
            HStack {
                Text("מחיקת החשבון")
                Spacer(minLength: Space.s3)
                if busy == .deleting { ProgressView().accessibilityLabel("מוחקים") }
            }
            .contentShape(Rectangle())
        }
        .disabled(busy != nil)
        .accessibilityIdentifier("account.delete")
        .alert(question, isPresented: $isDeleting) {
            Button("מחיקה", role: .destructive) {
                (busy, trouble, told) = (.deleting, nil, nil)
                Task {
                    do {
                        if let done = try await act() { tell(done) }
                    } catch is CancellationError { // chosen on the platform's page, or the page was closed
                    } catch { tell(Words.deleting(error)) }
                    busy = nil
                }
            }
            Button("ביטול", role: .cancel) {}
        } message: { Text(what) }
    }

    private func tell(_ what: String) {
        told = what
        AccessibilityNotification.Announcement(what).post()
    }

    @ViewBuilder private func signIn(_ title: String) -> some View {
        Button { connect() } label: {
            HStack {
                Text(title)
                Spacer(minLength: Space.s3)
                if busy == .connecting { ProgressView().accessibilityLabel("מתחברים") }
            }
            .contentShape(Rectangle())
        }
        .disabled(busy != nil)
        .accessibilityIdentifier("seder.connect")
        if let trouble { Text(trouble).foregroundStyle(Color.caution) }
    }

    private var leaving: some View {
        Section {
            Button("לנתק") { Task { await desk.disconnect() } }
                .accessibilityIdentifier("seder.disconnect")
            if canDelete {
                deleting("למחוק את החשבון ב-Seder?", Words.deletesSeder) {
                    try await desk.deleteAccount { [sheet] in try await sheet.open($0) }
                    return desk.erasedOn == nil ? "החשבון שנמחק הוא לא החשבון שמחובר כאן. החיבור באייפד ממשיך." : nil
                }
            }
        } footer: { Text("המחברות שלך נשארות באייפד.") }
    }

    private func connect() {
        (busy, trouble, told) = (.connecting, nil, nil)
        Task {
            do {
                try await desk.connect(device: UIDevice.current.name) { [sheet] in try await sheet.open($0) }
            } catch is CancellationError { // chosen on the platform's page, or the page was closed
            } catch is SederConnection.NothingToConnect { // said on that page
            } catch { trouble = Words.connecting(error) }
            busy = nil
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
    static let account = "החשבון"
    static let signInAgain = "צריך להיכנס שוב"
    static let notebooksStay = "המחברות נשארות באייפד."
    static let deletesSeder = "ההמשך באתר של Seder, עם קוד שיישלח במייל. אחרי האישור החשבון ייסגר מיד, ויימחק אחרי שבעה ימים. \(notebooksStay)"

    static func erased(on day: Day) -> String {
        "החשבון ב-Seder יימחק ב-\(day.title). כדי לבטל צריך להיכנס שוב עד אז. המחברות נשארו באייפד."
    }

    /// Why an account was not deleted, and what to do.
    static func deleting(_ error: any Error) -> String {
        switch error as? PenError {
        case .offline: "מחיקת החשבון צריכה רשת. אפשר לנסות שוב כשתהיה."
        case .signedOut: "החשבון לא נמחק. כדי למחוק צריך להיכנס שוב."
        case .tooOften: connecting(error)
        default: "המחיקה לא הושלמה. אפשר לנסות שוב."
        }
    }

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
