import LocalAuthentication
import SwiftUI

/// The iPad's own ways to know who holds it.
enum Holder {
    /// "Face ID" or "Touch ID", where the iPad has one and it is set up. Nil: there is none.
    static var face: String? {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
        return context.biometryType == .faceID ? "Face ID" : "Touch ID"
    }

    static func byFace() async -> Bool {
        let context = LAContext()
        context.localizedFallbackTitle = "" // the password is asked for on the screen under it
        return (try? await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: "פתיחת מחברת נעולה")) ?? false
    }

    /// The passcode that opens the iPad itself. Nil: the iPad has none.
    static func byPasscode() async -> Bool? {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return nil }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "קביעת סיסמה חדשה למחברות")) ?? false
    }
}

/// Asks for the password: in place of a locked notebook, and before something is done to one.
struct LockScreen: View {
    @Environment(NotebookStore.self) private var store
    let title: String
    let cancel: () -> Void
    /// Called when the password was right, or the iPad knew who holds it.
    let open: () -> Void
    @State private var password = ""
    @State private var wrong = false
    @State private var resetting = false
    /// Why the password could not be replaced.
    @State private var said: String?
    @FocusState private var typing: Bool

    private var locks: Locks { store.locks }
    private var face: String? { locks.kept?.face == true ? Holder.face : nil }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "") {
                RoundKey("סגירה", "xmark", action: cancel).accessibilityIdentifier("lock.close")
            } trailing: { EmptyView() }
            ScrollView {
                VStack(spacing: Space.s5) {
                    Image(icon: "lock").font(.largeTitle).foregroundStyle(Color.text2).accessibilityHidden(true)
                    Text(title).font(.appTitle(.title)).foregroundStyle(Color.text).multilineTextAlignment(.center)
                    if locks.isUnopened {
                        Text("רשימת הנעילות לא נפתחה כרגע. היא לא נמחקה, והאפליקציה מנסה שוב.\nאפשר גם לקבוע סיסמה חדשה עם הקוד של האייפד. אז כל המחברות ייפתחו, וצריך לנעול אותן שוב.")
                            .foregroundStyle(Color.caution).multilineTextAlignment(.center)
                            .accessibilityIdentifier("lock.unopened")
                    } else {
                        // The seconds until another try, when there were many wrong ones. With none to count there is
                        // nothing to draw again.
                        TimelineView(.animation(minimumInterval: 1, paused: locks.wait == nil)) { _ in
                            let wait = locks.wait
                            VStack(spacing: Space.s4) {
                                SecureField("סיסמה", text: $password)
                                    .textContentType(.password)
                                    .focused($typing)
                                    .submitLabel(.go)
                                    .onSubmit(check)
                                    .outlined(isTyping: typing)
                                    .onTapGesture { typing = true }
                                    .accessibilityIdentifier("lock.password")
                                if let wait {
                                    Text("אפשר לנסות שוב בעוד \(Words.wait(wait))").foregroundStyle(Color.caution).monospacedDigit()
                                } else if wrong {
                                    Text("הסיסמה לא נכונה.").foregroundStyle(Color.caution).accessibilityIdentifier("lock.wrong")
                                }
                                if wrong, let hint = locks.kept?.hint { Text("רמז: \(hint)").foregroundStyle(Color.text2) }
                                Button("פתיחה", action: check)
                                    .buttonStyle(KeyStyle(filled: true, wide: true))
                                    .disabled(password.isEmpty || wait != nil)
                                    .accessibilityIdentifier("lock.open")
                            }
                        }
                    }
                    if let face {
                        Button("פתיחה עם \(face)") { Task { await askFace() } }.buttonStyle(KeyStyle(wide: true))
                    }
                    Button { Task { await forgot() } } label: { Text(locks.isUnopened ? "קביעת סיסמה חדשה" : "שכחתי את הסיסמה").modifier(LinkLook()) }
                        .accessibilityIdentifier("lock.forgot")
                    if let said { Text(said).foregroundStyle(Color.text2).multilineTextAlignment(.center) }
                }
                .font(.app(.body))
                .frame(maxWidth: 360)
                .padding(Space.s6)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.box)
        .task {
            // Face ID asks by itself, once; a picture of this screen does not.
            if face != nil, Launch.isOrdinary { await askFace() } else { typing = true }
        }
        .sheet(isPresented: $resetting) { PasswordSheet { open() } }
    }

    private func check() {
        guard !password.isEmpty else { return }
        if locks.check(password) { open() } else { wrong = true }
        password = ""
    }

    private func askFace() async {
        if await Holder.byFace() { open() } else { typing = true }
    }

    private func forgot() async {
        switch await Holder.byPasscode() {
        case true?: resetting = true
        case false?: break
        case nil: said = "כדי לקבוע סיסמה חדשה צריך שלאייפד עצמו יהיה קוד. קובעים אותו בהגדרות האייפד וחוזרים לכאן. המחברת עצמה לא נפגעת."
        }
    }
}

/// The password for locked notebooks: the first one, or another in its place.
struct PasswordSheet: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let done: () -> Void
    @State private var password = ""
    @State private var again = ""
    @State private var hint = ""
    @State private var face = true
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "סיסמה למחברות") {
                RoundKey("ביטול", "xmark", raised: true) { dismiss() }
            } trailing: {
                RoundKey("שמירה", "checkmark", filled: true, action: save)
                    .disabled(password.isEmpty || password != again)
                    .accessibilityIdentifier("password.save")
            }
            Form {
                Section {
                    SecureField("סיסמה", text: $password).textContentType(.newPassword).accessibilityIdentifier("password.first")
                    SecureField("שוב אותה סיסמה", text: $again).textContentType(.newPassword).accessibilityIdentifier("password.again")
                    TextField("רמז, לא חובה", text: $hint).accessibilityIdentifier("password.hint")
                    if let name = Holder.face { Toggle("פתיחה גם עם \(name)", isOn: $face) }
                } footer: {
                    if !again.isEmpty, password != again { Text("הסיסמאות לא זהות.").foregroundStyle(Color.caution) }
                }
                if let failure { Text(failure).foregroundStyle(Color.caution) }
                Section("מה הנעילה עושה") { Text(Words.whatALockDoes).font(.app(.label)).foregroundStyle(Color.text2) }
            }
            .formStyle(.grouped)
        }
        .frame(idealWidth: Size.smallSheet)
        .background(Color.ground)
        .onAppear { (hint, face) = (store.locks.kept?.hint ?? "", store.locks.kept?.face ?? true) }
        .fittedSheet(vertical: false)
    }

    private func save() {
        do {
            try store.locks.setPassword(password, hint: hint, face: face)
            dismiss()
            done()
        } catch {
            failure = "הסיסמה לא נשמרה: \(error.localizedDescription)"
        }
    }
}

/// A notebook behind its lock: the way in, and then the notebook. When the app leaves the screen
/// the notebook goes, with everything that is open over it.
struct LockGate<Content: View>: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    let notebook: UUID
    /// What giving up the password does, when it is not the way back to the library.
    var cancel: (() -> Void)?
    @ViewBuilder let content: () -> Content

    var body: some View {
        if store.isLocked(notebook) {
            LockScreen(title: "„\(store.notebook(notebook)?.title ?? "")” נעולה", cancel: cancel ?? { dismiss() }) {
                store.locks.open(store.closed(notebooks: [notebook]))
            }
            .toolbar(.hidden, for: .navigationBar)
        } else {
            content().overlay {
                // What the iPad shows of the app among the open ones says nothing of what is in it.
                if phase != .active, store.locks.hasPassword, let record = store.notebook(notebook), store.hasLock(record) {
                    Color.box.ignoresSafeArea().overlay { Image(icon: "lock").font(.largeTitle).foregroundStyle(Color.text3) }
                }
            }
        }
    }
}

/// Closes what was opened when the app leaves the screen. A notebook that records or plays goes
/// on, and closes when the app comes back and it no longer does.
struct ClosesLocks: ViewModifier {
    @Environment(\.scenePhase) private var phase
    let locks: Locks
    let desk: SoundDesk
    /// Of the app, whichever window comes back first.
    private static var away = false

    func body(content: Content) -> some View {
        content.onChange(of: phase) {
            // One window of several that goes leaves the others as they are.
            let left = phase == .background && !UIApplication.shared.connectedScenes.contains {
                $0.session.role == .windowApplication && [.foregroundActive, .foregroundInactive].contains($0.activationState)
            }
            guard left || phase == .active && Self.away else { return }
            Self.away = left
            guard locks.hasPassword else { return }
            let store = desk.shelf.store
            let busy = [desk.recorder.isOn ? desk.recorder.notebook : nil, desk.player.isPlaying ? desk.player.notebook : nil].compactMap(\.self)
            locks.closeAll(except: Set(busy + busy.flatMap { store.chain(to: store.notebook($0)?.subject).map(\.id) }))
        }
    }
}

/// Something that waits for the password: what to say, what to open, and what to do then.
struct UnlockAsk: Identifiable {
    let id = UUID()
    let title: String
    let locks: [UUID]
    let then: () -> Void

    /// Before locked notebooks go where nothing locks them. Here they stay locked.
    static func toLetOut(_ then: @escaping () -> Void) -> Self {
        Self(title: "מחברות נעולות יוצאות בלי נעילה", locks: [], then: then)
    }
}

/// Something to put a lock on.
enum LockTarget: Identifiable {
    case notebook(UUID), subject(UUID)
    var id: UUID { switch self { case .notebook(let id), .subject(let id): id } }
}

/// Asks for the password before something is done, over the library.
struct AsksToUnlock: ViewModifier {
    @Environment(NotebookStore.self) private var store
    @Binding var asked: UnlockAsk?
    /// Done once the question is gone, since it may open a sheet of its own.
    @State private var next: (() -> Void)?

    func body(content: Content) -> some View {
        content.sheet(item: $asked, onDismiss: { next?(); next = nil }) { ask in
            LockScreen(title: ask.title, cancel: { asked = nil }) {
                store.locks.open(ask.locks)
                (next, asked) = (ask.then, nil)
            }
            .environment(\.layoutDirection, .rightToLeft)
            .environment(\.locale, Locale(identifier: "he"))
        }
    }
}

/// The password in the settings: set, changed or removed, and what is behind it.
struct LockSettings: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// The password was given on this visit.
    @State private var known = false
    @State private var setting = false
    @State private var failure: String?

    private var locks: Locks { store.locks }

    var body: some View {
        Group {
            if locks.hasPassword, !known {
                LockScreen(title: "הסיסמה של המחברות", cancel: { dismiss() }) { known = true }
                    .toolbar(.hidden, for: .navigationBar)
            } else {
                Form {
                    if let kept = locks.kept {
                        Section {
                            Button("שינוי הסיסמה") { setting = true }
                            if let name = Holder.face {
                                Toggle("פתיחה גם עם \(name)", isOn: Binding(get: { kept.face }, set: { face in attempt { try locks.setFace(face) } }))
                            }
                            Button("ביטול הסיסמה ופתיחת הכול", role: .destructive) { attempt { try locks.remove() } }
                        }
                        Section("נעולות") {
                            let subjects = store.subjects.filter { kept.subjects.contains($0.id) }
                            let notebooks = store.notebooks.filter { kept.notebooks.contains($0.id) }
                            if subjects.isEmpty, notebooks.isEmpty { Text("אין. לחיצה ארוכה על מחברת או על נושא נועלת אותם.").foregroundStyle(Color.text2) }
                            ForEach(subjects) { Label($0.name, icon: "folder") }
                            ForEach(notebooks) { Label($0.title, icon: "book.closed") }
                        }
                    } else {
                        Section {
                            Button("קביעת סיסמה") { setting = true }.accessibilityIdentifier("locks.set")
                        } footer: {
                            Text("אחר כך לחיצה ארוכה על מחברת או על נושא נועלת אותם.")
                        }
                    }
                    if let failure { Text(failure).foregroundStyle(Color.caution) }
                    Section("מה הנעילה עושה") { Text(Words.whatALockDoes).font(.app(.label)).foregroundStyle(Color.text2) }
                }
                .formStyle(.grouped)
                .navigationTitle("נעילת מחברות")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .sheet(isPresented: $setting) { PasswordSheet { known = true } }
    }

    private func attempt(_ change: () throws -> Void) {
        do { (failure, _) = (nil, try change()) } catch { failure = "השינוי לא נשמר: \(error.localizedDescription)" }
    }
}

extension Words {
    /// What a password protects and what it does not, and what losing it means.
    static let whatALockDoes = """
    סיסמה אחת לכל מה שנעול, באייפד הזה בלבד. בלי הסיסמה לא רואים את הדפים, החיפוש לא מוצא מה כתוב בהם, וההקלטות לא מתנגנות. השם של המחברת נשאר גלוי. הכול ננעל שוב כשיוצאים מהאפליקציה.
    הנעילה מסתירה את המחברת במסך. הקבצים עצמם מוגנים רק בקוד של האייפד, כמו כל דבר בו.
    סיסמה שנשכחה לא מוחקת כלום: מי שיודע את הקוד של האייפד יכול לקבוע במקומה סיסמה חדשה.
    """

    /// "40 שניות", "3 דקות"
    static func wait(_ seconds: TimeInterval) -> String {
        seconds < 90 ? "\(Int(seconds.rounded(.up))) שניות" : "\(Int((seconds / 60).rounded(.up))) דקות"
    }
}
