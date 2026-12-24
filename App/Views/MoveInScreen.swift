import SwiftUI

/// For who comes with notebooks from another app: how they come out of it, where to put them, and
/// the key that brings them in. What does not come along is said before, and not found out after.
struct MoveInScreen: View {
    static let title = "מעבר מאפליקציה אחרת"

    let pick: () -> Void

    private static let steps = [
        ("מייצאים", "באפליקציה השנייה בוחרים את המחברות ומייצאים אותן כ־PDF."),
        ("שומרים בתיקייה אחת", "ב־iCloud Drive או באייפד. תיקייה לכל קורס תהפוך כאן לנושא. אם יצא קובץ ZIP, נוגעים בו באפליקציית הקבצים והוא נפתח."),
        ("בוחרים אותה כאן", "כל קובץ נכנס כמחברת בשם שלו, עד \(FolderFile.most) בכל פעם."),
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
                            Text(step.0).font(.app(.body, .medium)).foregroundStyle(Color.text)
                            Text(step.1).font(.app(.note)).lineSpacing(2).foregroundStyle(Color.text2)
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
                Text("בחלק מהעננים אפשר לבחור רק קבצים ולא תיקייה. מסמנים שם כמה קבצים ביחד.")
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
