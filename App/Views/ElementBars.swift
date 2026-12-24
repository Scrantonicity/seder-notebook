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
