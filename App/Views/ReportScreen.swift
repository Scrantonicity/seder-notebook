import SwiftUI

/// A word to the team about something that went wrong or could be better. The student writes it, sees
/// all that goes along, and sends it by mail: nothing leaves the iPad by itself.
struct ReportScreen: View {
    static let title = "דיווח על בעיה או רעיון"

    @Environment(NotebookStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var words = ""
    @State private var attaches = true
    @State private var room: Int?
    @State private var after: After?

    private enum After { case opened, noMail }

    private var details: [(String, String)] { AboutScreen.details(store, room: room) }
    private var report: String { Troubles.shared.report(words, details: attaches ? details : nil) }

    var body: some View {
        Form {
            Section {
                TextField("מה קרה, או מה חסר לך?", text: $words, axis: .vertical)
                    .lineLimit(5...12)
                    .accessibilityIdentifier("report.words")
            }
            Section {
                Toggle("לצרף פרטים טכניים", isOn: $attaches).accessibilityIdentifier("report.attaches")
                if attaches {
                    DisclosureGroup("מה מצורף") {
                        ForEach(details, id: \.0) { LabeledContent($0.0, value: $0.1) }
                        ForEach(Array(Troubles.shared.lines.suffix(30).enumerated()), id: \.offset) { _, line in
                            Text(line.text).font(.app(.small)).environment(\.layoutDirection, .leftToRight)
                        }
                    }
                }
            } footer: {
                Text("עוזרים להבין תקלה. אין בהם שמות של מחברות ולא שום דבר ממה שכתוב בהן.")
            }
            Section {
                Button("פתיחת מייל לשליחה") {
                    guard let mail = Troubles.mail(report) else { return after = .noMail }
                    openURL(mail) { after = $0 ? .opened : .noMail }
                }
                .disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("report.send")
                if after == .noMail {
                    ShareLink(item: report) { Text("שיתוף הדיווח בדרך אחרת") }.accessibilityIdentifier("report.share")
                }
            } footer: {
                switch after {
                case .opened: Text("הדיווח נשלח רק אחרי שלוחצים על שליחה במייל שנפתח.")
                case .noMail: Text("אין באייפד הזה מייל מוכן לשליחה. אפשר לשתף את הדיווח ולשלוח אותו אל collaborate@seder.study.")
                case nil: EmptyView()
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Self.title)
        .navigationBarTitleDisplayMode(.inline)
        .task { room = await Storage.room(at: store.directory) }
    }
}

/// Over the notebooks, after a run in which the app stopped in the middle: the way to tell of it. Once
/// for each time it happened.
struct CrashLine: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @AppStorage("told.crash.at") private var toldAt = 0.0
    @State private var open = false

    static func isDue(_ crash: Date?, toldAt: Double) -> Bool { crash.map { $0.timeIntervalSince1970 > toldAt } ?? false }

    var body: some View {
        if Self.isDue(Troubles.shared.lastCrash, toldAt: toldAt) || open || Launch.sample == "crashed" {
            OfferLine(text: "האפליקציה נסגרה פתאום בפעם הקודמת.", way: "לספר לנו", key: "library.crashed") { open = true } close: { put() }
                .sheet(isPresented: $open, onDismiss: put) {
                    NavigationStack { ReportScreen() }.presented(with: store, thumbnails)
                }
        }
    }

    private func put() { toldAt = Troubles.shared.lastCrash?.timeIntervalSince1970 ?? toldAt }
}
