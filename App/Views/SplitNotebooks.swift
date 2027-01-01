import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// What a window shows while notebooks are open in it: one, or two with a line between them that
/// moves, the tabs over them, and the list of notebooks that is drawn in from the edge.
struct SplitNotebooks: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.layoutDirection) private var direction
    @Binding var open: OpenNotebooks
    /// What was on the screen last, for when the last notebook goes from under it.
    @State private var last = OpenNotebooks()
    /// The words of the search in the library.
    let finding: String
    /// Makes a notebook, and opens it in the side in use.
    let newNotebook: () -> Void
    @AppStorage(InputSettings.tabs) private var showsTabs = false
    /// The room under the tabs, whether or not a keyboard covers a part of it.
    @State private var size = CGSize.zero
    /// How far the line was pulled from where it lies.
    @State private var pull: CGFloat = 0
    @State private var choices = false
    /// The edge that a notebook held over the pages would open at.
    @State private var edge: OpenNotebooks.Edge?
    /// How many times a notebook was let go there.
    @State private var landed = 0
    @State private var listed = ["switcher", "beside", "beside-half"].contains(Launch.sample)
    /// The list asks what to open beside the notebook in use.
    @State private var beside = ["beside", "beside-half"].contains(Launch.sample)
    /// The sides that show only their page.
    @State private var bare: Set<UUID> = []

    /// The ground between the two.
    private static let gap = Space.s3

    /// What is drawn. With no notebook left it is what was there, until the library has come.
    private var seen: OpenNotebooks { open.shown.isEmpty ? last : open }

    var body: some View {
        let arrangement = seen.arrangement(in: size)
        VStack(spacing: 0) {
            // With one at a time, the row is also the way to the other side.
            let hidden = arrangement == .one && open.isSplit
            if seen.front.map(bare.contains) != true, (showsTabs || Launch.sample == "tabs") && open.tabs.count > 1 || hidden {
                NotebookTabs(open: $open, listed: $listed, otherSide: hidden)
            }
            sides(arrangement)
                .overlay { if arrangement != .one { line(arrangement) } }
                .overlay { if let edge { landing(edge) } }
                .background {
                    Color.clear.ignoresSafeArea(.keyboard)
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                }
        }
        .background(Color.desk.ignoresSafeArea())
        .overlay { NotebookSwitcher(open: $open, isOpen: $listed, beside: beside, size: size) }
        .onChange(of: open, initial: true) { if !open.shown.isEmpty { last = open } }
        // However it was closed: opened from the edge or from a menu, it goes to a notebook.
        .onChange(of: listed) { if !listed { beside = false } }
        // Around the list too: a notebook is dragged from it onto the pages.
        .onDrop(of: [NotebookDrag.type], delegate: EdgeDrop(size: size, edge: $edge) { notebook, edge in
            listed = false
            open.open(notebook, on: edge)
            landed += 1
        })
        .felt(.impact(weight: .light), landed)
        .modifier(WhileOpen())
        .background(EdgeSwipe { listed = true })
        .toolbar(.hidden, for: .navigationBar)
    }

    /// Both are always there, so that a canvas and what it can take back outlive every change of
    /// their places. The one there is no room for is only not seen.
    private func sides(_ arrangement: OpenNotebooks.Arrangement) -> some View {
        let layout = switch arrangement {
        case .one: AnyLayout(ZStackLayout())
        case .row: AnyLayout(HStackLayout(spacing: Self.gap))
        case .column: AnyLayout(VStackLayout(spacing: Self.gap))
        }
        let length = (arrangement == .column ? size.height : size.width) - Self.gap
        let first = seen.share(of: length)
        return layout {
            ForEach(seen.shown) { side in
                let long = side.id == seen.shown.first?.id ? first : length - first
                let isActive = side.id == seen.front, shown = arrangement != .one || isActive
                LockGate(notebook: side.notebook, cancel: open.isSplit ? { open.close(side.id) } : nil) {
                    NotebookView(notebookID: side.notebook, finding: finding,
                                 place: NotebookPlace(side: side.id, page: side.page, sight: side.sight, isActive: isActive, onList: { listed = true },
                                                      beside: offer, onClose: open.isSplit ? { open.close(side.id) } : nil,
                                                      onSight: { open.looked(at: $0, in: side.id) }) { open.turned(to: $0, in: side.id) },
                                 onFocus: { if $0 { bare.insert(side.id) } else { bare.remove(side.id) } },
                                 newNotebook: newNotebook) { open.open($0, at: $1) }
                }
                .modifier(SubjectKeys(notebook: side.notebook))
                .frame(width: arrangement == .row ? long : nil, height: arrangement == .column ? long : nil)
                .background(TouchWatch(isOn: open.isSplit && shown && !isActive) { open.activate(side.id) })
                .opacity(shown ? 1 : 0)
                .allowsHitTesting(shown)
                .accessibilityHidden(!shown)
            }
        }
        // A keyboard covers the lower of the two, which makes its own room.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// The way to a second notebook, while there is one and the window has room for two.
    private var offer: NotebookPlace.Beside? {
        guard !open.isSplit, OpenNotebooks.hasRoom(in: size) else { return nil }
        return .init(icon: OpenNotebooks.beside(in: size).splitIcon) { (beside, listed) = (true, true) }
    }

    // MARK: The line between them

    /// The line follows the finger, and the pages take their new sizes when it is let go: a page
    /// that changes its size at every step would be laid out, and its ink drawn, dozens of times.
    private func line(_ arrangement: OpenNotebooks.Arrangement) -> some View {
        let row = arrangement == .row
        let length = (row ? size.width : size.height) - Self.gap
        // A finger that goes right makes the first side, the right one, shorter.
        let way: CGFloat = row && direction == .rightToLeft ? -1 : 1
        let long = min(max(seen.share(of: length) + pull * way, 0), length)
        let layout = row ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        // The place to hold is wider than the line, over a little of the pages beside it.
        let before = max(0, long - (Size.control - Self.gap) / 2)
        return layout {
            Color.clear.frame(width: row ? before : nil, height: row ? nil : before).allowsHitTesting(false)
            Capsule().fill(pull == 0 ? Color.text3 : Color.text)
                .frame(width: row ? Size.grip.height + Space.nudge : Size.head, height: row ? Size.head : Size.grip.height + Space.nudge)
                .frame(width: row ? Size.control : 2 * Size.head, height: row ? 2 * Size.head : Size.control)
                .contentShape(Rectangle())
                .onTapGesture { choices = true }
                .gesture(DragGesture(coordinateSpace: .global)
                    .onChanged { pull = row ? $0.translation.width : $0.translation.height }
                    .onEnded { _ in
                        withAnimation(Motion.calm) { open.settle(at: long, of: length) }
                        pull = 0
                    })
                .accessibilityElement()
                .accessibilityLabel("הקו בין שתי המחברות")
                .accessibilityHint("הקשה פותחת אפשרויות")
                .accessibilityAddTraits(.isButton)
                .accessibilityAdjustableAction { open.step($0 == .increment ? 1 : -1, along: length) }
                .accessibilityIdentifier("split.line")
                .confirmationDialog("שתי מחברות", isPresented: $choices) { choices(row: row) }
            Color.clear.allowsHitTesting(false)
        }
    }

    @ViewBuilder private func choices(row: Bool) -> some View {
        Button(row ? "החלפת צדדים" : "החלפה בין למעלה ולמטה") { withAnimation(Motion.calm) { open.swap() } }
        Button(row ? "אחת מעל השנייה" : "אחת לצד השנייה") { open.turn() }
        if let first = open.sides.first, let last = open.sides.last {
            Button(row ? "סגירת הצד הימני" : "סגירת החלק העליון") { open.close(first.id) }
            Button(row ? "סגירת הצד השמאלי" : "סגירת החלק התחתון") { open.close(last.id) }
        }
    }

    /// The half of the screen that a notebook in the hand would open in.
    private func landing(_ edge: OpenNotebooks.Edge) -> some View {
        let alignment: Alignment = switch edge {
        case .right: .leading // the line starts at the right
        case .left: .trailing
        case .top: .top
        case .bottom: .bottom
        }
        return RoundedRectangle(cornerRadius: Radius.surface)
            .fill(Color.landing)
            .frame(width: edge.stacked ? nil : size.width / 2, height: edge.stacked ? size.height / 2 : nil)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .allowsHitTesting(false)
    }
}

/// Where in its window a notebook is shown, and what the window wants to know of it.
struct NotebookPlace {
    var side: UUID?
    /// The page it opens on; nil for where it was left.
    var page: UUID?
    /// Where the student was looking on it; nil opens it as wide as the screen.
    var sight: Sight?
    /// The side in use. The keys and the lines that offer a way back are its alone.
    var isActive = true
    /// Opens the list of notebooks.
    var onList: () -> Void = {}
    /// The way to a second notebook beside this one. Nil when there are two, or no room for them.
    var beside: Beside?
    /// Closes this one of two, and the other has the screen. Nil when it is alone.
    var onClose: (() -> Void)?
    var onSight: (Sight?) -> Void = { _ in }
    var onPage: (UUID) -> Void = { _ in }

    struct Beside {
        static let title = "שתי מחברות"
        /// The two as they will lie.
        let icon: String
        /// Opens the list that asks which one.
        let ask: () -> Void
    }
}

/// A notebook held over the open ones opens at the edge it is nearest to.
private struct EdgeDrop: DropDelegate {
    let size: CGSize
    @Binding var edge: OpenNotebooks.Edge?
    let open: (UUID, OpenNotebooks.Edge) -> Void

    func validateDrop(info: DropInfo) -> Bool { NotebookDrag.holds(info.itemProviders(for: [NotebookDrag.type])) }
    func dropEntered(info: DropInfo) { edge = OpenNotebooks.edge(at: info.location, in: size) }
    func dropExited(info: DropInfo) { edge = nil }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let now = OpenNotebooks.edge(at: info.location, in: size)
        if edge != now { edge = now }
        return DropProposal(operation: .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        let at = OpenNotebooks.edge(at: info.location, in: size)
        edge = nil
        return NotebookDrag.take(info.itemProviders(for: [NotebookDrag.type])) { ids in
            if let first = ids.first { open(first, at) }
        }
    }
}

// MARK: Touches that are only watched

/// Says that a finger or the pencil came down inside this view. It takes the touch from no one,
/// holds nothing up, and is no part of what the touch does.
struct TouchWatch: UIViewRepresentable {
    let isOn: Bool
    let touched: () -> Void

    func makeUIView(context: Context) -> Watcher { Watcher() }

    func updateUIView(_ view: Watcher, context: Context) {
        view.touched = touched
        view.touches.isEnabled = isOn
    }

    static func dismantleUIView(_ view: Watcher, coordinator: ()) { view.touches.view?.removeGestureRecognizer(view.touches) }

    final class Watcher: UIView {
        let touches = TouchBegins()
        var touched: () -> Void = {}

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            touches.began = { [weak self] in self?.look(at: $0) }
        }

        required init?(coder: NSCoder) { fatalError("not used from storyboards") }

        // On the window: the pages are no part of this view, which lies behind them.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            touches.view?.removeGestureRecognizer(touches)
            window?.addGestureRecognizer(touches)
        }

        private func look(at touch: UITouch) {
            guard bounds.contains(touch.location(in: self)) else { return }
            // What stands over the pages, a sheet or a list that a key opened, is not this side.
            let over = sequence(first: touch.view as UIResponder?, next: { $0?.next }).contains { ($0 as? UIViewController)?.presentingViewController != nil }
            if !over { touched() }
        }
    }
}

/// Fails as soon as a touch comes down, and has seen where.
final class TouchBegins: UIGestureRecognizer {
    var began: (UITouch) -> Void = { _ in }

    init() {
        super.init(target: nil, action: nil)
        (cancelsTouchesInView, delaysTouchesBegan, delaysTouchesEnded) = (false, false, false)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first { began(touch) }
        state = .failed
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
}
