import SwiftUI
import UIKit

/// The list of notebooks, drawn in over the page: the ones opened last first, each with the page
/// it was left on. A tap goes to one; held, it opens beside the notebook in use; and it can be
/// dragged to the edge it is wanted at. Opened by the key to a second notebook it asks which one,
/// and a tap opens it beside the one in use.
struct NotebookSwitcher: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Binding var open: OpenNotebooks
    @Binding var isOpen: Bool
    /// It asks what to open beside the notebook in use.
    let beside: Bool
    /// The room the notebooks have: beside each other where it is wide, one over the other where it is tall.
    let size: CGSize
    @AppStorage(Library.openedKey) private var openedLast = ""
    @Environment(\.supportsMultipleWindows) private var supportsWindows
    @Environment(\.openWindow) private var openWindow

    private var notebooks: [Notebook] { Self.ordered(store.liveNotebooks, openedLast) }

    /// Those opened last, and after them the others as the library has them.
    static func ordered(_ live: [Notebook], _ openedLast: String) -> [Notebook] {
        let recent = Library.notebooks(inDrag: openedLast).compactMap { id in live.first { $0.id == id } }
        let known = Set(recent.map(\.id))
        return recent + live.filter { !known.contains($0.id) }.sorted { $0.modified > $1.modified }
    }

    var body: some View {
        ZStack(alignment: .leading) {
            // Each by itself: the page is dimmed where it is, and the list slides in from its edge.
            if isOpen {
                Color.scrim.ignoresSafeArea()
                    .onTapGesture { isOpen = false }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("סגירת הרשימה")
                    .transition(.opacity.lettingGo)
                VStack(alignment: .leading, spacing: 0) {
                    Text(beside ? "מה לפתוח לצד המחברת הזאת?" : "מחברות")
                        .font(.appTitle(.title))
                        .foregroundStyle(Color.text)
                        .accessibilityAddTraits(.isHeader)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Space.s4)
                        .padding(.vertical, Space.s2)
                        .frame(minHeight: Size.head)
                    ScrollView {
                        LazyVStack(spacing: Space.s1) { ForEach(notebooks) { row($0) } }
                            .padding(.horizontal, Space.s2)
                            .padding(.bottom, Space.s6)
                    }
                }
                .frame(width: min(Size.transcript, max(0, size.width - Size.control)), alignment: .leading)
                .frame(maxHeight: .infinity)
                .background(Color.side.ignoresSafeArea())
                .overlay(alignment: .trailing) { Color.hair.frame(width: Size.hair).ignoresSafeArea() }
                .accessibilityAction(.escape) { isOpen = false }
                .transition(.move(edge: .leading).lettingGo)
            }
        }
        // The list alone: a notebook chosen in it is there at once, and does not move into place.
        .animation(Motion.move, value: isOpen)
    }

    private func row(_ notebook: Notebook) -> some View {
        let isHere = open.here?.notebook == notebook.id
        let left = notebook.livePages.first { $0.id == notebook.opens() } ?? notebook.livePages.first
        // Read here, where the pictures are at hand: a drag's picture is drawn outside this screen.
        let picture = left.flatMap { thumbnails.shown(notebook: notebook.id, page: $0.id, width: PageThumbnail.width) }
        return Button {
            act { $0.choose(notebook.id, beside: beside, in: size) }
        } label: {
            HStack(spacing: Space.s3) {
                Group {
                    if let left { PageThumbnail(notebook: notebook.id, page: left) } else { Color.white }
                }
                .frame(width: Size.facePicture.width, height: Size.facePicture.height)
                .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Color(UIColor.pageEdge)) }
                VStack(alignment: .leading, spacing: Space.nudge) {
                    Text(notebook.title).font(.app(.label, .medium)).foregroundStyle(Color.text).lineLimit(2)
                    Text(Words.pages(notebook.pageCount)).font(.app(.small)).foregroundStyle(Color.text3)
                }
                Spacer(minLength: open.isSplit || isHere || beside ? 0 : Size.control)
            }
            .padding(Space.s2)
            .background { if isHere { RoundedRectangle(cornerRadius: Radius.key).fill(Color.field) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .contextMenu { menu(for: notebook.id) }
        .onDrag { NotebookDrag.provider([notebook.id]) } preview: { DragPicture(image: picture, count: 1) }
        .accessibilityAddTraits(isHere ? .isSelected : [])
        .accessibilityIdentifier("switcher.notebook")
        // The exercises beside the notebook they are solved in, with one tap.
        .overlay(alignment: .trailing) {
            if !open.isSplit, !isHere, !beside {
                BarKey("פתיחת \(notebook.title) לצד המחברת הזאת", OpenNotebooks.beside(in: size).splitIcon) {
                    act { $0.choose(notebook.id, beside: true, in: size) }
                }
                .accessibilityIdentifier("switcher.beside")
            }
        }
    }

    /// What a long press on a notebook of the list offers.
    @ViewBuilder private func menu(for notebook: UUID) -> some View {
        if size.width > size.height {
            beside(notebook, .right, "פתיחה מימין", "rectangle.righthalf.filled")
            beside(notebook, .left, "פתיחה משמאל", "rectangle.lefthalf.filled")
        } else {
            beside(notebook, .bottom, "פתיחה למטה", "rectangle.bottomhalf.filled")
            beside(notebook, .top, "פתיחה למעלה", "rectangle.tophalf.filled")
        }
        if supportsWindows {
            Button("פתיחה בחלון חדש", icon: "macwindow.badge.plus") {
                isOpen = false
                openWindow(value: WindowStart(notebook: notebook))
            }
        }
        if open.isSplit, let side = open.sides.first(where: { $0.notebook == notebook }) {
            Divider()
            let row = open.arrangement(in: size) != .column
            Button("החלפה בין השתיים", icon: row ? "arrow.left.arrow.right" : "arrow.up.arrow.down") { act { $0.swap() } }
            Button(row ? "אחת מעל השנייה" : "אחת לצד השנייה", icon: row ? "rectangle.split.1x2" : "rectangle.split.2x1") { act { $0.turn() } }
            Button("סגירה", icon: "xmark") { act { $0.close(side.id) } }
        }
    }

    private func beside(_ notebook: UUID, _ edge: OpenNotebooks.Edge, _ title: String, _ icon: String) -> some View {
        Button(title, icon: icon) { act { $0.open(notebook, on: edge) } }
    }

    private func act(_ change: (inout OpenNotebooks) -> Void) {
        isOpen = false
        change(&open)
    }
}

extension OpenNotebooks.Edge {
    /// The screen as it is with a second notebook at this edge.
    var splitIcon: String { stacked ? "rectangle.split.1x2" : "rectangle.split.2x1" }
}

/// The notebooks that are open, over the page. A tap goes to one, on the page it was left on.
struct NotebookTabs: View {
    @Environment(NotebookStore.self) private var store
    @Binding var open: OpenNotebooks
    @Binding var listed: Bool
    /// Two notebooks are open and only one has room: a key goes to the other.
    let otherSide: Bool

    var body: some View {
        HStack(spacing: Space.s1) {
            BarKey("כל המחברות", "rectangle.on.rectangle") { listed = true }
                .accessibilityIdentifier("tabs.list")
            if otherSide, let other = open.sides.first(where: { $0.id != open.here?.id }) {
                BarKey("למחברת השנייה", "arrow.left.arrow.right") { open.activate(other.id) }
                    .accessibilityIdentifier("tabs.other")
            }
            ScrollViewReader { row in
                ScrollView(.horizontal) {
                    HStack(spacing: Space.s1) {
                        ForEach(open.tabs, id: \.self) { id in if let notebook = store.notebook(id) { tab(notebook) } }
                    }
                }
                .scrollIndicators(.hidden)
                .onChange(of: open.here?.notebook, initial: true) { _, id in row.scrollTo(id) }
            }
        }
        .padding(.horizontal, Space.s4)
        .padding(.top, Space.s1)
    }

    private func tab(_ notebook: Notebook) -> some View {
        let isHere = open.here?.notebook == notebook.id
        let isShown = open.sides.contains { $0.notebook == notebook.id }
        return HStack(spacing: 0) {
            Button { open.go(to: notebook.id) } label: {
                Text(notebook.title)
                    .font(.app(.label, isHere ? .medium : .regular))
                    .foregroundStyle(isShown ? Color.text : Color.text2)
                    .lineLimit(1)
                    .frame(maxWidth: Size.tab)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.leading, Space.s3)
                    .frame(height: Size.control)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityAddTraits(isHere ? .isSelected : [])
            .accessibilityIdentifier("tabs.notebook")
            Button { open.closeTab(notebook.id) } label: {
                Image(icon: "xmark").font(.iconTiny).foregroundStyle(Color.text3).modifier(TapTarget())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("סגירת \(notebook.title)")
        }
        .background { if isShown { RoundedRectangle(cornerRadius: Radius.key).fill(isHere ? Color.box : Color.field) } }
        .overlay { if isHere { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color.edge) } }
        .id(notebook.id)
    }
}

/// A finger drawn in from the edge where the line starts, over the notebooks: heard from the
/// system's own way back (`BackSwipe`), which then stays where it is.
struct EdgeSwipe: UIViewRepresentable {
    let drawn: () -> Void

    final class Mark: UIView {
        var drawn: () -> Void = {}
        static let all = NSHashTable<Mark>.weakObjects()
    }

    func makeUIView(context: Context) -> Mark {
        let mark = Mark()
        mark.isUserInteractionEnabled = false
        Mark.all.add(mark)
        return mark
    }

    func updateUIView(_ mark: Mark, context: Context) { mark.drawn = drawn }

    /// False where no notebook is open in this stack of screens, or the student wants the way back.
    static func answered(in stack: UIView) -> Bool {
        guard InputSettings.isOn(InputSettings.switcher),
              let mark = Mark.all.allObjects.first(where: { $0.window != nil && $0.isDescendant(of: stack) }) else { return false }
        mark.drawn()
        return true
    }
}
