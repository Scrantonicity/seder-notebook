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
        NavigationStack {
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

                    heading("Apple Pencil")
                    SettingRow(icon: "pencil", title: "הקשה כפולה על העט",
                               text: "כמו שבחרת בהגדרות האייפד. אנחנו לא משנים את הבחירה שלך.", value: InputSettings.doubleTap)
                    Divider()
                    SettingRow(icon: "pencil", title: "לחיצה על העט (Pencil Pro)",
                               text: "כמו שבחרת בהגדרות האייפד: פותחת את הכלים ליד קצה העט.", value: InputSettings.squeeze)

                    heading("מחוות")
                    Toggle(isOn: $twoFingerUndo) {
                        SettingRow(icon: "arrow.uturn.left", title: "הקשה בשתי אצבעות: ביטול",
                                   text: "הדרך המהירה לבטל קו, בלי להזיז את היד אל הכפתור.")
                    }
                    .tint(switchTint)
                    .accessibilityIdentifier("settings.twoFingerUndo")
                    Divider()
                    Toggle(isOn: $threeFingerRedo) {
                        SettingRow(icon: "arrow.uturn.right", title: "הקשה בשלוש אצבעות: חזרה", text: "מחזירה את מה שביטלת.")
                    }
                    .tint(switchTint)
                    .accessibilityIdentifier("settings.threeFingerRedo")

                    heading("עזרה")
                    Button { showTips = true } label: {
                        SettingRow(icon: "lightbulb", title: "להציג שוב את הטיפים",
                                   text: "הטיפים של הפעם הראשונה יופיעו שוב, כל אחד במקום שלו.",
                                   titleStyle: showTips ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint), tick: showTips)
                    }
                    .buttonStyle(.plain)
                    .disabled(showTips) // they are already on their way
                    .accessibilityIdentifier("settings.showTips")
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 28)
            }
            .navigationTitle("עט ואצבע")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("סיום") { dismiss() }
                        .accessibilityIdentifier("settings.done")
                }
            }
        }
    }

    /// A switch that is on is dark blue; on a dark screen the system's own colour reads better.
    private var switchTint: Color? { colorScheme == .dark ? nil : Color.ink }

    private func heading(_ words: String) -> some View {
        Text(words)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 26)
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
    var titleStyle = AnyShapeStyle(.primary)
    var tick = false

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.title3)
                .frame(width: 44, height: 44)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(titleStyle)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            if let value {
                Text(value).foregroundStyle(.secondary)
            }
            if tick {
                Image(systemName: "checkmark").foregroundStyle(.secondary).accessibilityLabel("פועל")
            }
        }
        .padding(.vertical, 14)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
