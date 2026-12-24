import SwiftUI

/// What can be done with all that a lasso went around. Each is one step back.
enum LassoAction: Hashable {
    case duplicate, cut, copy, picture, group, ungroup, delete
    case front, forwards, backwards, back, flipAcross, flipDown, lock, sticker
    case colour([CGFloat]), otherColour, width(Int), line(LineStyle)

    var title: String {
        switch self {
        case .duplicate: "שכפול"
        case .cut: "גזירה"
        case .copy: "העתקה"
        case .picture: "העתקה כתמונה"
        case .group: "קיבוץ"
        case .ungroup: "פירוק"
        case .delete: "מחיקה"
        case .front: "לפני הכול"
        case .forwards: "קדימה"
        case .backwards: "אחורה"
        case .back: "מאחורי הכול"
        case .flipAcross: "היפוך לרוחב"
        case .flipDown: "היפוך לאורך"
        case .lock: "נעילה"
        case .sticker: "שמירה כמדבקה"
        case .colour: ToolWords.colour
        case .otherColour: ToolWords.otherColour
        case .width(let index): "\(ToolWords.width) \(index + 1)"
        case .line(let line): line.name
        }
    }

    var icon: String {
        switch self {
        case .duplicate: "plus.square.on.square"
        case .cut: "scissors"
        case .copy: "doc.on.doc"
        case .picture: "photo"
        case .group: "rectangle.3.group"
        case .ungroup: "rectangle.3.group.dashed"
        case .delete: "trash"
        case .front: "square.3.layers.3d.top.filled"
        case .forwards: "square.2.layers.3d.top.filled"
        case .backwards: "square.2.layers.3d.bottom.filled"
        case .back: "square.3.layers.3d.bottom.filled"
        case .flipAcross: "arrow.left.and.right.righttriangle.left.righttriangle.right"
        case .flipDown: "arrow.up.and.down.righttriangle.up.righttriangle.down"
        case .lock: "lock"
        case .sticker: "face.smiling"
        case .colour, .otherColour: "paintpalette"
        case .width, .line: "lineweight"
        }
    }
}

/// What the bar of a choice knows of it.
@Observable
final class LassoMenu {
    enum Page { case keys, style }
    var shown = Page.keys { didSet { if shown != oldValue { changed() } } }
    /// The choice is one group already, or has more than one thing to make one of.
    var isGroup = false
    var groups = false
    /// It has something besides ink, which alone is raised by a step and locked.
    var hasThings = false
    /// The pens' colours as they are seen on the page's paper.
    var seen: ([CGFloat]) -> [CGFloat] = { $0 }
    @ObservationIgnored var perform: (LassoAction) -> Void = { _ in }
    @ObservationIgnored var changed: () -> Void = {}

    var keys: [LassoAction] { [.duplicate, .cut, .copy] + (isGroup ? [.ungroup] : groups ? [.group] : []) }
    var more: [LassoAction] { [.front] + (hasThings ? [.forwards, .backwards] : []) + [.back, .flipAcross, .flipDown] + (hasThings ? [.lock] : []) + [.picture, .sticker] }
}

/// The keys of what the lasso chose, in one row: how it looks, its copies, the group, all that is
/// asked for less, and apart from them the key that deletes.
struct LassoBar: View {
    let menu: LassoMenu
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The row, with how it looks and what is asked for less at its two ends, and the key that deletes.
    private static func wide(_ menu: LassoMenu, key: CGFloat) -> CGFloat { CGFloat(menu.keys.count + 3) * key + apart + 2 * Space.s1 }
    private static let apart = Space.s3

    static func size(_ menu: LassoMenu, room: CGFloat, traits: UITraitCollection) -> CGSize {
        if menu.shown == .style {
            let all = CGFloat(ToolKind.penColours.count + 6) * Size.control + 2 * Space.s1
            return CGSize(width: min(all, room), height: Size.control + 2 * Space.s1)
        }
        let words = wide(menu, key: Thing.barKey.width)
        let fits = words <= room && !traits.preferredContentSizeCategory.isAccessibilityCategory
        return CGSize(width: fits ? words : min(wide(menu, key: Size.control), room), height: (fits ? Thing.barKey.height : Size.control) + 2 * Space.s1)
    }

    var body: some View {
        GeometryReader { bar in
            let words = !typeSize.isAccessibilitySize && bar.size.width >= Self.wide(menu, key: Thing.barKey.width)
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    switch menu.shown {
                    case .keys: keys(words: words)
                    case .style: looks
                    }
                }
                .padding(Space.s1)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .modifier(FloatingSurface())
        .environment(\.layoutDirection, .rightToLeft)
    }

    @ViewBuilder private func keys(words: Bool) -> some View {
        Button { menu.shown = .style } label: { mark("paintbrush", "עיצוב", words: words) }
            .buttonStyle(PressStyle())
            .accessibilityLabel("עיצוב")
            .accessibilityIdentifier("lasso.style")
        ForEach(menu.keys, id: \.self) { key($0, words: words) }
        Menu {
            ForEach(menu.more, id: \.self) { action in
                Button(action.title, systemImage: action.icon) { menu.perform(action) }
            }
        } label: { mark("ellipsis", ToolWords.more, words: words) }
            .accessibilityLabel(ToolWords.more)
            .accessibilityIdentifier("lasso.more")
        key(.delete, words: words).padding(.leading, Self.apart)
    }

    private func key(_ action: LassoAction, words: Bool) -> some View {
        Button { menu.perform(action) } label: { mark(action.icon, action.title, words: words).foregroundStyle(action == .delete ? Color.danger : Color.text) }
            .buttonStyle(PressStyle())
            .accessibilityLabel(action.title)
            .accessibilityIdentifier("lasso.\(action)")
    }

    private func mark(_ icon: String, _ title: String, words: Bool) -> some View {
        VStack(spacing: Space.nudge) {
            Image(systemName: icon).font(.iconBar).frame(height: Size.iconColumn)
            if words { Text(title).font(.app(.small)).lineLimit(1).minimumScaleFactor(0.7) }
        }
        .frame(width: words ? Thing.barKey.width : Size.control, height: words ? Thing.barKey.height : Size.control)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var looks: some View {
        BarKey("חזרה", "chevron.right") { menu.shown = .keys }
            .accessibilityIdentifier("lasso.keys")
        ForEach(Array(ToolKind.penColours.enumerated()), id: \.offset) { index, colour in
            Button { menu.perform(.colour(colour)) } label: { Swatch(colour: Color(ink: menu.seen(colour))) }
                .buttonStyle(PressStyle())
                .accessibilityLabel("\(ToolWords.colour) \(index + 1)")
                .accessibilityIdentifier("lasso.colour.\(index)")
        }
        Button { menu.perform(.otherColour) } label: { PlusMark() }
            .buttonStyle(PressStyle())
            .accessibilityLabel(ToolWords.otherColour)
            .accessibilityIdentifier("lasso.colour.other")
        ForEach(ToolKind.ballPen.widths.indices, id: \.self) { index in
            let dot = WidthDots.dot(ToolKind.ballPen.widths[index], of: .ballPen)
            Button { menu.perform(.width(index)) } label: {
                Circle().fill(Color.text)
                    .frame(width: dot, height: dot)
                    .frame(width: Size.control, height: Size.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(LassoAction.width(index).title)
            .accessibilityIdentifier("lasso.width.\(index)")
        }
        Menu {
            ForEach(LineStyle.allCases, id: \.self) { line in Button(line.name) { menu.perform(.line(line)) } }
        } label: { Image(systemName: LassoAction.line(.solid).icon).modifier(BarKeyLook()) }
            .accessibilityLabel(ToolWords.line)
            .accessibilityIdentifier("lasso.line")
    }
}
