import SwiftUI

// The bars of what lies on a page: over the chosen element, over the keyboard while a text is
// typed, and in the place of the writing tools while the page is in another mode.

/// What these bars are made of, as the bar of tools is.
struct FloatingSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.surface))
            .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
            .modifier(Lifted())
    }
}

/// The keys of the chosen element: a picture over a word, and the picture alone where there is
/// no room for words.
struct ElementBar: View {
    let objects: PageObjects
    /// Set by its own width: the layer gives the bar the size `size(_:room:traits:)` says.
    @Environment(\.dynamicTypeSize) private var typeSize

    static func size(_ keys: [ElementAction], room: CGFloat, traits: UITraitCollection) -> CGSize {
        let words = wide(keys)
        let fits = words <= room && !traits.preferredContentSizeCategory.isAccessibilityCategory
        let alone = CGFloat(keys.count) * Size.control + 2 * Space.s1
        return CGSize(width: fits ? words : min(alone, room), height: (fits ? Thing.barKey.height : Size.control) + 2 * Space.s1)
    }

    private static func wide(_ keys: [ElementAction]) -> CGFloat {
        keys.map(\.width).reduce(2 * Space.s1, +)
    }

    var body: some View {
        if let element = objects.chosen {
            let keys = ElementAction.keys(for: element, cropping: objects.doing == .cropping, pointing: objects.pointing)
            GeometryReader { bar in
                let words = !typeSize.isAccessibilitySize && bar.size.width >= Self.wide(keys)
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(keys, id: \.self) { action in key(action, words: words, of: element) }
                    }
                    .padding(Space.s1)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
            .modifier(FloatingSurface())
            .environment(\.layoutDirection, .rightToLeft)
        }
    }

    private func key(_ action: ElementAction, words: Bool, of element: PageElement) -> some View {
        let off = action == .forwards && !objects.rises || action == .backwards && !objects.sinks
        return Button { objects.perform(action) } label: {
            VStack(spacing: Space.nudge) {
                Image(systemName: action.icon).font(.iconBar).frame(height: Size.iconColumn)
                if words { Text(action.title).font(.app(.small)).lineLimit(1).minimumScaleFactor(0.7) }
            }
            .foregroundStyle(action == .delete ? Color.danger : Color.text)
            .frame(width: words ? action.width : Size.control, height: words ? Thing.barKey.height : Size.control)
            .contentShape(Rectangle())
            .opacity(off ? 0.35 : 1)
        }
        .buttonStyle(PressStyle())
        .disabled(off)
        .accessibilityLabel(action.title)
        .accessibilityIdentifier("element.\(action)")
    }
}

extension ElementAction {
    var title: String {
        switch self {
        case .edit: "עריכה"
        case .crop: "חיתוך"
        case .style: "עיצוב"
        case .write: "טקסט"
        case .points: "נקודות"
        case .box: "גודל"
        case .copy: "העתקה"
        case .duplicate: "שכפול"
        case .cut: "גזירה"
        case .forwards: "קדימה"
        case .backwards: "אחורה"
        case .lock: "נעילה"
        case .unlock: "ביטול נעילה"
        case .delete: "מחיקה"
        case .whole: "תמונה שלמה"
        case .done: "סיום"
        }
    }

    var icon: String {
        switch self {
        case .edit, .write: "character.cursor.ibeam"
        case .crop: "crop"
        case .style: "paintbrush"
        case .points: "point.topleft.down.to.point.bottomright.curvepath"
        case .box: "arrow.up.left.and.arrow.down.right"
        case .copy: "doc.on.doc"
        case .duplicate: "plus.square.on.square"
        case .cut: "scissors"
        case .forwards: "square.2.layers.3d.top.filled"
        case .backwards: "square.2.layers.3d.bottom.filled"
        case .lock: "lock"
        case .unlock: "lock.open"
        case .delete: "trash"
        case .whole: "photo"
        case .done: "checkmark"
        }
    }

    /// Wide enough for its words.
    fileprivate var width: CGFloat { self == .unlock || self == .whole ? Thing.barKeyWide : Thing.barKey.width }
}

/// How the text being typed looks, over the keyboard: its size, its colour, bold and
/// underlined, where its lines lie and start, and its lists.
struct TextBar: View {
    static let height: CGFloat = Size.toolStrip
    static let margin: CGFloat = Space.s2

    let objects: PageObjects
    /// The colours in the place of the keys, until one is chosen.
    @State var choosingColour = false

    var body: some View {
        if let text = objects.text {
            ViewThatFits(in: .horizontal) {
                keys(text)
                ScrollView(.horizontal) { keys(text) }.scrollIndicators(.hidden)
            }
            .frame(height: Self.height)
            .modifier(FloatingSurface())
            .padding(Self.margin)
        }
    }

    private func keys(_ text: TextBody) -> some View {
        HStack(spacing: 0) {
            if choosingColour { colours(text) } else { looks(text) }
        }
        .padding(.horizontal, Space.s1)
    }

    @ViewBuilder private func looks(_ text: TextBody) -> some View {
        BarKey("להקטין את הטקסט", "textformat.size.smaller") { resize(-1) }
            .disabled(text.size(-1) == nil)
            .accessibilityIdentifier("text.smaller")
        Text("\(Int(text.size))")
            .font(.app(.label, .medium))
            .monospacedDigit()
            .foregroundStyle(Color.text)
            .frame(minWidth: Size.iconColumn)
            .accessibilityLabel("גודל \(Int(text.size))")
        BarKey("להגדיל את הטקסט", "textformat.size.larger") { resize(1) }
            .disabled(text.size(1) == nil)
            .accessibilityIdentifier("text.larger")
        Button { choosingColour = true } label: { Swatch(colour: Color(ink: text.colour)) }
            .buttonStyle(PressStyle())
            .accessibilityLabel("צבע הטקסט, \(Words.colour(text.colour))")
            .accessibilityIdentifier("text.colour")
        BarKey("הדגשה", "bold", on: objects.caret.bold) { objects.write { $0.toggleBold() } }
        BarKey("קו תחתון", "underline", on: objects.caret.underlined) { objects.write { $0.toggleUnderline() } }
        lines(text)
        lists
        Button("סיום") { objects.perform(.done) }
            .font(.app(.label, .medium))
            .foregroundStyle(Color.text)
            .padding(.horizontal, Space.s3)
            .frame(minWidth: Size.control, minHeight: Size.control)
            .contentShape(Rectangle())
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("text.done")
    }

    /// Where the lines lie, and the side they start at.
    private func lines(_ text: TextBody) -> some View {
        let side: TextBody.Alignment = text.rightToLeft ? .right : .left
        return Menu {
            Section("יישור") {
                ForEach(TextBody.Alignment.inOrder, id: \.self) { alignment in
                    chosen(alignment.title, alignment.icon, on: (text.alignment ?? side) == alignment) {
                        // The side the lines start at needs no saying, and then follows it.
                        objects.write { $0.change { $0.alignment = alignment == ($0.rightToLeft ? .right : .left) ? nil : alignment } }
                    }
                }
            }
            Section("כיוון הכתיבה") {
                chosen("מימין לשמאל", "arrow.left", on: text.rightToLeft) { objects.write { $0.change { $0.rightToLeft = true } } }
                chosen("משמאל לימין", "arrow.right", on: !text.rightToLeft) { objects.write { $0.change { $0.rightToLeft = false } } }
            }
        } label: {
            Image(systemName: (text.alignment ?? side).icon).modifier(BarKeyLook())
        }
        .accessibilityLabel("יישור וכיוון")
        .accessibilityIdentifier("text.lines")
    }

    private var lists: some View {
        Menu {
            chosen("תבליטים", "list.bullet", on: objects.caret.list == .bullets) { objects.write { $0.makeList(.bullets) } }
            chosen("מספור", "list.number", on: objects.caret.list == .numbers) { objects.write { $0.makeList(.numbers) } }
            chosen("תיבות סימון", "checklist", on: objects.caret.list == .checks) { objects.write { $0.makeList(.checks) } }
        } label: {
            Image(systemName: "list.bullet").modifier(BarKeyLook(on: objects.caret.list != nil))
        }
        .accessibilityLabel("רשימה")
        .accessibilityIdentifier("text.lists")
    }

    /// A row of a menu that has a tick while it holds.
    private func chosen(_ title: String, _ icon: String, on: Bool, action: @escaping () -> Void) -> some View {
        Toggle(isOn: Binding(get: { on }, set: { _ in action() })) { Label(title, systemImage: icon) }
    }

    @ViewBuilder private func colours(_ text: TextBody) -> some View {
        BarKey("חזרה", "chevron.backward") { choosingColour = false }
        ForEach(ToolKind.penColours, id: \.self) { colour in
            Button {
                objects.write { $0.change { $0.colour = colour } }
                choosingColour = false
            } label: { Swatch(colour: Color(ink: colour), chosen: colour == text.colour) }
                .buttonStyle(PressStyle())
                .accessibilityLabel(Words.colour(colour))
                .accessibilityAddTraits(colour == text.colour ? .isSelected : [])
        }
    }

    private func resize(_ step: Int) {
        objects.write { $0.change { $0.size = $0.size(step) ?? $0.size } }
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

private extension Words {
    /// The name of a pen's colour, for who does not see it.
    static func colour(_ colour: [CGFloat]) -> String {
        let names = ["שחור", "אפור", "כחול", "אדום", "ירוק", "כתום", "סגול", "חום"]
        return ToolKind.penColours.firstIndex(of: colour).map { names[$0] } ?? "צבע אחר"
    }
}

/// In the place of the writing tools while the pen is not in hand: what a tap does now, and
/// the way back to writing.
struct ModeBar: View {
    let objects: PageObjects

    var body: some View {
        HStack(spacing: Space.s3) {
            Text(objects.mode == .text ? "הקשה על הדף פותחת שם טקסט" : "הקשה בוחרת טקסט, תמונה או פתק")
                .font(.app(.label))
                .foregroundStyle(Color.text2)
                .fixedSize(horizontal: false, vertical: true)
            Button("חזרה לכתיבה") { objects.mode = .ink }
                .font(.app(.label, .medium))
                .foregroundStyle(Color.text)
                .frame(minHeight: Size.control)
                .contentShape(Rectangle())
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("mode.done")
        }
        .padding(.horizontal, Space.s4)
        .frame(minHeight: TextBar.height)
        .modifier(FloatingSurface())
        .padding(ToolBarLayout.margin)
    }
}
