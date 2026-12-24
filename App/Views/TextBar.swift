import SwiftUI
import UIKit

/// How the text being typed looks, over the keyboard: the kind of its lines, its letters, their
/// size and colour, bold and underlined, where its lines lie and start, its lists, and the box
/// around it. What is chosen changes; with nothing chosen, what is typed next.
struct TextBar: View {
    static let height: CGFloat = Size.toolStrip
    static let margin: CGFloat = Space.s2

    @Environment(NotebookStore.self) private var store: NotebookStore?
    @Environment(Thumbnails.self) private var thumbnails: Thumbnails?
    let objects: PageObjects
    /// The colours in the place of the keys, until one is chosen.
    @State var choosingColour = false
    @State private var saved = SavedTextStyle.all(.standard)
    @State private var pickingFont = false
    @State private var sortingStyles = false
    @State private var linking = false
    @State private var linkingInside = false
    @State private var link = ""

    var body: some View {
        if let text = objects.text {
            ViewThatFits(in: .horizontal) {
                keys(text)
                keys(text, short: true)
                ScrollView(.horizontal) { keys(text, short: true) }.scrollIndicators(.hidden)
            }
            .frame(height: Self.height)
            .modifier(FloatingSurface())
            .padding(Self.margin)
            .sheet(isPresented: $sortingStyles, onDismiss: goOn) { styleList }
            .sheet(isPresented: $pickingFont, onDismiss: goOn) {
                FontPicker { family in
                    Fonts.used(family)
                    objects.write { $0.setFont(family) }
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $linkingInside, onDismiss: goOn) {
                if let store, let thumbnails {
                    NotebookLinkSheet { place, name in
                        if let place { objects.write { $0.link(to: place.address, named: name) } }
                        linkingInside = false
                    }
                    .presented(with: store, thumbnails)
                }
            }
            .alert("לאן הקישור מוביל?", isPresented: $linking) {
                TextField("כתובת של אתר", text: $link).keyboardType(.URL).textInputAutocapitalization(.never)
                Button("שמירה") {
                    let address = Self.address(link)
                    // With no letters chosen the address itself is what is read, as it was typed.
                    if let address { objects.write { $0.link(to: address, named: link.trimmingCharacters(in: .whitespacesAndNewlines)) } }
                    goOn()
                }
                Button("ביטול", role: .cancel) { goOn() }
            }
        }
    }

    /// The text that was open goes on where it was, with the same letters chosen.
    private func goOn() {
        objects.write { $0.becomeFirstResponder() }
        objects.asksOfText = false
    }

    /// As a student writes an address, most often without its first part.
    static func address(_ written: String) -> String? {
        let written = written.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !written.isEmpty else { return nil }
        return written.contains(":") ? written : "https://" + written
    }

    /// `short`: where the bar has less room, as over an iPad held upright, what is used least is in
    /// one menu, and the keys stay.
    func keys(_ text: TextBody, short: Bool = false) -> some View {
        HStack(spacing: 0) {
            if choosingColour { colours(text) } else { looks(text, short) }
        }
        .padding(.horizontal, Space.s1)
    }

    private var caret: PageObjects.Caret { objects.caret }

    @ViewBuilder private func looks(_ text: TextBody, _ short: Bool) -> some View {
        if let cell = objects.cell, let table = objects.table { self.table(table, cell.place) }
        if let code = text.code { language(code) } else { styles(text) }
        BarKey("להקטין את הטקסט", "minus") { resize(-1) }
            .disabled(TextBody.size(caret.size, -1) == nil)
            .accessibilityIdentifier("text.smaller")
        Menu {
            ForEach(TextBody.presetSizes, id: \.self) { size in
                chosen("\(Int(size))", nil, on: caret.size == size) { objects.write { $0.setSize(size) } }
            }
        } label: {
            Text("\(Int(caret.size))")
                .font(.app(.label, .medium))
                .monospacedDigit()
                .foregroundStyle(Color.text)
                .frame(minWidth: Size.iconColumn, minHeight: Size.control)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("גודל \(Int(caret.size))")
        .accessibilityIdentifier("text.size")
        BarKey("להגדיל את הטקסט", "plus") { resize(1) }
            .disabled(TextBody.size(caret.size, 1) == nil)
            .accessibilityIdentifier("text.larger")
        if text.code == nil { ofLetters(text) }
        if text.code == nil, !short {
            letters
            lines(text)
        }
        if text.code == nil, short { more(text) } else { box(text) }
        Button("סיום") { objects.perform(.done) }
            .font(.app(.label, .medium))
            .foregroundStyle(Color.text)
            .padding(.horizontal, Space.s3)
            .frame(minWidth: Size.control, minHeight: Size.control)
            .contentShape(Rectangle())
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("text.done")
    }

    /// What letters of a language have, and code does not.
    @ViewBuilder private func ofLetters(_ text: TextBody) -> some View {
        Button { choosingColour = true } label: { Swatch(colour: Color(ink: caret.look.colour ?? text.colour)) }
            .buttonStyle(PressStyle())
            .accessibilityLabel("צבע הטקסט, \(Words.colour(caret.look.colour ?? text.colour))")
            .accessibilityIdentifier("text.colour")
        BarKey("הדגשה", "bold", on: caret.bold) { objects.write { $0.toggleBold() } }
        BarKey("נטוי", "italic", on: caret.look.italic) { objects.write { $0.toggle(\.italic) } }
        BarKey("קו תחתון", "underline", on: caret.underlined) { objects.write { $0.toggleUnderline() } }
        BarKey("תבליטים", "list.bullet", on: caret.list == .bullets) { objects.write { $0.makeList(.bullets) } }
            .accessibilityIdentifier("text.bullets")
        BarKey("מספור", "list.number", on: caret.list == .numbers) { objects.write { $0.makeList(.numbers) } }
            .accessibilityIdentifier("text.numbers")
        BarKey("תיבות סימון", "checklist", on: caret.list == .checks) { objects.write { $0.makeList(.checks) } }
            .accessibilityIdentifier("text.checks")
        BarKey("להזיז את השורה פנימה", "increase.indent") { objects.write { $0.indent(by: 1) } }
            .disabled(caret.line.indent == TextBody.Line.deepest)
            .accessibilityIdentifier("text.indent")
        BarKey("להזיז את השורה החוצה", "decrease.indent") { objects.write { $0.indent(by: -1) } }
            .disabled(caret.line.indent == 0)
            .accessibilityIdentifier("text.outdent")
    }

    // MARK: The menus

    /// The rows and the columns around the cell that is typed in.
    private func table(_ table: TableBody, _ place: TableBody.Place) -> some View {
        func row(_ action: TableAction) -> some View {
            Button(action.title, systemImage: action.icon, role: action == .deleteRow || action == .deleteColumn ? .destructive : nil) { objects.perform(action) }
                .disabled(!table.allows(action, at: place))
        }
        return Menu {
            Section("שורה") { ForEach([TableAction.rowAbove, .rowBelow, .rowUp, .rowDown, .deleteRow], id: \.self, content: row) }
            Section("עמודה") { ForEach([TableAction.columnBefore, .columnAfter, .columnBack, .columnOn, .deleteColumn], id: \.self, content: row) }
            Section {
                chosen(TableAction.header.title, TableAction.header.icon, on: table.header) { objects.perform(.header) }
                chosen(TableAction.side.title, TableAction.side.icon, on: table.rightToLeft) { objects.perform(.side) }
            }
        } label: {
            Image(systemName: "tablecells").modifier(BarKeyLook())
        }
        .accessibilityLabel("הטבלה: שורות ועמודות")
        .accessibilityIdentifier("text.table")
    }

    /// The language the code is in, by which its letters are coloured.
    private func language(_ code: CodeLanguage) -> some View {
        Menu {
            Section("שפת הקוד") {
                ForEach(CodeLanguage.allCases, id: \.self) { language in
                    chosen(language.title, nil, on: language == code) { objects.write { $0.setCode(language) } }
                }
            }
            Button("להפוך לטקסט רגיל", systemImage: "textformat") { objects.write { $0.setCode(nil) } }
        } label: {
            Text(code.title)
                .font(.app(.label, .medium))
                .foregroundStyle(Color.text)
                .padding(.horizontal, Space.s3)
                .frame(minWidth: Size.control, minHeight: Size.control)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("שפת הקוד: \(code.title)")
        .accessibilityIdentifier("text.language")
    }

    /// The kind of the line, the letters it is set in, and the looks the student saved.
    private func styles(_ text: TextBody) -> some View {
        let font = caret.look.font ?? text.font
        return Menu {
            Section("סוג השורה") {
                chosen("טקסט רגיל", nil, on: caret.line.style == nil) { objects.write { $0.setStyle(nil) } }
                ForEach(TextBody.Line.Style.allCases, id: \.self) { style in
                    chosen(style.title, nil, on: caret.line.style == style) { objects.write { $0.setStyle(style) } }
                }
            }

            if objects.cell == nil, text.flow == nil {
                Button("להפוך לבלוק של קוד", systemImage: "chevron.left.forwardslash.chevron.right") { objects.write { $0.setCode(.last) } }
            }
            Menu("גופן: \(font.map { $0.isEmpty ? Fonts.system : $0 } ?? Fonts.system)") {
                chosen(Fonts.system, nil, on: font?.isEmpty ?? true) { objects.write { $0.setFont(nil) } }
                ForEach(Fonts.recent, id: \.self) { family in fontRow(family, font) }
                Section("עם אותיות בעברית") { ForEach(Fonts.hebrew, id: \.self) { family in fontRow(family, font) } }
                Button("כל הגופנים…") {
                    objects.asksOfText = true
                    pickingFont = true
                }
            }
            if let font, !font.isEmpty, UIFont.fontNames(forFamilyName: font).isEmpty {
                Text("הגופן \(font) לא נמצא ב-iPad הזה. האותיות מוצגות בגופן הרגיל.")
            }
            Section("סגנונות שמורים") {
                ForEach(saved, id: \.self) { style in
                    Button(style.title) { objects.write { $0.wear(style) } }
                }
                if saved.count < SavedTextStyle.most {
                    Button("לשמור את הסגנון הזה", systemImage: "plus") { objects.write { keep(saved + [$0.worn]) } }
                }
                if !saved.isEmpty {
                    Button("כל הסגנונות השמורים…") {
                        objects.asksOfText = true
                        sortingStyles = true
                    }
                    .accessibilityIdentifier("text.styles.all")
                }
            }
        } label: {
            Image(systemName: "textformat").modifier(BarKeyLook(on: caret.line.style != nil))
        }
        .accessibilityLabel("סוג השורה, גופן וסגנונות")
        .accessibilityIdentifier("text.styles")
    }

    private func fontRow(_ family: String, _ font: String?) -> some View {
        chosen(family, nil, on: family == font) {
            Fonts.used(family)
            objects.write { $0.setFont(family) }
        }
    }

    /// The saved styles by themselves: a tap wears one, a swipe deletes it.
    private var styleList: some View {
        NavigationStack {
            List(saved, id: \.self) { style in
                Button(style.title) {
                    objects.write { $0.wear(style) }
                    sortingStyles = false
                }
                .foregroundStyle(Color.primary)
                .swipeActions {
                    Button("מחיקה", role: .destructive) {
                        keep(saved.filter { $0 != style })
                        if saved.isEmpty { sortingStyles = false }
                    }
                }
            }
            .navigationTitle("סגנונות שמורים")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("סיום") { sortingStyles = false } } }
        }
        .presentationDetents([.medium])
        .accessibilityIdentifier("text.styles.list")
    }

    private func keep(_ styles: [SavedTextStyle]) {
        saved = Array(styles.prefix(SavedTextStyle.most))
        SavedTextStyle.keep(saved, .standard)
    }

    /// What else letters can have.
    private var letters: some View {
        Menu { letterRows } label: { Image(systemName: "strikethrough").modifier(BarKeyLook(on: hasLooks)) }
        .accessibilityLabel("עוד על האותיות")
        .accessibilityIdentifier("text.letters")
    }

    private var hasLooks: Bool {
        let look = caret.look
        return look.struck || look.script != nil || look.code || look.behind != nil || look.link != nil
    }

    @ViewBuilder private var letterRows: some View {
        let look = caret.look
        chosen("קו חוצה", "strikethrough", on: look.struck) { objects.write { $0.toggle(\.struck) } }
        chosen("כתב עילי", "textformat.superscript", on: look.script == .above) { objects.write { $0.toggle(.above) } }
        chosen("כתב תחתי", "textformat.subscript", on: look.script == .below) { objects.write { $0.toggle(.below) } }
        chosen("קוד בתוך השורה", "chevron.left.forwardslash.chevron.right", on: look.code) { objects.write { $0.toggle(\.code) } }
        Menu("צבע מאחורי האותיות", systemImage: "highlighter") {
            chosen("בלי צבע", nil, on: look.behind == nil) { objects.write { $0.dress { $0.behind = nil } } }
            ForEach(TextLook.behinds, id: \.name) { colour in
                chosen(colour.name, nil, on: look.behind == colour.parts) { objects.write { $0.dress { $0.behind = colour.parts } } }
            }
        }
        Button("נוסחה…", systemImage: "function") { objects.write { objects.ask(.formula($0.chosenLatex)) } }
            .accessibilityIdentifier("text.formula")
        if look.link == nil {
            Button("קישור לאתר…", systemImage: "link") {
                link = ""
                objects.asksOfText = true
                linking = true
            }
            Button("קישור למחברת או לעמוד…", systemImage: "book.closed") {
                objects.asksOfText = true
                linkingInside = true
            }
            .accessibilityIdentifier("text.link.inside")
        } else {
            Button("להסיר את הקישור", systemImage: "link") { objects.write { $0.dress { $0.link = nil } } }
        }
    }

    private func sides(_ text: TextBody) -> (right: Bool, alignment: TextBody.Alignment) {
        let right = caret.line.rightToLeft ?? text.rightToLeft
        return (right, caret.line.alignment ?? (caret.line.rightToLeft == nil ? text.alignment : nil) ?? (right ? .right : .left))
    }

    /// Where the lines lie, the side they start at and how far apart they are.
    private func lines(_ text: TextBody) -> some View {
        Menu { lineRows(text) } label: { Image(systemName: sides(text).alignment.icon).modifier(BarKeyLook()) }
            .accessibilityLabel("יישור, כיוון ורווח")
            .accessibilityIdentifier("text.lines")
    }

    @ViewBuilder private func lineRows(_ text: TextBody) -> some View {
        let (right, alignment) = sides(text)
        Section("יישור") {
            ForEach(TextBody.Alignment.inOrder, id: \.self) { side in
                chosen(side.title, side.icon, on: alignment == side) { objects.write { $0.setAlignment(side) } }
            }
        }
        Section("כיוון הכתיבה") {
            chosen("מימין לשמאל", "arrow.left", on: right) { objects.write { $0.setSide(rightToLeft: true) } }
            chosen("משמאל לימין", "arrow.right", on: !right) { objects.write { $0.setSide(rightToLeft: false) } }
        }
        Section("רווח בין שורות") {
            ForEach(TextBody.Line.spacings, id: \.self) { spacing in
                chosen(Double(spacing).formatted(.number.precision(.fractionLength(1))), nil, on: (caret.line.spacing ?? 1) == spacing) {
                    objects.write { $0.dressLines { $0.spacing = spacing == 1 ? nil : spacing } }
                }
            }
        }
    }

    /// What the text lies on, how many words it has, and whether the pencil types in it.
    private func box(_ text: TextBody) -> some View {
        Menu { boxRows(text) } label: { Image(systemName: "square.dashed").modifier(BarKeyLook(on: text.ground != nil)) }
            .accessibilityLabel("התיבה: רקע, מספר מילים וכתיבה בעט")
            .accessibilityIdentifier("text.box")
    }

    /// The menus that have no room of their own, in one.
    private func more(_ text: TextBody) -> some View {
        Menu {
            Menu("האותיות", systemImage: "strikethrough") { letterRows }
            Menu("השורות", systemImage: sides(text).alignment.icon) { lineRows(text) }
            boxRows(text)
        } label: {
            Image(systemName: "ellipsis").modifier(BarKeyLook(on: hasLooks || text.ground != nil))
        }
        .accessibilityLabel("עוד: האותיות, השורות והרקע")
        .accessibilityIdentifier("text.more")
    }

    @ViewBuilder private func boxRows(_ text: TextBody) -> some View {
        // The text of the page itself lies on the paper.
        if text.flow != nil {
            EmptyView()
        } else if text.note == nil {
            Section("רקע לתיבה") {
                chosen("בלי רקע", nil, on: text.ground == nil) { objects.write { $0.change { $0.ground = nil } } }
                ForEach(TextLook.grounds, id: \.name) { ground in
                    chosen(ground.name, nil, on: text.ground?.colour == ground.parts) {
                        objects.write { $0.change { $0.changeGround { $0.colour = ground.parts } } }
                    }
                }
            }
        } else {
            Section("צבע הפתק") {
                ForEach(TextBody.Note.allCases, id: \.self) { note in
                    Toggle(isOn: Binding(get: { text.note == note }, set: { _ in objects.write { $0.change { $0.note = note } } })) {
                        Label { Text(note.title) } icon: { Image(uiImage: note.patch) }
                    }
                }
            }
        }
        if text.flow == nil {
            Section("קווים ברקע") {
                ForEach(TextBody.Ground.Pattern.allCases, id: \.self) { pattern in
                    chosen(pattern.title, pattern.icon, on: text.ground?.pattern == pattern) {
                        objects.write { $0.change { $0.changeGround { $0.pattern = $0.pattern == pattern ? nil : pattern } } }
                    }
                }
            }
        }
        if text.flow == nil, text.note == nil, let ground = text.ground {
            chosen("פינות מעוגלות", "app", on: ground.square != true) {
                objects.write { $0.change { $0.changeGround { $0.square = $0.square == true ? nil : true } } }
            }
            .accessibilityIdentifier("text.corners")
        }
        Section("כתיבה בעט") {
            Toggle(isOn: Binding(get: { TextStyle.pencilTypes }, set: { TextStyle.pencilTypes = $0 })) {
                Label("כתב יד הופך לטקסט", systemImage: "applepencil.and.scribble")
            }
            .accessibilityIdentifier("text.pencil")
            Text("ה-iPad לא קורא כתב יד בעברית.")
        }
        Text(Words.words(text.words))
    }

    /// A row of a menu that has a tick while it holds.
    private func chosen(_ title: String, _ icon: String?, on: Bool, action: @escaping () -> Void) -> some View {
        Toggle(isOn: Binding(get: { on }, set: { _ in action() })) {
            if let icon { Label(title, systemImage: icon) } else { Text(title) }
        }
    }

    @ViewBuilder private func colours(_ text: TextBody) -> some View {
        let now = caret.look.colour ?? text.colour
        BarKey("חזרה", "chevron.backward") { choosingColour = false }
        ForEach(ToolKind.penColours, id: \.self) { colour in
            Button {
                objects.write { $0.setColour(colour) }
                choosingColour = false
            } label: { Swatch(colour: Color(ink: colour), chosen: colour == now) }
                .buttonStyle(PressStyle())
                .accessibilityLabel(Words.colour(colour))
                .accessibilityAddTraits(colour == now ? .isSelected : [])
        }
    }

    private func resize(_ step: Int) {
        guard let size = TextBody.size(caret.size, step) else { return }
        objects.write { $0.setSize(size) }
    }
}

/// The letters this iPad has.
enum Fonts {
    static let system = "הגופן הרגיל"
    private static let key = "text.fonts"

    /// The families that have Hebrew letters: found once, the first time they are asked for.
    static let hebrew: [String] = UIFont.familyNames.filter { family in
        UIFont.fontNames(forFamilyName: family).first.flatMap { UIFont(name: $0, size: 12) }
            .map { CTFontCopyCharacterSet($0) as CharacterSet }?.contains("א") ?? false
    }.sorted()

    /// The last ones used, the newest first.
    static var recent: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }

    static func used(_ family: String) {
        UserDefaults.standard.set(Array(([family] + recent.filter { $0 != family }).prefix(3)), forKey: key)
    }
}

/// All the fonts there are, as the system shows them.
private struct FontPicker: UIViewControllerRepresentable {
    let pick: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIFontPickerViewController {
        let picker = UIFontPickerViewController()
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIFontPickerViewController, context: Context) { context.coordinator.parent = self }
    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIFontPickerViewControllerDelegate {
        var parent: FontPicker
        init(parent: FontPicker) { self.parent = parent }

        func fontPickerViewControllerDidPickFont(_ picker: UIFontPickerViewController) {
            if let family = picker.selectedFontDescriptor?.object(forKey: .family) as? String { parent.pick(family) }
            parent.dismiss()
        }

        func fontPickerViewControllerDidCancel(_ picker: UIFontPickerViewController) { parent.dismiss() }
    }
}

extension TableAction {
    var title: String {
        switch self {
        case .rowAbove: "שורה מעל"
        case .rowBelow: "שורה מתחת"
        case .columnBefore: "עמודה לפני"
        case .columnAfter: "עמודה אחרי"
        case .rowUp: "להזיז למעלה"
        case .rowDown: "להזיז למטה"
        case .columnBack: "להזיז לפני הקודמת"
        case .columnOn: "להזיז אחרי הבאה"
        case .deleteRow: "למחוק את השורה"
        case .deleteColumn: "למחוק את העמודה"
        case .header: "שורת כותרת"
        case .side: "מימין לשמאל"
        }
    }

    fileprivate var icon: String {
        switch self {
        case .rowAbove: "rectangle.tophalf.inset.filled"
        case .rowBelow: "rectangle.bottomhalf.inset.filled"
        case .columnBefore: "rectangle.righthalf.inset.filled"
        case .columnAfter: "rectangle.lefthalf.inset.filled"
        case .rowUp: "arrow.up"
        case .rowDown: "arrow.down"
        case .columnBack: "arrow.uturn.backward"
        case .columnOn: "arrow.uturn.forward"
        case .deleteRow, .deleteColumn: "trash"
        case .header: "tablecells.badge.ellipsis"
        case .side: "arrow.left"
        }
    }
}

extension TextBody.Line.Style {
    var title: String {
        switch self {
        case .title: "כותרת ראשית"
        case .heading: "כותרת"
        case .subheading: "כותרת קטנה"
        case .caption: "הערה קטנה"
        case .quote: "ציטוט"
        case .code: "קוד"
        case .header: "כותרת של טבלה"
        }
    }
}

private extension SavedTextStyle {
    /// What it is, in the words of the bar.
    var title: String {
        ([font ?? Fonts.system, "\(Int(size))", Words.colour(colour)] + (bold ? ["מודגש"] : []) + (italic ? ["נטוי"] : [])
            + (underlined ? ["קו תחתון"] : [])).joined(separator: ", ")
    }
}

extension TextBody.Ground.Pattern {
    var title: String {
        switch self {
        case .lines: "שורות"
        case .grid: "משבצות"
        case .dots: "נקודות"
        }
    }

    var icon: String {
        switch self {
        case .lines: "line.3.horizontal"
        case .grid: "squareshape.split.3x3"
        case .dots: "circle.grid.3x3"
        }
    }
}

private extension TextBody.Alignment {
    static let inOrder: [Self] = [.right, .middle, .left]

    var title: String {
        switch self {
        case .right: "לימין"
        case .middle: "למרכז"
        case .left: "לשמאל"
        }
    }

    var icon: String {
        switch self {
        case .right: "text.alignright"
        case .middle: "text.aligncenter"
        case .left: "text.alignleft"
        }
    }
}

extension Words {
    /// The name of a pen's colour, for who does not see it.
    static func colour(_ colour: [CGFloat]) -> String {
        let names = ["שחור", "כחול", "אדום", "ירוק", "אפור", "כתום", "סגול", "חום"]
        return ToolKind.penColours.firstIndex(of: colour).map { names[$0] } ?? "צבע אחר"
    }

    static func words(_ count: Int) -> String {
        switch count {
        case 0: "אין עוד מילים"
        case 1: "מילה אחת"
        default: "\(count) מילים"
        }
    }
}
