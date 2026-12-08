import SwiftUI

extension Color {
    /// The dark blue of the lettering on a mark.
    static let ink = Color(red: 0.102, green: 0.102, blue: 0.192)
    /// The highlighter stroke behind the chosen one of several.
    static let marker = Color(red: 0.851, green: 0.976, blue: 0.392)
    /// The ground of a key that acts: dark blue, and white where the screen is dark.
    static let keyFill = Color(UIColor { $0.userInterfaceStyle == .dark ? .white : UIColor(red: 0.102, green: 0.102, blue: 0.192, alpha: 1) })
    /// For what cannot be undone.
    static let danger = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 1, green: 0.55, blue: 0.5, alpha: 1) : UIColor(red: 0.69, green: 0.165, blue: 0.133, alpha: 1) })
}

/// The look of a key the app draws: filled for the one that acts, outlined for the others,
/// 44 points high. A modifier, so that a menu's label can wear it too.
struct KeyLook: ViewModifier {
    var filled = false
    var tint = Color.primary
    /// As wide as there is room for.
    var wide = false

    func body(content: Content) -> some View {
        content
            .font(.body.weight(.semibold))
            .foregroundStyle(filled ? Color(.systemBackground) : tint)
            .padding(.horizontal, 18)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: 44)
            .background(filled ? Color.keyFill : Color(.systemBackground), in: RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(filled ? 0 : 0.15)) }
            .contentShape(Rectangle())
    }
}

struct KeyStyle: ButtonStyle {
    var filled = false
    var tint = Color.primary
    var wide = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(KeyLook(filled: filled, tint: tint, wide: wide))
            .opacity(configuration.isPressed ? 0.7 : isEnabled ? 1 : 0.4)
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

    /// The chosen one of several wears a highlighter stroke behind its word.
    func marked(_ on: Bool) -> some View {
        fontWeight(on ? .semibold : .regular)
            .foregroundStyle(on ? Color.ink : Color.primary)
            .padding(.horizontal, 4)
            .background(on ? Color.marker : .clear)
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
            Circle().fill(on ? Color.keyFill : Color(.systemBackground))
            Circle().strokeBorder(Color.primary.opacity(on ? 0 : 0.2), lineWidth: 1.5)
            if on {
                Image(systemName: "checkmark")
                    .font(.footnote.weight(.bold))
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
