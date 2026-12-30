import SwiftUI

/// What a board is called and shown by, wherever a notebook would show its pages.
extension Words {
    static let newBoard = "לוח חדש"
    static let boardIcon = "rectangle.dashed"
}

/// How a board is shown and what lies under the ink: how close, all of it on one screen, back
/// to what is written, dots or lines or nothing, and whether the ink is drawn to the dots.
struct BoardMenu: View {
    @Environment(NotebookStore.self) private var store
    let notebook: Notebook
    let canvas: CanvasHandle
    /// Whether a light board is shown dark.
    @Binding var night: Bool
    let onFocus: () -> Void
    @AppStorage(InputSettings.inkToDots) private var inkToDots = false
    @AppStorage(InputSettings.statusBar) private var statusBar = false

    var body: some View {
        Menu("תצוגת הלוח", icon: Words.boardIcon) {
            Menu("זום", icon: "plus.magnifyingglass") {
                ForEach(Board.zooms, id: \.self) { zoom in
                    Button(Self.name(of: zoom)) { canvas.view?.zoom(to: zoom) }
                }
            }
            Button("כל הלוח על המסך", icon: "arrow.up.left.and.down.right.magnifyingglass") { canvas.view?.showAllAsked() }
            Button(Self.back, icon: "scope") { canvas.view?.backToContent() }
            Picker("רקע הלוח", selection: ground) {
                Label("נקודות", icon: "circle.grid.3x3").tag(Paper.dotted)
                Label("שורות", icon: "line.3.horizontal").tag(Paper.lined)
                Label("חלק", icon: "square").tag(Paper.blank)
            }
            .pickerStyle(.inline)
            Toggle("קווים נצמדים לנקודות", icon: "dot.squareshape.split.2x2", isOn: $inkToDots)
                .disabled(notebook.livePages.first?.paper != .dotted)
            Toggle("מצב לילה", icon: "moon", isOn: $night)
            Toggle("שעון וסוללה", icon: "battery.75percent", isOn: $statusBar)
            Button("רק הלוח", icon: "arrow.up.left.and.arrow.down.right", action: onFocus)
        }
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
    /// The notebooks on the screens of the app, each once for every place it is shown in.
    private static let shown = NSCountedSet()
    /// It went to the trash from under this screen, which may be seen until after it was taken back.
    @State private var trashed = false

    func body(content: Content) -> some View {
        content
            .onChange(of: notebook.isBoard, initial: true) { _, on in tools.stand(onBoard: on) }
            .onChange(of: notebook.deletedAt) { _, date in if date != nil { trashed = true } }
            .onAppear { Self.shown.add(notebook.id) }
            .onDisappear {
                Self.shown.remove(notebook.id)
                guard notebook.isBoard else { return }
                canvas.view?.flush() // the first stroke may not be on disk yet, and the other half may go with this one
                // While the other half or another window shows it, it is not left.
                guard !covered, !trashed, !Self.shown.contains(notebook.id) else { return }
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
                        Image(icon: "scope").font(.iconSmall).foregroundStyle(Color.text2)
                        Text(BoardMenu.back)
                    }
                    .modifier(ChipLook())
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("board.back")
                .transition(.opacity.lettingGo)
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
            .modifier(FloatBox())
    }
}
