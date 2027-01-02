import ObjectiveC
import SwiftUI
import UniformTypeIdentifiers

/// Where in the library the student is.
enum LibraryPlace: Hashable {
    case home, notebooks, search, trash
    case subject(UUID)
}

/// The rail on the library's dark frame: the way home, to the notebooks and to the field that finds
/// them; the subjects, each by its sign; and the settings. In a narrow window it lies along the
/// bottom, without the subjects.
struct LibraryRail: View {
    @Environment(NotebookStore.self) private var store
    let place: LibraryPlace
    let isFlat: Bool
    @Binding var naming: SubjectNaming
    let acts: SubjectActs
    let go: (LibraryPlace) -> Void
    let openSettings: () -> Void
    @State private var drag = SubjectDragging()
    @Namespace private var places

    var body: some View {
        if isFlat {
            HStack(spacing: 0) {
                ways
                settings
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.s1)
            .animation(Motion.move, value: place)
        } else {
            VStack(spacing: Space.s1) {
                ways
                Color.upFrame.frame(width: Space.s8, height: Size.hair).padding(.vertical, Space.s2)
                ScrollView(showsIndicators: false) {
                    VStack(spacing: Space.s2) {
                        let shown = store.subjects.filter { $0.parent == nil }
                        ForEach(shown) { sign($0, among: shown).transition(Motion.grown) }
                        adding
                    }
                    .padding(.vertical, Space.s1)
                    .frame(maxWidth: .infinity)
                    .animation(Motion.move, value: shownIDs)
                }
                .scrollBounceBehavior(.basedOnSize)
                settings
            }
            .padding(.top, Space.s3)
            .padding(.bottom, Space.s2)
            .frame(width: Size.rail)
            .frame(maxHeight: .infinity)
            .animation(Motion.move, value: place)
        }
    }

    private var shownIDs: [UUID] { store.subjects.map(\.id) }

    @ViewBuilder private var ways: some View {
        key("בית", "home", .home).accessibilityIdentifier("sideBar.home")
        key("מחברות", "book.closed", .notebooks).accessibilityIdentifier("sideBar.all")
        key("חיפוש", "magnifyingglass", .search).accessibilityIdentifier("sideBar.search")
    }

    private var settings: some View {
        Button(action: openSettings) { look("הגדרות", "gearshape", on: false) }
            .buttonStyle(PressStyle(isKey: true))
            .accessibilityIdentifier("sideBar.settings")
    }

    private func key(_ title: String, _ icon: String, _ to: LibraryPlace) -> some View {
        let on = place == to
        return Button { go(to) } label: { look(title, icon, on: on) }
            .buttonStyle(PressStyle(isKey: true))
            .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// A picture over its word. The one ground behind the place that is shown slides from key to key;
    /// without motion it goes out in one and comes in in the other.
    private func look(_ title: String, _ icon: String, on: Bool) -> some View {
        VStack(spacing: Space.nudge) {
            Image(icon: on ? icon + ".fill" : icon).font(.iconRail)
            Text(title).font(.app(.small, .medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
        // As in a bar of the system: very large words do not fit a key, and holding it shows them large.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityShowsLargeContentViewer { Label(title, icon: icon) }
        .foregroundStyle(on ? Color.onFrame : .onFrame2)
        .frame(maxWidth: isFlat ? .infinity : Size.railKey.width)
        .frame(height: Size.railKey.height)
        .background {
            if on {
                RoundedRectangle(cornerRadius: Radius.surface, style: .continuous)
                    .fill(Color.upFrame)
                    .frame(maxWidth: Size.railKey.width)
                    .matchedGeometryEffect(id: Motion.isStill ? title : "", in: places)
            }
        }
        .contentShape(Rectangle())
    }

    /// A subject by its sign, and its name in small under it.
    private func sign(_ subject: Subject, among shown: [Subject]) -> some View {
        let on = root == subject.id, isTarget = drag.takes(subject.id)
        let count = Library.notebooks(store.notebooks, on: .subject(subject.id), subjects: store.subjects).count
        let ring = RoundedRectangle(cornerRadius: Radius.surface, style: .continuous)
        return Button { go(.subject(subject.id)) } label: {
            VStack(spacing: Space.s1) {
                SubjectMark(subject: subject, size: Size.signLarge)
                    .padding(Space.s1)
                    .overlay { ring.strokeBorder(Color.onFrame, lineWidth: Size.ring).opacity(on || isTarget ? 1 : 0) }
                    .scaleEffect(isTarget && !Motion.isStill ? 1.12 : 1)
                Text(subject.name)
                    .font(.app(.small, on ? .medium : .regular))
                    .foregroundStyle(on ? Color.onFrame : .onFrame2)
                    .lineLimit(subject.name.contains(" ") ? 2 : 1)
                    // A large word would go over to the next line in its middle. The subject's own screen has it large.
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    // Any single word fits so. A long name keeps its letters, and its second line is cut.
                    .minimumScaleFactor(0.85)
                    .allowsTightening(true)
                    .multilineTextAlignment(.center)
            }
            .frame(width: Size.railKey.width)
            .padding(.vertical, Space.s1)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(isKey: true))
        .animation(isTarget ? Motion.open : Motion.land, value: isTarget)
        .contentShape([.dragPreview, .contextMenuPreview], ring)
        .modifier(SubjectPlace(subject: subject, among: shown, isRow: true, acts: acts, drag: $drag))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Library.Row(shelf: .subject(subject.id), title: subject.name, count: count, colour: nil).label)
        .accessibilityValue(store.locks.isOn(subject.id) ? "נעול" : "")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("sideBar.subject")
    }

    /// The outermost of the subjects that the one on screen is in.
    private var root: UUID? {
        if case .subject(let id) = place { store.chain(to: id).first?.id ?? id } else { nil }
    }

    private var adding: some View {
        Button { naming = SubjectNaming(open: true) } label: {
            Image(icon: "plus")
                .font(.iconRow)
                .foregroundStyle(Color.onFrame2)
                .frame(width: Size.signLarge, height: Size.signLarge)
                .background(Color.upFrame.opacity(0.6), in: RoundedRectangle(cornerRadius: Radius.key, style: .continuous))
                .modifier(TapTarget())
        }
        .buttonStyle(PressStyle(isKey: true))
        .accessibilityLabel("נושא חדש")
        .accessibilityIdentifier("sideBar.addSubject")
    }
}

/// A subject shown as a place: a long press offers what can be done to it, notebooks that are let go
/// on it go under it, and a subject let go on it takes its place in the order.
struct SubjectPlace: ViewModifier {
    @Environment(NotebookStore.self) private var store
    let subject: Subject
    /// Those it stands among, in their order.
    let among: [Subject]
    /// One under the other, and not side by side.
    let isRow: Bool
    let acts: SubjectActs
    @Binding var drag: SubjectDragging
    @State private var deleting: UUID?
    /// How many times something was let go here.
    @State private var taken = 0

    func body(content: Content) -> some View {
        let ids = among.map(\.id)
        let line = drag.over == subject.id ? drag.subject.flatMap { PageLayout.drop([$0], on: subject.id, in: ids) } : nil
        content
            // The menu inside and the drag around it: the other way round, the menu keeps the press
            // to itself and nothing can be dragged.
            .contextMenu { SubjectMenu(store: store, subject: subject, acts: acts, deleting: $deleting) }
            .onDrag {
                drag.subject = subject.id
                return SubjectDrag.provider()
            }
            .overlay(alignment: isRow ? (line?.after == true ? .bottom : .top) : (line?.after == true ? .trailing : .leading)) {
                if line != nil {
                    Capsule().fill(Color.accent)
                        .frame(width: isRow ? nil : Size.ring, height: isRow ? Size.ring : nil)
                        .offset(x: isRow ? 0 : (line?.after == true ? -Space.s3 : Space.s3))
                }
            }
            .onDrop(of: [NotebookDrag.type], delegate: SubjectDrop(subject: subject.id, dragged: $drag.subject, target: $drag.over, move: { moved in
                guard let from = among.firstIndex(where: { $0.id == moved }), let to = PageLayout.drop([moved], on: subject.id, in: ids)?.index else { return }
                store.moveSubject(fromOffsets: [from], toOffset: to, among: among)
                taken += 1
            }) { notebooks in
                acts.unlocked(notebooks, []) {
                    store.setSubject(subject.id, notebooks: notebooks)
                    taken += 1
                }
            })
            .modifier(SubjectDeletion(subject: subject, asked: $deleting))
            .felt(.impact(weight: .light), taken)
    }
}

/// What is dragged over the subjects of one part of the screen.
struct SubjectDragging {
    /// The subject something is held over, and the subject that is dragged; nil when it is notebooks.
    var over: UUID?
    var subject: UUID?

    /// Whether notebooks are held over this one.
    func takes(_ id: UUID) -> Bool { over == id && subject == nil }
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

/// A subject as a place to let go on.
private struct SubjectDrop: DropDelegate {
    let subject: UUID
    @Binding var dragged: UUID?
    @Binding var target: UUID?
    /// Puts the dragged subject where this one is.
    let move: (UUID) -> Void
    /// Puts notebooks under this one.
    let take: @MainActor ([UUID]) -> Void

    func dropEntered(info: DropInfo) {
        // A subject that was let go somewhere else is still written down as dragged.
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
                    if target.subject == nil { Image(icon: "tray") } else { ColourDot.image(target.colour, shade: target.shade, emoji: target.emoji) }
                }
            }
        }
        Button("נושא חדש", icon: "plus") { naming = SubjectNaming(open: true, moving: ids) }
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

/// The same for the subject whose screen is up, when there is one.
struct SubjectAsk: ViewModifier {
    let subject: Subject?
    @Binding var asked: UUID?

    func body(content: Content) -> some View {
        content.background { if let subject { Color.clear.modifier(SubjectDeletion(subject: subject, asked: $asked)) } }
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
        return Image(uiImage: (UIImage.icon("circle.fill") ?? UIImage()).withTintColor(.subject(colour, shade: shade), renderingMode: .alwaysOriginal))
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

/// The clock and the battery over the library's dark frame are white, whatever the look of the iPad.
/// SwiftUI has no word for it, so the screen that holds the window is asked to say so.
struct LightStatusBar: UIViewRepresentable {
    let isOn: Bool

    func makeUIView(context: Context) -> Asking { Asking() }

    func updateUIView(_ view: Asking, context: Context) {
        view.isOn = isOn
        view.ask()
    }

    final class Asking: UIView {
        var isOn = false
        private static let key = UnsafeRawPointer(UnsafeMutablePointer<UInt8>.allocate(capacity: 1))
        private static var taught: Set<ObjectIdentifier> = []

        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            ask()
        }

        func ask() {
            guard let root = window?.rootViewController, let kind = object_getClass(root) else { return }
            if Self.taught.insert(ObjectIdentifier(kind)).inserted {
                let style: @convention(block) (AnyObject) -> Int = { screen in
                    let isLight = objc_getAssociatedObject(screen, Asking.key) as? Bool ?? false
                    return (isLight ? UIStatusBarStyle.lightContent : .default).rawValue
                }
                let nobody: @convention(block) (AnyObject) -> UIViewController? = { _ in nil }
                class_replaceMethod(kind, #selector(getter: UIViewController.preferredStatusBarStyle), imp_implementationWithBlock(style), "q@:")
                class_replaceMethod(kind, #selector(getter: UIViewController.childForStatusBarStyle), imp_implementationWithBlock(nobody), "@@:")
            }
            guard objc_getAssociatedObject(root, Self.key) as? Bool != isOn else { return }
            objc_setAssociatedObject(root, Self.key, isOn, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            UIView.animate(withDuration: 0.2) { root.setNeedsStatusBarAppearanceUpdate() }
        }
    }
}
