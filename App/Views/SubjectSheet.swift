import SwiftUI

/// How a subject is told apart: its small picture, or a dot of its colour.
struct SubjectMark: View {
    let subject: Subject
    var dot = Size.subjectDot

    var body: some View {
        Group {
            if let emoji = subject.emoji {
                Text(emoji).font(.app(.body))
            } else {
                Circle().fill(Color.subject(subject.colour, shade: subject.shade)).frame(width: dot, height: dot)
            }
        }
        .accessibilityHidden(true)
    }
}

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
        Button("עריכה", systemImage: "pencil") { acts.edit(subject) }
        if store.chain(to: subject.id).count < Library.levels {
            Button("נושא חדש בתוכו", systemImage: "folder.badge.plus") { acts.add(subject.id) }
        }
        let paths = Library.paths(store.subjects)
        let places = Library.tree(store.subjects).map(\.subject).filter { $0.id != subject.parent && Library.canMove(subject.id, into: $0.id, store.subjects) }
        if !places.isEmpty || subject.parent != nil {
            Menu {
                if subject.parent != nil { Button("מחוץ לכל הנושאים", systemImage: "tray") { move(nil) } }
                ForEach(places) { place in
                    Button { move(place.id) } label: {
                        Label { Text(paths[place.id] ?? place.name) } icon: { ColourDot.image(place.colour, shade: place.shade, emoji: place.emoji) }
                    }
                }
            } label: {
                Label("העברה לתוך נושא", systemImage: "folder")
            }
        }
        if store.subjects.count > 1 {
            Button("סידור הנושאים לפי א״ב", systemImage: "arrow.up.arrow.down") { store.sortSubjects() }
        }
        if store.locks.isOn(subject.id) {
            Button("הסרת הנעילה", systemImage: "lock.open") { acts.unlocked([], [subject.id]) { acts.removeLock(subject.id) } }
        } else {
            Button("נעילה", systemImage: "lock") { acts.lock(.subject(subject.id)) }
        }
        Button("מחיקה", systemImage: "trash", role: .destructive) {
            acts.unlocked([], Array(Library.inside(subject.id, store.subjects))) { deleting = subject.id }
        }
    }

    private func move(_ place: UUID?) {
        acts.unlocked([], [subject.id]) { store.moveSubject(subject.id, into: place) }
    }
}

/// A subject inside the one on screen: a tap opens it, and notebooks let go on it go into it.
struct SubjectTile: View {
    @Environment(NotebookStore.self) private var store
    let subject: Subject
    let acts: SubjectActs
    @Binding var deleting: UUID?
    let open: () -> Void
    @State private var isTarget = false

    var body: some View {
        let count = Library.notebooks(store.notebooks, on: .subject(subject.id), subjects: store.subjects).count
        Button(action: open) {
            HStack(spacing: Space.s3) {
                SubjectMark(subject: subject)
                Text(subject.name).font(.app(.body, .medium)).foregroundStyle(Color.text).lineLimit(1)
                if store.locks.isOn(subject.id) { Image(systemName: "lock").font(.iconTiny).foregroundStyle(Color.text3).accessibilityLabel("נעול") }
                Spacer(minLength: 0)
                Text("\(count)").font(.app(.label)).foregroundStyle(Color.text3).monospacedDigit()
            }
            .padding(.horizontal, Space.s4)
            .frame(minHeight: Size.field)
            .background(isTarget ? Color.landing : Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onDrop(of: [NotebookDrag.type], isTargeted: $isTarget) { providers in
            NotebookDrag.take(providers) { ids in acts.unlocked(ids, []) { store.setSubject(subject.id, notebooks: ids) } }
        }
        .contextMenu { SubjectMenu(store: store, subject: subject, acts: acts, deleting: $deleting) }
        .modifier(SubjectDeletion(subject: subject, asked: $deleting))
        .accessibilityLabel("נושא: \(subject.name) · \(Words.notebooks(count))")
        .accessibilityIdentifier("library.innerSubject")
    }
}

/// A subject's name, and its colour or small picture.
struct SubjectSheet: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let subject: Subject
    @State private var name: String
    @State private var colour: String?
    @State private var shade: Int?
    @State private var emoji: String
    @State private var byPicture: Bool

    init(subject: Subject) {
        self.subject = subject
        _name = State(initialValue: subject.name)
        _colour = State(initialValue: subject.colour)
        _shade = State(initialValue: subject.shade)
        _emoji = State(initialValue: subject.emoji ?? "")
        _byPicture = State(initialValue: subject.emoji != nil)
    }

    private static let pictures = ["📚", "📐", "📏", "🧮", "📊", "📈", "🧪", "🔬", "🧬", "⚛️", "🔭", "🩺", "🧠", "⚖️",
                                   "💻", "⚙️", "🏛️", "🌍", "📜", "✍️", "🎨", "🎵", "🎬", "🏃", "💡", "⭐️", "📌", "🗂️"]
    private static let columns = Array(repeating: GridItem(.flexible(minimum: Size.control), spacing: 0), count: Shade.steps)

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "עריכת נושא") {
                Button { dismiss() } label: { Text("ביטול").modifier(LinkLook()) }
            } trailing: {
                Button(action: save) { Text("שמירה").modifier(LinkLook()) }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (byPicture && emoji.isEmpty))
                    .accessibilityIdentifier("subject.save")
            }
            ScrollView {
                VStack(spacing: Space.s4) {
                    HStack(spacing: Space.s3) {
                        SubjectMark(subject: shown).frame(width: Size.iconColumn)
                        TextField("שם", text: $name).accessibilityIdentifier("subject.name")
                    }
                    .padding(.horizontal, Space.s4)
                    .frame(minHeight: Size.field)
                    .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
                    Picker("סימון", selection: $byPicture) {
                        Text("צבע").tag(false)
                        Text("אימוג׳י").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if byPicture { pictures } else { shades }
                }
                .font(.app(.body))
                .padding(Space.s5)
            }
        }
        .frame(idealWidth: 420, idealHeight: 640)
        .fittedSheet()
    }

    private var shades: some View {
        LazyVGrid(columns: Self.columns, spacing: 0) {
            ForEach(Shade.all, id: \.self) { one in
                Button { shade = one } label: {
                    Circle().fill(Color.subject(nil, shade: one))
                        .padding(Space.s2)
                        .overlay { if shade == one { Circle().strokeBorder(Color.text, lineWidth: Size.ring) } }
                        .frame(width: Size.control, height: Size.control)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(Shade.title(one))
                .accessibilityAddTraits(shade == one ? .isSelected : [])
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
                    .buttonStyle(PressStyle())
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

    /// The subject as it will be.
    private var shown: Subject {
        var shown = subject
        (shown.colour, shown.shade, shown.emoji) = (colour, shade, byPicture && !emoji.isEmpty ? emoji : nil)
        return shown
    }

    private func save() {
        store.renameSubject(subject.id, to: name)
        // An earlier build shows the nearest of its own colours.
        let named = shade.flatMap { Shade.all.contains($0) ? Shade.stored($0) : nil }
        store.setSubjectColour(shade == nil ? colour : named, shade: shade, emoji: byPicture ? emoji : nil, subject: subject.id)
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
