import SwiftUI

/// For five seconds after a page or a notebook went to the trash: what happened, and a way back.
struct UndoToast: View {
    @Environment(NotebookStore.self) private var store

    var body: some View {
        if let trashed = store.lastTrashed {
            HStack(spacing: 18) {
                Text(trashed.message)
                Button { store.undoTrash() } label: {
                    Text("ביטול")
                        .fontWeight(.semibold)
                        .foregroundStyle(Color(red: 0.816, green: 0.773, blue: 0.984))
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(.white)
            .padding(.leading, 22)
            .padding(.trailing, 6)
            .frame(height: 56)
            .background(Color(red: 0.102, green: 0.102, blue: 0.192), in: RoundedRectangle(cornerRadius: 8))
            .shadow(color: .black.opacity(0.3), radius: 15, y: 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: trashed) {
                try? await Task.sleep(for: .seconds(5))
                if !Task.isCancelled { store.lastTrashed = nil }
            }
        }
    }
}
