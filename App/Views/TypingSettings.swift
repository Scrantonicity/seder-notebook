import SwiftUI

/// How a new typed text looks. It is the same choice the bar over a text keeps: what was last typed
/// with stands here, and what is chosen here is what the next text begins with.
struct TypingSettings: View {
    @State private var style: TextStyle
    private let settings: UserDefaults
    /// Read by the text that is typed in, from the next time one is opened.
    @AppStorage("text.spelling") private var spelling = true

    init(_ settings: UserDefaults = .standard) {
        self.settings = settings
        _style = State(initialValue: TextStyle(settings))
    }

    var body: some View {
        Form {
            Section {
                Text("כך ייראה הטקסט")
                    .font(style.font.map { .custom($0, fixedSize: style.size) } ?? .system(size: style.size))
                    .foregroundStyle(Color(ink: style.colour))
                    .lineLimit(1)
                    .minimumScaleFactor(0.3)
                    .frame(maxWidth: .infinity, minHeight: Space.steps(24))
                    .listRowBackground(Color(ink: [1, 1, 1, 1])) // the colour of a page, also in the dark
                    .accessibilityHidden(true)
            }
            Section {
                Picker("גופן", selection: $style.font) {
                    Text(Fonts.system).tag(String?.none)
                    ForEach(families, id: \.self) { Text($0).tag(String?.some($0)) }
                }
                .accessibilityIdentifier("typing.font")
                Stepper(value: Binding(get: { place }, set: { style.size = TextBody.sizes[$0] }), in: 0...(TextBody.sizes.count - 1)) {
                    LabeledContent("גודל", value: "\(Int(style.size))").monospacedDigit()
                }
                .accessibilityValue("\(Int(style.size))")
                .accessibilityIdentifier("typing.size")
                HStack(spacing: 0) {
                    Text("צבע")
                    Spacer(minLength: Space.s3)
                    ForEach(ToolKind.penColours, id: \.self) { colour in
                        Button { style.colour = colour } label: { Swatch(colour: Color(ink: colour), chosen: colour == style.colour) }
                            .buttonStyle(PressStyle())
                            .accessibilityLabel(Words.colour(colour))
                            .accessibilityAddTraits(colour == style.colour ? .isSelected : [])
                    }
                }
            } footer: {
                Text("כל טקסט חדש מתחיל ככה. כשמשנים גופן, גודל או צבע תוך כדי הקלדה, גם הבחירה כאן משתנה.")
            }
            Section {
                Toggle("סימון שגיאות כתיב", isOn: $spelling).accessibilityIdentifier("typing.spelling")
            } footer: {
                Text(spelling ? "קו אדום מתחת למילה שנראית שגויה. תיקון אוטומטי נקבע בהגדרות המקלדת של האייפד." : "מילים שגויות לא מסומנות.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle("הקלדה")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: style) { style.keep(settings) }
    }

    /// Where the size stands among the sizes there are.
    private var place: Int { TextBody.sizes.firstIndex(of: style.size) ?? TextBody.sizes.firstIndex(of: TextBody.size) ?? 0 }

    /// The fonts with Hebrew letters, and the one in use when it has none.
    private var families: [String] {
        guard let font = style.font, !Fonts.hebrew.contains(font) else { return Fonts.hebrew }
        return [font] + Fonts.hebrew
    }
}

extension TextStyle: Equatable {
    static func == (a: TextStyle, b: TextStyle) -> Bool { a.size == b.size && a.colour == b.colour && a.font == b.font }
}
