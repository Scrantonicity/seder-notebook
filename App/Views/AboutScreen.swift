import SwiftUI

/// What the app is: its version, where what the student writes is kept, what it runs on, and the
/// licence of the letters it is set in.
struct AboutScreen: View {
    @Environment(NotebookStore.self) private var store
    @State private var room: Int?

    var body: some View {
        Form {
            Section {
                LabeledContent("גרסה", value: Self.version).accessibilityIdentifier("about.version")
                LabeledContent("פועלת על", value: "iPad עם iPadOS 17 ומעלה")
            }
            Section("המידע שלך") {
                Text("המחברות, ההקלטות והתמלול נשמרים באייפד הזה בלבד. האפליקציה לא אוספת מידע ולא שולחת אותו לאף אחד. משהו יוצא מהאייפד רק כשמייצאים, משתפים או בוחרים תיקייה לגיבוי. אם חיברת קישור למערכת השעות, היא נקראת ישר מהאתר שלה, ושום דבר עליך לא נשלח אליו.")
            }
            Section {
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
    }

    /// "0.4.0 (128)"
    static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] as? String ?? "") (\(info["CFBundleVersion"] as? String ?? ""))"
    }

    private var details: [(String, String)] {
        [("גרסת האפליקציה", Self.version), ("iPadOS", UIDevice.current.systemVersion), ("דגם", Self.model),
         ("פנוי באייפד", room.map(Words.weight) ?? "לא ידוע"),
         ("מחברות", "\(store.liveNotebooks.count)"), ("דפים", "\(store.liveNotebooks.reduce(0) { $0 + $1.livePages.count })")]
    }

    /// "iPad14,3"
    private static var model: String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    private static let licence = Bundle.main.url(forResource: "OFL", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
}
