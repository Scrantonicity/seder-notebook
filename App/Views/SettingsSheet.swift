import SwiftUI

/// "עט ואצבע": who writes, what the pencil's own gestures do (as chosen in the iPad's settings,
/// shown here and never changed), and the taps with two and three fingers.
struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(InputSettings.fingerDraws) private var fingerDraws = false
    @AppStorage(InputSettings.twoFingerUndo) private var twoFingerUndo = true
    @AppStorage(InputSettings.threeFingerRedo) private var threeFingerRedo = true
    @AppStorage(InputSettings.showTips) private var showTips = true

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "עט ואצבע") {
                EmptyView()
            } trailing: {
                Button { dismiss() } label: { Text("סיום").modifier(LinkLook(weight: .semibold)) }
                    .padding(.trailing, -8)
                    .accessibilityIdentifier("settings.done")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    heading("מי כותב")
                    Toggle(isOn: $fingerDraws) {
                        SettingRow(icon: "hand.raised", title: "כתיבה באצבע", text: fingerDraws
                            ? "פועל: גם האצבע כותבת. גוללים ומגדילים בשתי אצבעות."
                            : "כבוי: רק העט כותב, והאצבע גוללת ומגדילה. כך היד שנחה על המסך לא משאירה סימנים.")
                    }
                    .tint(switchTint)
                    .accessibilityIdentifier("settings.fingerDraws")
                    line
                    heading("Apple Pencil")
                    SettingRow(icon: "pencil", title: "הקשה כפולה על העט",
                               text: "כמו שבחרת בהגדרות האייפד. אנחנו לא משנים את הבחירה שלך.", value: InputSettings.doubleTap)
                    line
                    SettingRow(icon: "pencil", title: "לחיצה על העט (Pencil Pro)",
                               text: "כמו שבחרת בהגדרות האייפד: פותחת את הכלים ליד קצה העט.", value: InputSettings.squeeze)
                    line
                    heading("מחוות")
                    Toggle(isOn: $twoFingerUndo) {
                        SettingRow(icon: "arrow.uturn.left", title: "הקשה בשתי אצבעות: ביטול",
                                   text: "הדרך המהירה לבטל קו, בלי להזיז את היד אל הכפתור.")
                    }
                    .tint(switchTint)
                    .accessibilityIdentifier("settings.twoFingerUndo")
                    line
                    Toggle(isOn: $threeFingerRedo) {
                        SettingRow(icon: "arrow.uturn.right", title: "הקשה בשלוש אצבעות: חזרה", text: "מחזירה את מה שביטלת.")
                    }
                    .tint(switchTint)
                    .accessibilityIdentifier("settings.threeFingerRedo")
                    line
                    heading("עזרה")
                    Button { showTips = true } label: {
                        SettingRow(icon: "lightbulb", title: "להציג שוב את הטיפים",
                                   text: "הטיפים של הפעם הראשונה יופיעו שוב, כל אחד במקום שלו.",
                                   titleStyle: showTips ? AnyShapeStyle(Color.text) : AnyShapeStyle(Color.link), tick: showTips)
                    }
                    .buttonStyle(.plain)
                    .disabled(showTips) // they are already on their way
                    .accessibilityIdentifier("settings.showTips")
                }
                .padding(.horizontal, 28)
                .padding(.top, 8)
                .padding(.bottom, 22)
            }
        }
        .frame(idealWidth: 640)
        .fittedSheet(vertical: false)
    }

    /// The line under a row.
    private var line: some View { Color.hair.frame(height: 1) }

    /// A switch that is on is dark blue; on a dark screen the system's own colour reads better.
    private var switchTint: Color? { colorScheme == .dark ? nil : Color.ink }

    private func heading(_ words: String) -> some View {
        Text(words)
            .font(.app(13.5, .semibold))
            .foregroundStyle(Color.text3)
            .padding(.top, 20)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One row: a picture, what it is about, a line that says why, and at its end what the iPad's
/// settings say or a tick.
private struct SettingRow: View {
    let icon: String
    let title: String
    let text: String
    var value: String?
    var titleStyle = AnyShapeStyle(Color.text)
    var tick = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.icon(19))
                .foregroundStyle(Color.text)
                .frame(width: 34, height: 34)
                .background(Color.field, in: RoundedRectangle(cornerRadius: 6))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.app(16, .medium)).foregroundStyle(titleStyle)
                Text(text).font(.app(13.5)).lineSpacing(2).foregroundStyle(Color.text2)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            if let value {
                Text(value).font(.app(15)).foregroundStyle(Color.text2)
            }
            if tick {
                Image(systemName: "checkmark").font(.icon(18)).foregroundStyle(Color.text2).accessibilityLabel("פועל")
            }
        }
        .padding(.vertical, 12)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
