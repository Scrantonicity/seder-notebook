import SwiftUI

/// The look of a key the app draws: the subject's colour with white words for the one that acts, a
/// soft ground for the others, one corner for both, 44 points high. A modifier, so that a menu's label can wear it too.
struct KeyLook: ViewModifier {
    var filled = false
    var tint = Color.text
    /// As wide as there is room for.
    var wide = false
    @Environment(\.keyTone) private var keyTone

    func body(content: Content) -> some View {
        content
            .font(.app(.label, .medium))
            .foregroundStyle(filled ? .white : tint)
            .padding(.horizontal, Space.s5)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: Size.control)
            .background(filled ? keyTone : Color.field, in: RoundedRectangle(cornerRadius: Radius.key, style: .continuous))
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
            .scaleEffect(configuration.isPressed ? Motion.press : 1)
            .opacity(configuration.isPressed ? 0.8 : isEnabled ? 1 : 0.4)
            .animation(configuration.isPressed ? Motion.quick : Motion.give, value: configuration.isPressed)
    }
}

/// A key at the head of a sheet: a picture alone, the one that keeps what was done in the key's
/// colour. Its name is said, not written. On a grey sheet its ground is `raised`: white.
struct RoundKey: View {
    let title: String
    let icon: String
    var filled = false
    var raised = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.keyTone) private var keyTone

    init(_ title: String, _ icon: String, filled: Bool = false, raised: Bool = false, action: @escaping () -> Void) {
        (self.title, self.icon, self.filled, self.raised, self.action) = (title, icon, filled, raised, action)
    }

    var body: some View {
        Button(action: action) {
            Label(title, icon: icon)
                .labelStyle(.iconOnly)
                .font(.iconRow.weight(.medium))
                .foregroundStyle(filled ? .white : Color.icon)
                .frame(width: Size.control, height: Size.control)
                .background(filled ? keyTone : raised ? Color.box : Color.field, in: RoundedRectangle(cornerRadius: Radius.key, style: .continuous))
                .contentShape(Rectangle())
                .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(PressStyle(isKey: true))
    }
}

/// A picture and a word on a key; the picture alone where there is no room for the word.
struct KeyWords: View {
    let title: String
    let icon: String
    var wordless = false

    var body: some View {
        if wordless { Label(title, icon: icon).labelStyle(.iconOnly) } else { Label(title, icon: icon).lineLimit(1) }
    }
}

/// The bar that floats over what was chosen, with what can be done to it.
struct ActionBar: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(Space.s2)
            .modifier(FloatBox())
    }
}

/// A key of that bar: a picture and a word, or where there is no room for words the picture alone.
struct ActionLabel: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    let icon: String
    var tint = Color.text
    var wordless = false

    var body: some View {
        HStack(spacing: Space.s2) {
            Image(icon: icon).font(.iconRow)
            if !wordless { Text(title).lineLimit(1) }
        }
        .font(.app(.label, .medium))
        .foregroundStyle(tint)
        .padding(.horizontal, wordless ? Space.s4 : Space.s5)
        .frame(minHeight: Size.field)
        .contentShape(Rectangle())
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
    }
}

/// The name of a group of choices in a sheet.
struct FormLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.app(.note, .medium)).foregroundStyle(Color.text2).accessibilityAddTraits(.isHeader) }
}

/// The field that finds notebooks, and templates.
struct SearchField: View {
    @Binding var query: String
    var hint = "חיפוש לפי שם או נושא"
    /// Whose field it is, for the tests.
    var name = "library"
    /// The keyboard comes with it.
    var typesAtOnce = false
    @FocusState private var isTyping: Bool

    var body: some View {
        HStack(spacing: Space.s2) {
            Image(icon: "magnifyingglass").font(.iconRow).foregroundStyle(Color.text3)
            // The words that say what the field is for are drawn here: the system's own
            // do not always start at the side the typing starts at.
            TextField("", text: $query)
                .focused($isTyping)
                .font(.app(.body))
                .foregroundStyle(Color.text)
                .multilineTextAlignment(.leading)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .background(alignment: .leading) {
                    if query.isEmpty { Text(hint).font(.app(.body)).foregroundStyle(Color.text3).accessibilityHidden(true) }
                }
                .accessibilityLabel(hint)
                .accessibilityIdentifier("\(name).search")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Label("ניקוי החיפוש", icon: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .font(.iconRow)
                        .foregroundStyle(Color.text3)
                        .modifier(TapTarget())
                }
                .accessibilityIdentifier("\(name).clearSearch")
            }
        }
        .padding(.leading, Space.s3)
        .padding(.trailing, query.isEmpty ? Space.s3 : 0)
        .frame(maxWidth: LibraryGrid.search, minHeight: Size.control)
        .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key, style: .continuous))
        // The whole of it is the field, and not only the line the words stand on.
        .contentShape(Rectangle())
        .onTapGesture { isTyping = true }
        .onAppear { if typesAtOnce { isTyping = true } }
    }
}

/// A few words side by side in one soft box, and the chosen one on a white key that slides to it.
struct ChoiceRow<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var choice: Value
    @Namespace private var places

    init(options: [(Value, String)], choice: Binding<Value>) {
        self.options = options.map { (value: $0.0, title: $0.1) }
        _choice = choice
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let chosen = option.value == choice
                Button { choice = option.value } label: {
                    Text(option.title)
                        .font(.app(.label, .medium))
                        .foregroundStyle(chosen ? Color.text : Color.text2)
                        .padding(.horizontal, Space.s2)
                        .frame(maxWidth: .infinity, minHeight: Size.control)
                        .background {
                            if chosen {
                                RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
                                    .fill(Color.box)
                                    .modifier(Lifted(high: false))
                                    .matchedGeometryEffect(id: Motion.isStill ? option.title : "", in: places)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(Space.s1)
        .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key, style: .continuous))
        .animation(Motion.move, value: choice)
    }
}

/// One of a few lines to choose from, with a mark at its start and what it comes to at its end.
struct ChoiceLine: View {
    let title: String
    var detail: String?
    let chosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: Space.s4) {
                SelectionMark(on: chosen)
                Text(title).font(.app(.body)).foregroundStyle(Color.text).multilineTextAlignment(.leading)
                Spacer(minLength: Space.s2)
                if let detail { Text(detail).font(.app(.note)).foregroundStyle(Color.text2).monospacedDigit() }
            }
            .frame(minHeight: Size.field)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// A word that is a key: no box, dark and a little heavier than the words around it, 44 points to tap.
struct LinkLook: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.app(.body, .medium))
            .foregroundStyle(Color.link)
            .padding(.horizontal, Space.s2)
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
            .presentationCornerRadius(Radius.sheet)
            // The system's glass lets the ink behind a popover show through its words.
            .presentationBackground(Color.box)
    }

    /// A field to type in on a white sheet: a line around it, blue while it is typed in.
    func outlined(isTyping: Bool) -> some View {
        padding(.horizontal, Space.s4)
            .frame(minHeight: Size.field)
            .background {
                RoundedRectangle(cornerRadius: Radius.key, style: .continuous)
                    .strokeBorder(isTyping ? Color.accent : Color.hair, lineWidth: isTyping ? Size.ring : Size.hair)
            }
            .contentShape(Rectangle())
    }

    /// The one current thing wears a highlighter stroke low behind its word, as a marker drawn
    /// under it would: the page on screen in the strip.
    func marked(_ on: Bool, _ step: TextStep = .body) -> some View {
        font(.app(step, on ? .medium : .regular))
            .foregroundStyle(Color.text)
            .padding(.horizontal, Space.nudge)
            .background(alignment: .bottom) {
                if on { Color.marker.frame(height: Space.s2).padding(.bottom, Space.nudge) }
            }
    }
}

/// The bar at the head of a sheet the app draws: its name in the middle, and a key at either end.
struct SheetBar<Leading: View, Trailing: View>: View {
    let title: String
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        ZStack {
            Text(title)
                .font(.appTitle(.heading))
                .foregroundStyle(Color.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, Size.head) // never under the keys
                .accessibilityAddTraits(.isHeader)
            HStack {
                leading
                Spacer()
                trailing
            }
        }
        .padding(.horizontal, Space.s4)
        .frame(height: Size.head)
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
            .frame(minWidth: Size.control, minHeight: Size.control)
            .contentShape(Rectangle())
    }
}

/// The round mark on something that can be chosen: empty, or filled with a tick.
struct SelectionMark: View {
    let on: Bool

    var body: some View {
        ZStack {
            // A white ring keeps the mark clear of whatever page it sits on.
            Circle().fill(Color.box).padding(-Space.nudge)
            Circle().fill(on ? Color.mark : Color.box)
            Circle().strokeBorder(Color.text.opacity(on ? 0 : 0.22), lineWidth: Size.ring)
            if on {
                Image(icon: "checkmark")
                    .font(.iconSmall)
                    .foregroundStyle(.white)
            }
        }
        .frame(width: Size.mark, height: Size.mark)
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

extension View {
    /// A sheet as large as a page, for what needs the room; the system's own is smaller since iPadOS 18.
    @ViewBuilder func pageSheet() -> some View {
        if #available(iOS 18.0, *) { presentationSizing(.page) } else { self }
    }
}

// MARK: - A card that opens into its screen

extension View {
    /// The place that a screen grows out of, and goes back into.
    @ViewBuilder func opens(_ id: UUID, in space: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            matchedTransitionSource(id: id, in: space) {
                $0.clipShape(RoundedRectangle(cornerRadius: Radius.surface, style: .continuous))
            }
        } else { self }
    }

    /// The screen that grows out of the card of `id`. Before iOS 18 it is pushed, and so it is when
    /// `grows` is false, for who asked for less motion.
    @ViewBuilder func opened(from id: UUID, in space: Namespace.ID, grows: Bool) -> some View {
        if #available(iOS 18.0, *), grows {
            navigationTransition(.zoom(sourceID: id, in: space)).background(StaysOpen())
        } else { self }
    }
}

/// A screen that grew out of a card can by itself be pulled down, or pinched, back into it. Over
/// paper those are a stroke and a zoom, so here only the key goes back.
private struct StaysOpen: UIViewRepresentable {
    func makeUIView(context: Context) -> Quiet { Quiet() }
    func updateUIView(_ view: Quiet, context: Context) { view.hush() }

    final class Quiet: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            hush()
            // The system adds them as the screen arrives, which can be after this.
            Task { [weak self] in
                for wait in [0.1, 0.5, 1] {
                    try? await Task.sleep(for: .seconds(wait))
                    self?.hush()
                }
            }
        }

        func hush() {
            for view in sequence(first: self as UIView, next: { $0.superview }) {
                for gesture in view.gestureRecognizers ?? [] where gesture.name?.contains("ZoomInteractiveDismiss") == true {
                    gesture.isEnabled = false
                }
            }
        }
    }
}

/// The keys of a notebook, and of every sheet over it, wear the colour of its subject. Looked up when
/// it opens and when the subjects change, not with every stroke that is saved.
struct SubjectKeys: ViewModifier {
    let notebook: UUID
    @Environment(NotebookStore.self) private var store
    @State private var tone = Color.keyFill

    func body(content: Content) -> some View {
        content
            .environment(\.keyTone, tone)
            .onChange(of: store.subjects, initial: true) { look() }
            .onChange(of: notebook) { look() }
    }

    private func look() {
        tone = store.notebook(notebook).flatMap { Library.subject(of: $0, in: store.subjects) }.map { Color($0.tones.key) } ?? .keyFill
    }
}
