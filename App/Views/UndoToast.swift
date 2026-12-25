import SwiftUI

/// For five seconds after a page or a notebook went to the trash, or pages were changed: what
/// happened, and a way back.
struct UndoToast: View {
    @Environment(NotebookStore.self) private var store
    /// Done before anything is taken back: what is on the canvas goes to disk.
    var before: () -> Void = {}

    var body: some View {
        if let trashed = store.lastTrashed {
            HStack(spacing: Space.s4) {
                Text(trashed.message)
                Button {
                    before()
                    store.undoTrash()
                } label: {
                    Text("ביטול")
                        .font(.app(.label, .medium))
                        .foregroundStyle(Color(red: 0.816, green: 0.773, blue: 0.984))
                        .padding(.horizontal, Space.s4)
                        .frame(height: Size.control)
                        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: Radius.key))
                }
                .buttonStyle(PressStyle())
            }
            .font(.app(.label, .medium))
            .foregroundStyle(.white)
            .padding(.leading, Space.s6)
            .padding(.trailing, Space.s2)
            .frame(height: Size.toast)
            .background(Color(red: 0.102, green: 0.102, blue: 0.192), in: RoundedRectangle(cornerRadius: Radius.surface))
            .modifier(Lifted())
            .modifier(FlicksAway { store.lastTrashed = nil })
            .transition(.opacity.combined(with: .offset(y: Motion.rise)))
            .task(id: trashed) {
                try? await Task.sleep(for: Launch.messageStands)
                if !Task.isCancelled { store.lastTrashed = nil }
            }
        }
    }
}

/// A message that stands over the page goes with a flick, whichever way the finger throws it.
struct FlicksAway: ViewModifier {
    let gone: () -> Void
    @Environment(\.layoutDirection) private var direction
    @State private var pull = CGSize.zero
    @State private var isGone = false

    /// Where it flies to when it is let go on its way to `end`; nil when it was hardly moved, and comes back.
    static func flight(_ end: CGSize) -> CGSize? {
        let far = hypot(end.width, end.height)
        guard far > Size.toast else { return nil }
        return CGSize(width: end.width / far * 500, height: end.height / far * 500)
    }

    func body(content: Content) -> some View {
        content
            .environment(\.layoutDirection, direction)
            .contentShape(Rectangle())
            .offset(pull)
            .opacity(isGone ? 0 : 1)
            .allowsHitTesting(!isGone)
            .gesture(DragGesture(minimumDistance: Space.s1, coordinateSpace: .global)
                .onChanged { drag in withAnimation(Motion.held) { pull = drag.translation } }
                .onEnded { drag in
                    guard let flight = Self.flight(drag.predictedEndTranslation) else { return withAnimation(Motion.land) { pull = .zero } }
                    withAnimation(.easeOut(duration: 0.25)) { (pull, isGone) = (Motion.isStill ? pull : flight, true) } completion: { gone() }
                })
            .environment(\.layoutDirection, .leftToRight) // the finger's way is the screen's, whatever the language
            .accessibilityAction(.escape, gone)
    }
}
