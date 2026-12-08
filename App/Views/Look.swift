import SwiftUI

extension Color {
    /// The dark blue of the lettering on a mark.
    static let ink = Color(red: 0.102, green: 0.102, blue: 0.192)
    /// The highlighter stroke behind the chosen one of several.
    static let marker = Color(red: 0.863, green: 0.996, blue: 0.329)
    /// The ground of a key that acts: dark blue, and white where the screen is dark.
    static let keyFill = Color(UIColor { $0.userInterfaceStyle == .dark ? .white : UIColor(red: 0.102, green: 0.102, blue: 0.192, alpha: 1) })
    /// The same stroke under a word: on a dark screen it is dimmed, so the light word over it still reads.
    static let underMarker = Color(UIColor { UIColor(red: 0.863, green: 0.996, blue: 0.329, alpha: $0.userInterfaceStyle == .dark ? 0.35 : 1) })
    /// For what can be taken back but is worth a second look: moving to the trash.
    static let caution = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.961, green: 0.620, blue: 0.043, alpha: 1) : UIColor(red: 0.478, green: 0.306, blue: 0, alpha: 1) })
    /// For what cannot be undone.
    static let danger = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 1, green: 0.55, blue: 0.5, alpha: 1) : UIColor(red: 0.663, green: 0.196, blue: 0.149, alpha: 1) })

    // The words: what is read first, what explains it, and what only accompanies.
    static let text = Color(UIColor.text)
    static let text2 = Color(UIColor.text2)
    static let text3 = Color(UIColor.text3)
    /// A line between two things, and the firmer one around a thing.
    static let hair = text.opacity(0.08)
    static let edge = text.opacity(0.13)
    /// The ground a page lies on.
    static let desk = Color(UIColor.desk)
    /// The ground of a bar beside the content: the library's side bar, the page strip.
    static let side = Color(UIColor.side)
    /// The ground of a field to type in, and of a small picture's box.
    static let field = Color(UIColor { $0.userInterfaceStyle == .dark ? .tertiarySystemBackground : UIColor(red: 0.953, green: 0.949, blue: 0.973, alpha: 1) })
    /// A word that is a key.
    static let link = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.749, green: 0.639, blue: 1, alpha: 1) : UIColor(red: 0.435, green: 0.133, blue: 0.827, alpha: 1) })
}

extension UIColor {
    static let text = UIColor { $0.userInterfaceStyle == .dark ? .label : UIColor(red: 0.078, green: 0.078, blue: 0.169, alpha: 1) }
    static let text2 = UIColor { $0.userInterfaceStyle == .dark ? .secondaryLabel : UIColor(red: 0.290, green: 0.275, blue: 0.408, alpha: 1) }
    static let text3 = UIColor { $0.userInterfaceStyle == .dark ? .secondaryLabel : UIColor(red: 0.380, green: 0.361, blue: 0.451, alpha: 1) }
    static let desk = UIColor { $0.userInterfaceStyle == .dark ? .secondarySystemBackground : UIColor(red: 0.925, green: 0.925, blue: 0.945, alpha: 1) }
    static let side = UIColor { $0.userInterfaceStyle == .dark ? .secondarySystemBackground : UIColor(red: 0.957, green: 0.953, blue: 0.973, alpha: 1) }
    /// The line around a page on the desk.
    static let pageEdge = UIColor { $0.userInterfaceStyle == .dark ? .separator : UIColor(red: 0.078, green: 0.078, blue: 0.169, alpha: 0.08) }
    static let edge = UIColor { $0.userInterfaceStyle == .dark ? .separator : UIColor(red: 0.078, green: 0.078, blue: 0.169, alpha: 0.13) }
}

extension UIFont {
    /// The file of the app's typeface that holds `weight`.
    static func appFontName(_ weight: UIFont.Weight) -> String {
        switch weight {
        case .medium: "Rubik-Medium"
        case .semibold: "Rubik-SemiBold"
        case .bold: "Rubik-Bold"
        default: "Rubik-Regular"
        }
    }

    /// The app's typeface at `size`, growing with the reader's text size; the system's where the file is missing.
    static func app(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont {
        let font = UIFont(name: appFontName(weight), size: size) ?? .systemFont(ofSize: size, weight: weight)
        return UIFontMetrics(forTextStyle: .body).scaledFont(for: font)
    }
}

extension Font {
    /// The app's typeface (the files in `App/Fonts`) at the size the design gives. It grows
    /// with the reader's text size, and falls back to the system's where the file is missing.
    static func app(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> Font {
        .custom(UIFont.appFontName(weight), size: size, relativeTo: .body)
    }

    /// A system picture drawn as large as the design's icon box of `box` points.
    static func icon(_ box: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: box * 0.86, weight: weight)
    }
}

/// The look of a key the app draws: filled for the one that acts, outlined for the others,
/// 44 points high. A modifier, so that a menu's label can wear it too.
struct KeyLook: ViewModifier {
    var filled = false
    var tint = Color.text
    /// As wide as there is room for.
    var wide = false

    func body(content: Content) -> some View {
        content
            .font(.app(15.5, filled ? .semibold : .medium))
            .foregroundStyle(filled ? Color(.systemBackground) : tint)
            .padding(.horizontal, 20)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: 44)
            .background(filled ? Color.keyFill : Color(.systemBackground), in: RoundedRectangle(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.text.opacity(filled ? 0 : 0.12)) }
            .contentShape(Rectangle())
    }
}

struct KeyStyle: ButtonStyle {
    var filled = false
    var tint = Color.text
    var wide = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(KeyLook(filled: filled, tint: tint, wide: wide))
            .opacity(configuration.isPressed ? 0.7 : isEnabled ? 1 : 0.4)
    }
}

/// A word that is a key: no box, the accent colour, 44 points to tap.
struct LinkLook: ViewModifier {
    var weight = UIFont.Weight.medium

    func body(content: Content) -> some View {
        content
            .font(.app(16, weight))
            .foregroundStyle(Color.link)
            .padding(.horizontal, 8)
            .modifier(TapTarget())
    }
}

extension View {
    /// For a screen shown over another (a sheet, a popover, a cover): what the screens under
    /// it were given by the app is handed on, and not left to the system to carry over.
    func presented(with store: NotebookStore, _ thumbnails: Thumbnails) -> some View {
        environment(store)
            .environment(thumbnails)
            .environment(\.layoutDirection, .rightToLeft)
            .environment(\.locale, Locale(identifier: "he"))
    }

    /// The chosen one of several wears a highlighter stroke low behind its word, as a marker
    /// drawn under it would. `size` is the word's type size.
    func marked(_ on: Bool, size: CGFloat = 16.5) -> some View {
        font(.app(size, on ? .medium : .regular))
            .foregroundStyle(Color.text)
            .padding(.horizontal, 1)
            .background(alignment: .bottom) {
                if on { Color.underMarker.frame(height: size * 0.42).padding(.bottom, size * 0.1) }
            }
    }
}

/// The bar at the head of a sheet the app draws: its name in the middle, and a key at either end.
struct SheetBar<Leading: View, Trailing: View>: View {
    let title: String
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(title).font(.app(17, .semibold)).foregroundStyle(Color.text)
                HStack {
                    leading
                    Spacer()
                    trailing
                }
            }
            .padding(.horizontal, 20)
            .frame(height: 60)
            Color.hair.frame(height: 1)
        }
    }
}

extension View {
    /// A sheet as wide as what it shows asks to be, and as tall too when `vertical`.
    @ViewBuilder func fittedSheet(vertical: Bool = true) -> some View {
        if #available(iOS 18.0, *) {
            presentationSizing(.form.fitted(horizontal: true, vertical: vertical))
        } else {
            self
        }
    }
}

/// Inside a button's label: the button answers a touch anywhere in 44 points by 44, not only
/// on its word or picture. A frame around the button itself would be room, not target.
struct TapTarget: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// The round mark on something that can be chosen: empty, or filled with a tick.
struct SelectionMark: View {
    let on: Bool

    var body: some View {
        ZStack {
            // A white ring keeps the mark clear of whatever page it sits on.
            Circle().fill(Color(.systemBackground)).padding(-2)
            Circle().fill(on ? Color.keyFill : Color(.systemBackground))
            Circle().strokeBorder(Color.text.opacity(on ? 0 : 0.22), lineWidth: 1.5)
            if on {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color(.systemBackground))
            }
        }
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }
}

/// A notebook that is being given a new name: which one, and the name as typed so far.
struct Renaming: Equatable {
    /// Nil when nobody asked.
    var notebook: UUID?
    var title = ""

    init() {}

    /// The field opens on the name the notebook has.
    init(_ notebook: Notebook) {
        (self.notebook, title) = (notebook.id, notebook.title)
    }
}

/// Asks for a notebook's new name.
struct RenameAlert: ViewModifier {
    @Environment(NotebookStore.self) private var store
    @Binding var renaming: Renaming
    /// Kept apart from `renaming.notebook`, which the alert clears as it closes.
    @State private var asked: UUID?

    func body(content: Content) -> some View {
        content
            .alert("שם המחברת", isPresented: Binding(get: { renaming.notebook != nil }, set: { if !$0 { renaming.notebook = nil } })) {
                TextField("שם", text: $renaming.title)
                Button("שמירה") {
                    // Read now: a copy taken earlier may have an older page list.
                    if var renamed = asked.flatMap({ store.notebook($0) }), !renaming.title.trimmingCharacters(in: .whitespaces).isEmpty {
                        renamed.title = renaming.title
                        store.update(renamed)
                    }
                }
                Button("ביטול", role: .cancel) {}
            }
            .onChange(of: renaming.notebook, initial: true) { _, id in
                if let id { asked = id }
            }
    }
}
