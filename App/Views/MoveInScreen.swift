import SwiftUI

/// For who comes with notebooks from another app: how they come out of it, where to put them, and
/// the key that brings them in. What does not come along is said before, and not found out after.
struct MoveInScreen: View {
    static let title = "מעבר מאפליקציה אחרת"

    let pick: () -> Void

    /// Said here and on the card of an empty library, in the same words.
    static let steps = [
        (title: "מייצאים", text: "באפליקציה השנייה בוחרים את המחברות ומייצאים כ־PDF."),
        (title: "שומרים בתיקייה", text: "תיקייה לכל קורס תהפוך כאן לנושא."),
        (title: "בוחרים אותה כאן", text: "כל קובץ נכנס כמחברת בשם שלו."),
    ]

    var body: some View {
        Form {
            Section {
                ForEach(Array(Self.steps.enumerated()), id: \.offset) { at, step in
                    HStack(alignment: .firstTextBaseline, spacing: Space.s4) {
                        Text("\(at + 1)")
                            .font(.app(.heading, .medium))
                            .foregroundStyle(Color.text2)
                            .frame(width: Size.iconColumn)
                        VStack(alignment: .leading, spacing: Space.s1) {
                            Text(step.title).font(.app(.body, .medium)).foregroundStyle(Color.text)
                            Text(step.text).font(.app(.note)).lineSpacing(2).foregroundStyle(Color.text2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, Space.s1)
                    .accessibilityElement(children: .combine)
                }
                Button(action: pick) { Text("בחירת תיקייה או קבצים") }
                    .buttonStyle(KeyStyle(filled: true, wide: true))
                    .padding(.vertical, Space.s2)
                    .accessibilityIdentifier("moveIn.pick")
            } footer: {
                Text("את התיקייה שומרים ב־iCloud Drive או באייפד. אם יצא קובץ ZIP, נוגעים בו באפליקציית הקבצים והוא נפתח. בכל פעם נכנסים עד \(FolderFile.most) קבצים. בחלק מהעננים אפשר לבחור רק קבצים ולא תיקייה. מסמנים שם כמה קבצים ביחד.")
            }
            Section("מה עובר") {
                Text("הכתב, המצגות והתמונות נכנסים בדיוק כמו שהם נראים, ואפשר להמשיך לכתוב עליהם. את הכתב הישן אי אפשר למחוק במחק, כי הוא חלק מהדף.")
                Text("הקלטות לא נמצאות בתוך PDF. קובץ של הקלטה משתפים לכאן בנפרד, ובוחרים לאיזו מחברת.")
            }
            .font(.app(.note))
            .foregroundStyle(Color.text2)
        }
        .formStyle(.grouped)
        .navigationTitle(Self.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
