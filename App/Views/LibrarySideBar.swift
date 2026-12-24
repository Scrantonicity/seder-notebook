import SwiftUI

/// The library's side bar: every notebook, the subjects in the student's order, the trash, and
/// whether everything is saved.
struct LibrarySideBar: View {
    @Environment(NotebookStore.self) private var store
    let rows: [Library.Row]
    let shelf: Library.Shelf
    let inTrash: Bool
    @Binding var naming: SubjectNaming
    let show: (Library.Shelf) -> Void
    let showTrash: () -> Void
    let openSettings: () -> Void
    /// The subject the student asked to delete, while they are asked whether to.
    @State private var deleting: UUID?
    /// The row that dragged notebooks are over.
    @State private var target: Library.Shelf?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("מחברות")
                .font(.appTitle(.title))
                .foregroundStyle(Color.text)
                .padding(.horizontal, Space.s2)
                .padding(.top, Space.s4)
                .padding(.bottom, Space.s4)
            // A list, so that the subjects scroll when they are many, and are put in order by dragging.
            List {
                ForEach(rows.filter { $0.shelf == .all }) { shelfRow($0, .icon("square.grid.2x2")) }
                ForEach(store.subjects) { subject in
                    if let row = rows.first(where: { $0.shelf == .subject(subject.id) }) {
                        shelfRow(row, .dot(row.colour))
                            .contextMenu { subjectMenu(subject) }
                            .modifier(SubjectDeletion(subject: subject, asked: $deleting))
                    }
                }
                .onMove { store.moveSubject(fromOffsets: $0, toOffset: $1) }
                ForEach(rows.filter { $0.shelf == .noSubject }) { shelfRow($0, .icon("tray")) }
                Button {
                    naming = SubjectNaming(open: true)
                } label: {
                    sideBarLabel("נושא", .icon("plus"), quiet: true)
                }
                .buttonStyle(PressStyle())
                .modifier(SideBarRow())
                .accessibilityLabel("נושא חדש")
                .accessibilityIdentifier("sideBar.addSubject")
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, Size.control)
            Button(action: openSettings) {
                sideBarLabel("הגדרות", .icon("gearshape"))
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("sideBar.settings")
            Button(action: showTrash) {
                sideBarLabel("סל מחזור", .icon("trash"), count: store.trashItems.isEmpty ? nil : store.trashItems.count, on: inTrash)
            }
            .buttonStyle(PressStyle())
            .accessibilityAddTraits(inTrash ? .isSelected : [])
            .accessibilityIdentifier("sideBar.trash")
            SaveLine()
                .padding(.horizontal, Space.s3)
                .padding(.top, Space.s4)
                .padding(.bottom, Space.s1)
        }
        .padding(.horizontal, Space.s4)
        .padding(.top, Space.s4)
        .padding(.bottom, Space.s4)
        .frame(maxHeight: .infinity)
        .background(Color.side.ignoresSafeArea())
    }

    /// What stands at the start of a side-bar row: a picture, or the dot of a subject's colour.
    private enum SideMark {
        case icon(String)
        case dot(String?)
    }

    /// A shelf of notebooks in the side bar: everything, a subject, or the notebooks under none.
    /// Notebooks let go on a subject go under it, and on the last line under none.
    private func shelfRow(_ row: Library.Row, _ mark: SideMark) -> some View {
        let on = !inTrash && shelf == row.shelf
        return Button {
            show(row.shelf)
        } label: {
            sideBarLabel(row.title, mark, count: row.count, on: on)
                .background(target == row.shelf ? Color.landing : .clear, in: RoundedRectangle(cornerRadius: Radius.key))
        }
        .buttonStyle(PressStyle())
        .onDrop(of: row.shelf == .all ? [] : [NotebookDrag.type],
                isTargeted: Binding(get: { target == row.shelf }, set: { target = $0 ? row.shelf : target == row.shelf ? nil : target })) { providers in
            NotebookDrag.take(providers) { store.setSubject(Library.landing(on: row.shelf), notebooks: $0) }
        }
        .modifier(SideBarRow())
        .accessibilityLabel(row.label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(row.shelf == .all ? "sideBar.all" : row.shelf == .noSubject ? "sideBar.noSubject" : "sideBar.subject")
    }

    /// `count` nil: no number. `quiet`: a row that offers to add, not a place to go.
    private func sideBarLabel(_ title: String, _ mark: SideMark, count: Int? = nil, on: Bool = false, quiet: Bool = false) -> some View {
        HStack(spacing: Space.s3) {
            Group {
                switch mark {
                case .icon(let name):
                    Image(systemName: name).font(quiet ? .iconSmall : .iconBar).foregroundStyle(quiet ? Color.text3 : Color.text2)
                case .dot(let colour):
                    Circle().fill(Color.subject(colour)).frame(width: Size.subjectDot, height: Size.subjectDot)
                }
            }
            .frame(width: Size.iconColumn)
            if quiet {
                Text(title).font(.app(.body)).foregroundStyle(Color.text3)
            } else {
                Text(title).marked(on).lineLimit(1)
            }
            Spacer()
            if let count {
                Text("\(count)").font(.app(.label)).foregroundStyle(Color.text3).monospacedDigit()
            }
        }
        .padding(.horizontal, Space.s3)
        .frame(minHeight: Size.control)
        .contentShape(Rectangle())
    }

    /// What a long press on a subject offers.
    @ViewBuilder private func subjectMenu(_ subject: Subject) -> some View {
        Button("שינוי שם", systemImage: "pencil") { naming = SubjectNaming(open: true, subject: subject.id, name: subject.name) }
        Picker(selection: Binding(get: { SubjectColour(stored: subject.colour) }, set: { store.setSubjectColour($0?.stored, subject: subject.id) })) {
            ForEach(SubjectColour.allCases) { colour in
                Label { Text(colour.title) } icon: { ColourDot.image(colour.stored) }.tag(SubjectColour?.some(colour))
            }
        } label: {
            Label("צבע", systemImage: "paintpalette")
        }
        .pickerStyle(.menu)
        Button("מחיקה", systemImage: "trash", role: .destructive) { deleting = subject.id }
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
                    if target.subject == nil { Image(systemName: "tray") } else { ColourDot.image(target.colour) }
                }
            }
        }
        Button("נושא חדש", systemImage: "plus") { naming = SubjectNaming(open: true, moving: ids) }
    }
}

/// A subject that is being named: a new one, or one that has a name already.
struct SubjectNaming: Equatable {
    /// Whether the name is being asked for now.
    var open = false
    /// Nil: a new subject.
    var subject: UUID?
    var name = ""
    /// The notebooks to put under the new subject once it has its name.
    var moving: [UUID] = []
}

/// A row of the side bar's list, laid out by the side bar and not by the list.
private struct SideBarRow: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// Asks before a subject is deleted, and says that its notebooks stay.
private struct SubjectDeletion: ViewModifier {
    @Environment(NotebookStore.self) private var store
    let subject: Subject
    @Binding var asked: UUID?

    func body(content: Content) -> some View {
        let question = Words.subjectDeletion(subject, notebooks: store.notebooks)
        content
            .confirmationDialog(question.title, isPresented: Binding(get: { asked == subject.id }, set: { if !$0 { asked = nil } }),
                                titleVisibility: .visible) {
                Button("מחיקת הנושא", role: .destructive) { store.deleteSubject(subject.id) }
                Button("ביטול", role: .cancel) {}
            } message: {
                Text(question.message)
            }
    }
}

/// The dot of a subject's colour for a menu, which draws a picture in its own tint unless the
/// picture says otherwise.
private enum ColourDot {
    static func image(_ colour: String?) -> Image {
        Image(uiImage: (UIImage(systemName: "circle.fill") ?? UIImage()).withTintColor(.subject(colour), renderingMode: .alwaysOriginal))
    }
}

/// Whether everything is on disk, in words, as in a notebook's top bar.
struct SaveLine: View {
    @Environment(NotebookStore.self) private var store

    private var failed: Bool {
        if case .failed = store.saveState { true } else { false }
    }

    var body: some View {
        HStack(spacing: Space.s2) {
            Circle().fill(failed ? SaveChip.warning : SaveChip.good).frame(width: Size.dot, height: Size.dot)
            Text(store.saveState.libraryLine(empty: store.liveNotebooks.isEmpty))
        }
        .font(.app(.note))
        .foregroundStyle(Color.text3)
        .monospacedDigit()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("library.saveLine")
    }
}
