import SwiftUI

/// What can be done with all that a lasso went around. Each is one step back.
enum LassoAction: Hashable {
    case duplicate, cut, copy, picture, group, ungroup, delete
    case front, forwards, backwards, back, flipAcross, flipDown, lock, sticker
    /// The writing in it becomes typed letters, a formula or a graph.
    case words
    /// The tremor taken out of its lines, once more each time.
    case steady
    /// `width`: how far from the thinnest to the thickest its tool has, from 0 to 1.
    case colour([CGFloat]), otherColour, width(Double), line(LineStyle), pattern(TapeBody.Pattern)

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
        case .sticker: "מדבקה"
        case .words: "המרה"
        case .steady: "החלקת הקווים"
        case .colour: ToolWords.colour
        case .otherColour: ToolWords.otherColour
        case .width: ToolWords.width
        case .line(let line): line.name
        case .pattern(let pattern): pattern.name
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
        case .words: "text.viewfinder"
        case .steady: "scribble"
        case .colour, .otherColour: "paintpalette"
        case .width, .line: "lineweight"
        case .pattern: "checkerboard.rectangle"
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
    var hasInk = false
    var hasTape = false
    /// How wide the first line in it is, as `LassoAction.width` says it.
    var width = 0.0
    /// The pens' colours as they are seen on the page's paper.
    var seen: ([CGFloat]) -> [CGFloat] = { $0 }
    @ObservationIgnored var perform: (LassoAction) -> Void = { _ in }
    @ObservationIgnored var changed: () -> Void = {}

    var keys: [LassoAction] { [.duplicate, .cut, .copy] + (hasInk ? [.words] : []) + (isGroup ? [.ungroup] : groups ? [.group] : []) + [.sticker] }
    var more: [LassoAction] { [.front] + (hasThings ? [.forwards, .backwards] : []) + [.back, .flipAcross, .flipDown] + (hasThings ? [.lock] : []) + [.picture] }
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
        LassoWidth(menu: menu)
        Menu {
            ForEach(LineStyle.allCases, id: \.self) { line in Button(line.name) { menu.perform(.line(line)) } }
            if menu.hasInk { Button(LassoAction.steady.title, systemImage: LassoAction.steady.icon) { menu.perform(.steady) } }
            if menu.hasTape {
                Menu(ToolWords.pattern) {
                    ForEach(TapeBody.Pattern.allCases, id: \.self) { pattern in Button(pattern.name) { menu.perform(.pattern(pattern)) } }
                }
            }
        } label: { Image(systemName: LassoAction.line(.solid).icon).modifier(BarKeyLook()) }
            .accessibilityLabel(ToolWords.line)
            .accessibilityIdentifier("lasso.line")
    }
}

/// Any width for all of the lines, from the thinnest their tools have to the thickest. They
/// change when the finger lifts, as one step to take back.
private struct LassoWidth: View {
    let menu: LassoMenu
    @State private var share = 0.0

    var body: some View {
        Slider(value: $share, in: 0...1) { isMoving in
            if !isMoving { menu.perform(.width(share)) }
        }
        .tint(.accent)
        .frame(width: 3 * Size.control - 2 * Space.s2, height: Size.control)
        .padding(.horizontal, Space.s2)
        .onChange(of: menu.width, initial: true) { share = menu.width }
        .accessibilityLabel(ToolWords.width)
        .accessibilityIdentifier("lasso.width")
    }
}
