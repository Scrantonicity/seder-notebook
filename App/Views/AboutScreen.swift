import SwiftUI

/// What the app is: its version, where what the student writes is kept, what it runs on, and the
/// licence of the letters it is set in.
struct AboutScreen: View {
    @Environment(NotebookStore.self) private var store
    @Environment(SederDesk.self) private var seder: SederDesk?
    @State private var room: Int?
    @State private var triesSite = Launch.sample == "course-site"
    @AppStorage(Troubles.sendsKey) private var sends = true

    /// What is kept, and what goes out of the iPad. Only a build with the platform's address can
    /// connect (`connects`), so only there it is told what connecting sends.
    static func privacy(connects: Bool) -> String {
        let kept = "המחברות, ההקלטות והתמלול נשמרים באייפד. עותק שלהם נשמר רק בחשבון ה־iCloud שלך, או בתיקייה שבחרת לגיבוי. אין לנו גישה אליהם."
        let hours = "אם חיברת קישור למערכת השעות, היא נקראת ישר מהאתר שלה, ושום דבר עליך לא נשלח אליו."
        guard connects else { return "\(kept) \(hours)" }
        return """
            \(kept) אם חיברת את Seder, נשלחים אליו פרטי ההתחברות ושם האייפד, וממנו מגיעים הקורסים, השיעורים, המועדים והקבצים. \
            מה שכתבת נשלח לאתר רק כשבחרת להחזיר אליו שאלה: תמונה של כל דף שלה. ההקלטות ושמות המחברות לא נשלחים אף פעם. \(hours)
            """
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("גרסה", value: Troubles.version).accessibilityIdentifier("about.version")
                    .contentShape(Rectangle())
                    .onTapGesture(count: 5) { triesSite = seder != nil } // a trial, only in the team's build
                LabeledContent("פועלת על", value: "אייפד עם iPadOS 17 ומעלה")
            }
            Section("המידע שלך") {
                Text(Self.privacy(connects: seder != nil))
            }
            Section {
                Toggle("שליחת תקלות לצוות Seder", isOn: $sends).accessibilityIdentifier("about.sends")
            } footer: {
                Text("כשמשהו משתבש נשלחים אלינו סוג התקלה, מספר השגיאה, המקום בקוד שבו האפליקציה נעצרה או נתקעה ולכמה זמן, הגרסה של האפליקציה ושל iPadOS ודגם האייפד. בלי שמות, בלי תוכן ובלי שום פרט שמזהה אותך.")
            }
            Section {
                let details = Self.details(store, room: room)
                ForEach(details, id: \.0) { LabeledContent($0.0, value: $0.1) }
                ShareLink(item: details.map { "\($0.0): \($0.1)" }.joined(separator: "\n")) { Text("שיתוף הפרטים") }
                    .accessibilityIdentifier("about.share")
            } header: {
                Text("פרטים טכניים")
            } footer: {
                Text("עוזרים להבין תקלה. אין בהם שמות של מחברות ולא שום דבר ממה שכתוב בהן.")
            }
            if let licence = Self.licence {
                Section("רישיונות") {
                    NavigationLink("הגופן Assistant") {
                        ScrollView {
                            Text(licence).font(.app(.note)).textSelection(.enabled).padding(Space.s5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .environment(\.layoutDirection, .leftToRight) // the licence is in English
                        .navigationTitle("הגופן Assistant")
                        .navigationBarTitleDisplayMode(.inline)
                    }
                    // The name its licence asks for.
                    Text("האייקונים: Solar, של 480 Design, ברישיון CC BY 4.0")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("על האפליקציה")
        .navigationBarTitleDisplayMode(.inline)
        .task { room = await Storage.room(at: store.directory) }
        .fullScreenCover(isPresented: $triesSite) { CourseSiteScreen() }
    }

    /// What helps to understand a fault, with no name and nothing of what is written.
    static func details(_ store: NotebookStore, room: Int?) -> [(String, String)] {
        [("גרסת האפליקציה", Troubles.version), ("iPadOS", UIDevice.current.systemVersion), ("דגם", Self.model),
         ("פנוי באייפד", room.map(Words.weight) ?? "לא ידוע"),
         ("מחברות", "\(store.liveNotebooks.count)"), ("דפים", "\(store.liveNotebooks.reduce(0) { $0 + $1.livePages.count })")]
    }

    /// "iPad14,3"
    static var model: String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    private static let licence = Bundle.main.url(forResource: "OFL", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
}
