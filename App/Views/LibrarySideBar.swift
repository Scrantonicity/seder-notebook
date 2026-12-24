import SwiftUI
import UniformTypeIdentifiers

/// The library's side bar: the settings alone at its top, the field that finds, every notebook, and
/// the subjects in the student's order.
struct LibrarySideBar: View {
    @Environment(NotebookStore.self) private var store
    let rows: [Library.Row]
    /// Between everything and the subjects: opened last, favourites.
    let quick: [Library.Row]
    let shelf: Library.Shelf
    let inTrash: Bool
    @Binding var query: String
    @Binding var naming: SubjectNaming
    let acts: SubjectActs
    let show: (Library.Shelf) -> Void
    let openSettings: () -> Void
    /// The subject the student asked to delete, while they are asked whether to.
    @State private var deleting: UUID?
    /// The subject whose row something dragged is over, and the subject that is dragged.
    @State private var target: UUID?
    @State private var dragged: UUID?
    /// The subjects whose own subjects are not listed, by their ids.
    @AppStorage("library.closedSubjects") private var closed = ""
    @Namespace private var places

    var body: some View {
        let tree = Library.tree(store.subjects, closed: Set(Library.notebooks(inDrag: closed)))
        let subjects = tree.compactMap { branch in rows.first { $0.shelf == .subject(branch.id) }.map { (branch: branch, row: $0) } }
        let top = rows.filter { $0.shelf == .all } + quick
        VStack(alignment: .leading, spacing: 0) {
            Button(action: openSettings) {
                Image(systemName: "gearshape").font(.iconBar).foregroundStyle(Color.icon).modifier(TapTarget())
            }
            .buttonStyle(PressStyle(isKey: true))
            .accessibilityLabel("הגדרות")
            .accessibilityIdentifier("sideBar.settings")
            .padding(.leading, Space.s1)
            SearchField(query: $query, hint: "חיפוש", isOnSide: true)
                .padding(.horizontal, Space.s4)
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s1) {
                    ForEach(top) { shelfRow($0, .icon($0.shelf == .all ? "book.closed" : $0.shelf == .pinned ? "star" : "clock")) }
                    heading
                    ForEach(subjects, id: \.branch.id) { subject in
                        subjectRow(subject.branch, subject.row, among: tree.map(\.subject)).transition(Motion.grown)
                    }
                }
                .background { ground(in: top.map(\.shelf) + subjects.map(\.row.shelf)) }
                .animation(Motion.move, value: tree.map(\.id))
                .padding(.horizontal, Space.s4)
                .padding(.vertical, Space.s4)
            }
            .scrollBounceBehavior(.basedOnSize)
            SaveLine()
                .padding(.horizontal, Space.s6)
                .padding(.vertical, Space.s3)
        }
        .padding(.top, Space.s1)
        .frame(maxHeight: .infinity)
        .background(Color.side.ignoresSafeArea())
    }

    /// The one ground behind the shelf that is shown. It slides from row to row; without motion it
    /// goes out in one row and comes in in the other.
    @ViewBuilder private func ground(in shelves: [Library.Shelf]) -> some View {
        ZStack {
            if !inTrash, shelves.contains(shelf) {
                RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                    .fill(Color.chosen)
                    .matchedGeometryEffect(id: shelf, in: places, isSource: false)
                    .id(Motion.isStill ? AnyHashable(shelf) : AnyHashable(true))
                    .transition(.opacity)
            }
        }
        .animation(Motion.move, value: shelf)
    }

    private var heading: some View {
        HStack(spacing: 0) {
            Text("נושאים")
                .font(.app(.note, .medium))
                .foregroundStyle(Color.text2)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Space.s2)
            Button { naming = SubjectNaming(open: true) } label: {
                Image(systemName: "plus").font(.iconRow).foregroundStyle(Color.icon).modifier(TapTarget())
            }
            .buttonStyle(PressStyle(isKey: true))
            .accessibilityLabel("נושא חדש")
            .accessibilityIdentifier("sideBar.addSubject")
        }
        .padding(.leading, Space.s3)
        .padding(.top, Space.s2)
    }

    /// What stands at the start of a side-bar row: a picture, or the dot of a subject's colour.
    private enum SideMark {
        case icon(String)
        case subject(Subject)
    }

    /// A subject, its long press, and the key that lists the subjects in it. Notebooks let go on it
    /// go under it, and a subject let go on it takes its place in the order.
    private func subjectRow(_ branch: Library.Branch, _ row: Library.Row, among shown: [Subject]) -> some View {
        let line = target == branch.id ? dragged.flatMap { PageLayout.drop([$0], on: branch.id, in: shown.map(\.id)) } : nil
        return HStack(spacing: 0) {
            shelfRow(row, .subject(branch.subject))
                // The menu inside and the drag around it: the other way round, the menu keeps the
                // press to itself and nothing can be dragged.
                .contextMenu { SubjectMenu(store: store, subject: branch.subject, acts: acts, deleting: $deleting) }
                .onDrag {
                    dragged = branch.id
                    return SubjectDrag.provider()
                }
            if branch.opens { opening(branch) }
        }
        .background(target == branch.id && dragged == nil ? Color.landing : .clear,
                    in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
        .overlay(alignment: line?.after == true ? .bottom : .top) {
            if line != nil { Capsule().fill(Color.accent).frame(height: Size.ring) }
        }
        .onDrop(of: [NotebookDrag.type], delegate: SubjectDrop(subject: branch.id, dragged: $dragged, target: $target, move: { subject in
            guard let from = shown.firstIndex(where: { $0.id == subject }),
                  let to = PageLayout.drop([subject], on: branch.id, in: shown.map(\.id))?.index else { return }
            store.moveSubject(fromOffsets: [from], toOffset: to, among: shown)
        }) { ids in
            acts.unlocked(ids, []) { store.setSubject(branch.id, notebooks: ids) }
        })
        .padding(.leading, CGFloat(branch.level) * Space.s4)
        .modifier(SubjectDeletion(subject: branch.subject, asked: $deleting))
    }

    /// Lists the subjects in a subject under it, or not.
    private func opening(_ branch: Library.Branch) -> some View {
        var ids = Library.notebooks(inDrag: closed)
        let isClosed = ids.contains(branch.id)
        return Button {
            if isClosed { ids.removeAll { $0 == branch.id } } else { ids.append(branch.id) }
            closed = Library.dragText(ids)
        } label: {
            // Closed it points on, which is to the left here, and it turns down as it opens.
            Image(systemName: "chevron.down")
                .font(.iconTiny)
                .foregroundStyle(Color.text3)
                .rotationEffect(.degrees(isClosed ? 90 : 0))
                .animation(Motion.isStill ? nil : Motion.move, value: isClosed)
                .modifier(TapTarget())
        }
        .buttonStyle(PressStyle(isKey: true))
        .accessibilityLabel("הנושאים שבתוך \(branch.subject.name)")
        .accessibilityValue(isClosed ? "סגור" : "פתוח")
    }

    /// A shelf of notebooks in the side bar: everything, those opened last, the favourites, a subject.
    private func shelfRow(_ row: Library.Row, _ mark: SideMark) -> some View {
        let on = !inTrash && shelf == row.shelf
        let name = switch row.shelf {
        case .all: "sideBar.all"
        case .opened: "sideBar.opened"
        case .pinned: "sideBar.pinned"
        case .noSubject: "sideBar.noSubject"
        case .subject: "sideBar.subject"
        }
        return Button {
            show(row.shelf)
        } label: {
            HStack(spacing: Space.s3) {
                Group {
                    switch mark {
                    case .icon(let name):
                        Image(systemName: name)
                            .symbolVariant(on ? .fill : .none)
                            .font(.iconBar)
                            .foregroundStyle(on ? Color.accent : Color.icon)
                    case .subject(let subject): SubjectMark(subject: subject, dot: Size.rowDot)
                    }
                }
                .frame(width: Size.iconColumn)
                Text(row.title)
                    .font(.app(.body, on ? .medium : .regular))
                    .foregroundStyle(Color.text)
                    .lineLimit(1)
                    .truncationMode(.middle) // "א" and "ב" of one course come last
                if case .subject(let subject) = mark, store.locks.isOn(subject.id) {
                    Image(systemName: "lock").font(.iconTiny).foregroundStyle(Color.text3).accessibilityLabel("נעול")
                }
                Spacer(minLength: 0)
                if on {
                    Text("\(row.count)").font(.app(.body, .medium)).foregroundStyle(Color.text).monospacedDigit()
                }
            }
            .padding(.horizontal, Space.s3)
            .frame(minHeight: Size.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .contentShape([.dragPreview, .contextMenuPreview], RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
        .matchedGeometryEffect(id: row.shelf, in: places)
        .accessibilityLabel(row.label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(name)
    }
}

/// A subject on its way to another place in the order. It carries nothing but its mark, as text, so
/// that a place that takes notebooks can be asked about it and finds none.
enum SubjectDrag {
    private static let mark = "study.seder.notebook.subject"

    static func provider() -> NSItemProvider {
        let provider = NSItemProvider()
        for type in [NotebookDrag.type.identifier, mark] {
            provider.registerDataRepresentation(forTypeIdentifier: type, visibility: .ownProcess) { done in
                done(Data(), nil)
                return nil
            }
        }
        return provider
    }

    static func holds(_ providers: [NSItemProvider]) -> Bool { providers.contains { $0.registeredTypeIdentifiers.contains(mark) } }
}

/// A subject's row as a place to let go on.
private struct SubjectDrop: DropDelegate {
    let subject: UUID
    @Binding var dragged: UUID?
    @Binding var target: UUID?
    /// Puts the dragged subject where this one is.
    let move: (UUID) -> Void
    /// Puts notebooks under this one.
    let take: @MainActor ([UUID]) -> Void

    func dropEntered(info: DropInfo) {
        // A subject that was let go outside the side bar is still written down as dragged.
        if !SubjectDrag.holds(info.itemProviders(for: [NotebookDrag.type])) { dragged = nil }
        target = subject
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: dragged == nil ? .copy : .move) }

    func dropExited(info: DropInfo) {
        if target == subject { target = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        defer { (dragged, target) = (nil, nil) }
        guard let dragged else { return NotebookDrag.take(info.itemProviders(for: [NotebookDrag.type]), then: take) }
        move(dragged)
        return true
    }
}

/// Where notebooks can be moved, for a menu: each subject and none, the place they are in now
/// ticked, and a new subject. It is given the store, since a menu is not drawn where it is written.
struct MoveMenu: View {
    let store: NotebookStore
    let ids: [UUID]
    @Binding var naming: SubjectNaming
    /// Does something to notebooks after the password, when any of them is locked.
    let unlocked: ([UUID], @escaping () -> Void) -> Void
    /// Called once they were moved.
    var done: () -> Void = {}

    var body: some View {
        ForEach(Library.targets(for: store.notebooks.filter { ids.contains($0.id) }, subjects: store.subjects)) { target in
            Toggle(isOn: Binding(get: { target.on }, set: { _ in
                unlocked(ids) {
                    store.setSubject(target.subject, notebooks: ids)
                    done()
                }
            })) {
                Label { Text(target.title) } icon: {
                    if target.subject == nil { Image(systemName: "tray") } else { ColourDot.image(target.colour, shade: target.shade, emoji: target.emoji) }
                }
            }
        }
        Button("נושא חדש", systemImage: "plus") { naming = SubjectNaming(open: true, moving: ids) }
    }
}

/// A new subject that is being named.
struct SubjectNaming: Equatable {
    /// Whether the name is being asked for now.
    var open = false
    /// The subject it will be in. Nil: it stands by itself.
    var parent: UUID?
    /// The notebooks to put under the new subject once it has its name.
    var moving: [UUID] = []
}

/// Asks before a subject is deleted, and whether its notebooks go with it.
struct SubjectDeletion: ViewModifier {
    @Environment(NotebookStore.self) private var store
    let subject: Subject
    @Binding var asked: UUID?

    func body(content: Content) -> some View {
        let question = Words.subjectDeletion(subject, notebooks: store.notebooks, subjects: store.subjects)
        let inside = Library.inside(subject.id, store.subjects)
        let isEmpty = inside.count == 1 && !store.liveNotebooks.contains { $0.subject == subject.id }
        content
            .confirmationDialog(question.title, isPresented: Binding(get: { asked == subject.id }, set: { if !$0 { asked = nil } }),
                                titleVisibility: .visible) {
                Button(isEmpty ? "מחיקת הנושא" : "מחיקת הנושא בלבד, מה שבו נשאר", role: .destructive) { store.deleteSubject(subject.id) }
                if !isEmpty {
                    Button("מחיקת הנושא וכל מה שבו, המחברות לסל", role: .destructive) { store.deleteSubject(subject.id, withNotebooks: true) }
                }
                Button("ביטול", role: .cancel) {}
            } message: {
                Text(question.message)
            }
    }
}

/// The dot of a subject's colour for a menu, which draws a picture in its own tint unless the
/// picture says otherwise.
enum ColourDot {
    static func image(_ colour: String?, shade: Int? = nil, emoji: String? = nil) -> Image {
        if let emoji {
            let text = NSAttributedString(string: emoji, attributes: [.font: UIFont.preferredFont(forTextStyle: .body)])
            return Image(uiImage: UIGraphicsImageRenderer(size: text.size()).image { _ in text.draw(at: .zero) }.withRenderingMode(.alwaysOriginal))
        }
        return Image(uiImage: (UIImage(systemName: "circle.fill") ?? UIImage()).withTintColor(.subject(colour, shade: shade), renderingMode: .alwaysOriginal))
    }
}

/// That something is not on disk, in words, as in a notebook's top bar. Nothing when all is.
struct SaveLine: View {
    @Environment(NotebookStore.self) private var store

    var body: some View {
        if case .failed = store.saveState {
            HStack(spacing: Space.s2) {
                Circle().fill(SaveChip.warning).frame(width: Size.dot, height: Size.dot)
                Text(store.saveState.label)
            }
            .font(.app(.note))
            .foregroundStyle(Color.text3)
            .monospacedDigit()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("library.saveLine")
        }
    }
}
