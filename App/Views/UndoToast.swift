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
            .transition(.opacity.combined(with: .offset(y: Motion.rise)))
            .task(id: trashed) {
                try? await Task.sleep(for: .seconds(5))
                if !Task.isCancelled { store.lastTrashed = nil }
            }
        }
    }
}
