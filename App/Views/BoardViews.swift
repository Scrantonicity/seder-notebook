import SwiftUI

/// What a board is called and shown by, wherever a notebook would show its pages.
extension Words {
    static let newBoard = "לוח חדש"
    static let boardIcon = "rectangle.dashed"
}

extension PageBar {
    /// A board has no pages and no paper: of the bar's keys only sharing stays.
    var ofBoard: PageBar { PageBar(keys: keys.filter { $0 == .share }, more: more.filter { $0 == .share }, title: title) }
}

/// How a board is shown and what lies under the ink: how close, all of it on one screen, back
/// to what is written, dots or lines or nothing, and whether the ink is drawn to the dots.
struct BoardMenu: View {
    @Environment(NotebookStore.self) private var store
    let notebook: Notebook
    let canvas: CanvasHandle
    let onFocus: () -> Void
    @AppStorage(InputSettings.inkToDots) private var inkToDots = false
    @AppStorage(InputSettings.statusBar) private var statusBar = true

    var body: some View {
        Menu {
            Menu("זום", systemImage: "plus.magnifyingglass") {
                ForEach(Board.zooms, id: \.self) { zoom in
                    Button(Self.name(of: zoom)) { canvas.view?.zoom(to: zoom) }
                }
            }
            Button("כל הלוח על המסך", systemImage: "arrow.up.left.and.down.right.magnifyingglass") { canvas.view?.showAllAsked() }
            Button(Self.back, systemImage: "scope") { canvas.view?.backToContent() }
            Picker("רקע הלוח", selection: ground) {
                Label("נקודות", systemImage: "circle.grid.3x3").tag(Paper.dotted)
                Label("שורות", systemImage: "line.3.horizontal").tag(Paper.lined)
                Label("חלק", systemImage: "square").tag(Paper.blank)
            }
            .pickerStyle(.inline)
            Toggle("קווים נצמדים לנקודות", systemImage: "dot.squareshape.split.2x2", isOn: $inkToDots)
                .disabled(notebook.livePages.first?.paper != .dotted)
            Toggle("שעון וסוללה", systemImage: "battery.75percent", isOn: $statusBar)
            Button("רק הלוח", systemImage: "arrow.up.left.and.arrow.down.right", action: onFocus)
        } label: {
            Image(systemName: Words.boardIcon).modifier(BarKeyLook())
        }
        .accessibilityLabel("תצוגת הלוח")
        .accessibilityIdentifier("notebook.board")
    }

    static let back = "חזרה לתוכן"

    /// "50%".
    static func name(of zoom: CGFloat) -> String { "\(Int((zoom * 100).rounded()))%" }

    private var ground: Binding<Paper> {
        Binding(get: { notebook.livePages.first?.paper ?? .dotted }, set: { paper in
            guard let page = notebook.livePages.first, page.paper != paper else { return }
            store.setPaper(paper, color: page.paperColor, pages: nil, in: notebook.id)
        })
    }
}

/// What a board asks of the screen of its notebook: its own bar of tools, and that it goes
/// away as it is left when nothing was put on it.
struct OnBoard: ViewModifier {
    @Environment(NotebookStore.self) private var store
    let notebook: Notebook
    let tools: ToolState
    let canvas: CanvasHandle
    /// Another screen stands over the notebook, which is not left.
    let covered: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: notebook.isBoard, initial: true) { _, on in tools.stand(onBoard: on) }
            .onDisappear {
                guard notebook.isBoard, !covered else { return }
                canvas.view?.flush() // the first stroke may not be on disk yet
                store.dropEmptyBoard(notebook.id)
            }
    }
}

/// Over a board: the way back when nothing of it is in sight, and a word when all of it does
/// not fit one screen.
struct BoardChips: View {
    let canvas: CanvasHandle

    var body: some View {
        VStack(spacing: Space.s2) {
            if canvas.board.isSpread {
                Text("הלוח רחב מדי למסך אחד. מוצג מה שנכתב אחרון.")
                    .multilineTextAlignment(.center)
                    .modifier(ChipLook())
                    .accessibilityIdentifier("board.spread")
                    .transition(.opacity)
            }
            if canvas.board.isAway {
                Button { canvas.view?.backToContent() } label: {
                    HStack(spacing: Space.s2) {
                        Image(systemName: "scope").font(.iconSmall).foregroundStyle(Color.text2)
                        Text(BoardMenu.back)
                    }
                    .modifier(ChipLook())
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("board.back")
                .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: canvas.board.isAway)
        .animation(Motion.quick, value: canvas.board.isSpread)
        .onChange(of: canvas.board.isSpread) { _, on in
            if on { AccessibilityNotification.Announcement("הלוח רחב מדי למסך אחד").post() }
        }
    }
}

/// A word that floats over the board.
private struct ChipLook: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.app(.label, .medium))
            .foregroundStyle(Color.text)
            .padding(.horizontal, Space.s4)
            .frame(minHeight: Size.control)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.surface))
            .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
            .modifier(Lifted())
    }
}
