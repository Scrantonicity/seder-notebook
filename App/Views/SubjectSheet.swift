import SwiftUI

/// What the library does for a subject, wherever the subject is shown.
struct SubjectActs {
    /// Its name and look.
    let edit: (Subject) -> Void
    /// A new subject inside it.
    let add: (UUID) -> Void
    /// Does something to notebooks and subjects after the password, when any of them is locked.
    let unlocked: ([UUID], [UUID], @escaping () -> Void) -> Void
    let lock: (LockTarget) -> Void
    let removeLock: (UUID) -> Void
}

/// What a long press on a subject offers. It is given the store, since a menu is not drawn where
/// it is written.
struct SubjectMenu: View {
    let store: NotebookStore
    let subject: Subject
    let acts: SubjectActs
    @Binding var deleting: UUID?

    var body: some View {
        Button("עריכה", icon: "pencil") { acts.edit(subject) }
        if store.chain(to: subject.id).count < Library.levels {
            Button("נושא חדש בתוכו", icon: "folder.badge.plus") { acts.add(subject.id) }
        }
        let paths = Library.paths(store.subjects)
        let places = Library.tree(store.subjects).map(\.subject).filter { $0.id != subject.parent && Library.canMove(subject.id, into: $0.id, store.subjects) }
        if !places.isEmpty || subject.parent != nil {
            Menu {
                if subject.parent != nil { Button("מחוץ לכל הנושאים", icon: "tray") { move(nil) } }
                ForEach(places) { place in
                    Button { move(place.id) } label: {
                        Label { Text(paths[place.id] ?? place.name) } icon: { ColourDot.image(place.colour, shade: place.shade, emoji: place.emoji) }
                    }
                }
            } label: {
                Label("העברה לתוך נושא", icon: "folder")
            }
        }
        if store.subjects.count > 1 {
            Button("סידור הנושאים לפי א״ב", icon: "arrow.up.arrow.down") { store.sortSubjects() }
        }
        if store.locks.isOn(subject.id) {
            Button("הסרת הנעילה", icon: "lock.open") { acts.unlocked([], [subject.id]) { acts.removeLock(subject.id) } }
        } else {
            Button("נעילה", icon: "lock") { acts.lock(.subject(subject.id)) }
        }
        Button("מחיקה", icon: "trash", role: .destructive) {
            acts.unlocked([], Array(Library.inside(subject.id, store.subjects))) { deleting = subject.id }
        }
    }

    private func move(_ place: UUID?) {
        acts.unlocked([], [subject.id]) { store.moveSubject(subject.id, into: place) }
    }
}

/// A subject's name with its colour beside it, and the colours under it. For a subject that is
/// already there also every shade, and small pictures in place of a colour, one key further in.
struct SubjectSheet: View {
    @Environment(\.dismiss) private var dismiss
    /// The window is, as the screen under the sheet says it: inside a sheet the iPad calls every width narrow.
    private let isNarrow: Bool
    private let title: String
    private let offersMore: Bool
    private let save: (Subject) -> Void
    /// The subject as it will be.
    @State private var shown: Subject
    @State private var more: Bool
    @State private var byPicture: Bool
    /// A picture that is typed or chosen; kept while the colours are looked at.
    @State private var emoji: String
    @FocusState private var isTyping: Bool
    /// How tall what it holds is.
    @State private var tall: CGFloat = 480

    /// Changes a subject.
    init(subject: Subject, more: Bool = false, isNarrow: Bool, save: @escaping (Subject) -> Void) {
        (title, offersMore, self.isNarrow, self.save) = ("עריכת נושא", true, isNarrow, save)
        _shown = State(initialValue: subject)
        _emoji = State(initialValue: subject.emoji ?? "")
        _byPicture = State(initialValue: subject.emoji != nil)
        // What it has now is in sight.
        _more = State(initialValue: more || subject.emoji != nil || subject.shade.map { !Shade.patches.contains($0) } ?? false)
    }

    /// Makes one.
    init(newAfter subjects: [Subject], isNarrow: Bool, save: @escaping (Subject) -> Void) {
        (title, offersMore, self.isNarrow, self.save) = ("נושא חדש", false, isNarrow, save)
        let colour = Library.nextColour(after: subjects)
        var fresh = Subject(id: UUID(), name: "", colour: colour, created: .now)
        fresh.shade = Shade.vivid.first { Shade.stored($0) == colour }
        _shown = State(initialValue: fresh)
        _emoji = State(initialValue: "")
        _byPicture = State(initialValue: false)
        _more = State(initialValue: false)
    }

    private static let pictures = ["📚", "📐", "📏", "🧮", "📊", "📈", "🧪", "🔬", "🧬", "⚛️", "🔭", "🩺", "🧠", "⚖️",
                                   "💻", "⚙️", "🏛️", "🌍", "📜", "✍️", "🎨", "🎵", "🎬", "🏃", "💡", "⭐️", "📌", "🗂️"]
    private static let columns = Array(repeating: GridItem(.flexible(minimum: Size.control), spacing: 0), count: Shade.steps)
    private static let patchColumns = Array(repeating: GridItem(.flexible(minimum: Size.patch), spacing: 0), count: Shade.vivid.count)

    private var isReady: Bool { !shown.name.trimmingCharacters(in: .whitespaces).isEmpty && !(byPicture && emoji.isEmpty) }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: title) {
                RoundKey("ביטול", "xmark") { dismiss() }
            } trailing: {
                RoundKey("שמירה", "checkmark", filled: true, action: finish)
                    .disabled(!isReady)
                    .accessibilityIdentifier("subject.save")
            }
            // As tall as what it holds; while the keyboard leaves less room, it scrolls.
            ScrollView {
                content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(idealHeight: tall, maxHeight: isNarrow ? .infinity : tall)
        }
        .animation(Motion.calm, value: more)
        .frame(idealWidth: Size.smallSheet)
        .frame(maxHeight: isNarrow ? .infinity : nil, alignment: .top)
        .background(Color.box)
        .fittedSheet()
        // In a narrow window the sheet comes from the bottom, and is no taller than it has to be.
        .presentationDetents(isNarrow && !more ? [.medium, .large] : [.large])
        .task { if !offersMore { isTyping = true } }
    }

    private var content: some View {
        VStack(spacing: Space.s5) {
            // The folder as it will stand in the library: the drawing follows the name as it is typed.
            CourseFolder(subject: marked)
                .frame(width: isNarrow ? Size.folder : Size.folderLarge)
                .padding(.bottom, Space.s1)
            HStack(spacing: Space.s3) {
                TextField("שם הנושא", text: $shown.name)
                    .focused($isTyping)
                    .submitLabel(.done)
                    .onSubmit { if isReady { finish() } }
                    .accessibilityIdentifier("subject.name")
                    // An empty field has its caret at the side of the keyboard's language unless the side is
                    // said, and only a side that is not the layout's own counts as said.
                    .multilineTextAlignment(.trailing)
                    .environment(\.layoutDirection, .leftToRight)
            }
            .outlined(isTyping: isTyping)
            .onTapGesture { isTyping = true }
            if more {
                Picker("סימון", selection: $byPicture) {
                    Text("צבע").tag(false)
                    Text("אימוג׳י").tag(true)
                }
                .pickerStyle(.segmented)
                if byPicture { pictures } else { grid(Array(Shade.all), Self.columns) }
            } else {
                grid(Shade.patches, Self.patchColumns)
                if offersMore {
                    Button { more = true } label: { Text("עוד צבעים ואימוג׳י").modifier(LinkLook()) }
                        .buttonStyle(PressStyle())
                        .accessibilityIdentifier("subject.more")
                }
            }
        }
        .font(.app(.body))
        .padding(.horizontal, Space.s6)
        .padding(.top, Space.s2)
        .padding(.bottom, Space.s5)
    }

    private func grid(_ shades: [Int], _ columns: [GridItem]) -> some View {
        LazyVGrid(columns: columns, spacing: Space.nudge) {
            ForEach(shades, id: \.self) { one in
                let isOn = shown.shade == one
                Button { shown.shade = one } label: {
                    Circle().fill(Color.subject(nil, shade: one))
                        .frame(width: Size.patch, height: Size.patch)
                        .scaleEffect(isOn ? 0.76 : 1)
                        .overlay { Circle().strokeBorder(Color.accent, lineWidth: Size.ring).opacity(isOn ? 1 : 0) }
                        .frame(maxWidth: .infinity, minHeight: Size.control)
                        .contentShape(Rectangle())
                        .animation(Motion.give, value: isOn)
                }
                .buttonStyle(PressStyle(isKey: true))
                .accessibilityLabel(Shade.title(one))
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private var pictures: some View {
        VStack(spacing: Space.s4) {
            LazyVGrid(columns: Self.columns, spacing: 0) {
                ForEach(Self.pictures, id: \.self) { one in
                    Button { emoji = one } label: {
                        Text(one).font(.appTitle(.heading))
                            .frame(width: Size.control, height: Size.control)
                            .background(emoji == one ? Color.landing : .clear, in: RoundedRectangle(cornerRadius: Radius.key))
                    }
                    .buttonStyle(PressStyle(isKey: true))
                    .accessibilityAddTraits(emoji == one ? .isSelected : [])
                }
            }
            // Any other, from the emoji keyboard: the last one typed is the one that is kept.
            TextField("אימוג׳י אחר, מהמקלדת", text: Binding(get: { Self.pictures.contains(emoji) ? "" : emoji }, set: { typed in
                if let last = typed.last(where: \.isPicture) { emoji = String(last) }
            }))
            .padding(.horizontal, Space.s4)
            .frame(minHeight: Size.field)
            .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
        }
    }

    /// The subject with the picture, while pictures are what is chosen from.
    private var marked: Subject {
        var marked = shown
        marked.emoji = byPicture && !emoji.isEmpty ? emoji : nil
        // An earlier build shows the nearest of its own colours.
        if let shade = shown.shade, Shade.has(shade) { marked.colour = Shade.stored(shade) }
        return marked
    }

    private func finish() {
        save(marked)
        dismiss()
    }
}

private extension Character {
    /// An emoji, and not a digit or a sign that can also be drawn as one.
    var isPicture: Bool {
        guard let first = unicodeScalars.first, first.properties.isEmoji else { return false }
        return first.properties.isEmojiPresentation || unicodeScalars.count > 1
    }
}
