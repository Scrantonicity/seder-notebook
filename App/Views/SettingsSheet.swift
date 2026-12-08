import SwiftUI

/// "עט ואצבע": who writes and with which tools, what the pencil's own gestures do (as chosen
/// in the iPad's settings, shown here and never changed), and the taps with two and three fingers.
struct SettingsSheet: View {
    /// The writing tools, for what holding the pencil still does.
    @Bindable var tools: ToolState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(InputSettings.fingerDraws) private var fingerDraws = false
    @AppStorage(InputSettings.twoFingerUndo) private var twoFingerUndo = true
    @AppStorage(InputSettings.threeFingerRedo) private var threeFingerRedo = true
    @AppStorage(InputSettings.showTips) private var showTips = true
    @AppStorage(InputSettings.systemTools) private var systemTools = false

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "עט ואצבע") {
                EmptyView()
            } trailing: {
                Button { dismiss() } label: { Text("סיום").modifier(LinkLook()) }
                    .padding(.trailing, -Space.s2)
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
                    heading("כלי הכתיבה")
                    Toggle(isOn: $systemTools) {
                        SettingRow(icon: "pencil.and.outline", title: "סרגל הכלים של Apple", text: systemTools
                            ? "פועל: כותבים עם הכלים של Apple, במקום סרגל הכלים של המחברת."
                            : "כבוי: כותבים עם סרגל הכלים של המחברת.")
                    }
                    .tint(switchTint)
                    .accessibilityIdentifier("settings.systemTools")
                    line
                    if !systemTools {
                        Toggle(isOn: $tools.snapsOnHold) {
                            SettingRow(icon: "line.diagonal", title: "קו ישר וצורות בהחזקה",
                                       text: "בעט הכדורי ובמרקר: מציירים קו, חץ, עיגול, משולש או מלבן ומחזיקים את העט במקום, והציור מתיישר. ביטול אחד מחזיר את מה שציירת.")
                        }
                        .tint(switchTint)
                        .accessibilityIdentifier("settings.snapsOnHold")
                        line
                        if tools.snapsOnHold {
                            HStack(spacing: Space.s4) {
                                SettingRow(icon: "timer", title: "כמה זמן מחזיקים", text: Words.seconds(tools.dwell))
                                Slider(value: Binding(get: { tools.dwell }, set: { tools.setDwell($0) }), in: ToolState.dwellRange, step: 0.1)
                                    .tint(switchTint)
                                    .frame(width: 200)
                                    .accessibilityLabel("כמה זמן מחזיקים")
                                    .accessibilityIdentifier("settings.dwell")
                            }
                            line
                        }
                    }
                    heading("Apple Pencil")
                    SettingRow(icon: "pencil", title: "הקשה כפולה על העט",
                               text: gesture(InputSettings.tapAsk), value: InputSettings.doubleTap)
                    line
                    SettingRow(icon: "pencil", title: "לחיצה על העט (Pencil Pro)",
                               text: gesture(InputSettings.squeezeAsk), value: InputSettings.squeeze)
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
                    .buttonStyle(PressStyle())
                    .disabled(showTips) // they are already on their way
                    .accessibilityIdentifier("settings.showTips")
                }
                .padding(.horizontal, Space.s7)
                .padding(.top, Space.s2)
                .padding(.bottom, Space.s6)
            }
        }
        .frame(idealWidth: 640)
        // In a narrow window the sheet may stand at half height; the list scrolls.
        .presentationDetents([.medium, .large])
        .fittedSheet(vertical: false)
    }

    /// What a gesture of the pencil does here: the iPad's settings choose, and the tools in
    /// use carry it out.
    private func gesture(_ ask: PencilAsk) -> String {
        systemTools ? "כמו שבחרת בהגדרות האייפד, בכלים של Apple. אנחנו לא משנים את הבחירה שלך."
            : "כמו שבחרת בהגדרות האייפד: \(ask.does). אנחנו לא משנים את הבחירה שלך."
    }

    /// The line under a row.
    private var line: some View { Color.hair.frame(height: Size.hair) }

    /// A switch that is on is dark blue; on a dark screen the system's own colour reads better.
    private var switchTint: Color? { colorScheme == .dark ? nil : Color.ink }

    private func heading(_ words: String) -> some View {
        Text(words)
            .font(.app(.note, .medium))
            .foregroundStyle(Color.text3)
            .padding(.top, Space.s5)
            .padding(.bottom, Space.s2)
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
        HStack(spacing: Space.s4) {
            Image(systemName: icon)
                .font(.iconRow)
                .foregroundStyle(Color.text)
                .frame(width: Size.iconBox, height: Size.iconBox)
                .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(title).font(.app(.body, .medium)).foregroundStyle(titleStyle)
                Text(text).font(.app(.note)).lineSpacing(2).foregroundStyle(Color.text2)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            if let value {
                Text(value).font(.app(.label)).foregroundStyle(Color.text2)
            }
            if tick {
                Image(systemName: "checkmark").font(.iconSmall).foregroundStyle(Color.text2).accessibilityLabel("פועל")
            }
        }
        .padding(.vertical, Space.s3)
        .frame(minHeight: Size.control)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
