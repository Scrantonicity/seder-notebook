import SwiftUI

/// What was deleted in the last 30 days: each row can be put back in its place, or deleted
/// for good by holding its key.
struct TrashView: View {
    @Environment(NotebookStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("מה שנמחק נשאר כאן 30 יום. שחזור מחזיר אותו בדיוק למקומו. כדי למחוק לצמיתות, מחזיקים את המקש עד שהוא מתמלא.")
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 20)
                ForEach(store.trashItems) { item in
                    row(item)
                    Divider()
                }
            }
            .padding(.horizontal, 36)
            .padding(.bottom, 36)
        }
    }

    private func row(_ item: TrashItem) -> some View {
        HStack(spacing: 20) {
            if let cover = item.cover {
                PageThumbnail(notebook: item.notebook.id, page: cover)
                    .frame(width: 60, height: 84)
                    .border(Color.primary.opacity(0.13))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.headline)
                Text(item.details(now: .now)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 12)
            Button("שחזור", systemImage: "arrow.counterclockwise") { store.restore(item) }
                .buttonStyle(KeyStyle())
                .accessibilityIdentifier("trash.restore")
            HoldToDelete(name: "מחיקה לצמיתות") { store.deleteForever(item) } label: {
                Image(systemName: "trash")
            }
            .accessibilityIdentifier("trash.deleteForever")
        }
        .padding(.vertical, 14)
    }
}

/// The key for what cannot be undone. A tap does nothing: it acts when it is held until it
/// has filled, and says so while it fills.
struct HoldToDelete<Label: View>: View {
    /// What it does, for a reader that cannot see the key.
    let name: String
    /// The hint opens under the key instead of over it: for a key at the top of the screen.
    var hintBelow = false
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var holding = false

    private let seconds = 1.2

    var body: some View {
        label
            .modifier(KeyLook(tint: .danger))
            .background(alignment: .leading) {
                // Fills from the side the line starts at.
                GeometryReader { key in
                    Color.danger.opacity(0.2).frame(width: holding ? key.size.width : 0)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: hintBelow ? .bottomTrailing : .topTrailing) {
                if holding {
                    Text("ממשיכים להחזיק כדי למחוק לצמיתות")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background(Color.ink, in: RoundedRectangle(cornerRadius: 6))
                        .fixedSize()
                        .offset(y: hintBelow ? 44 : -44)
                        .transition(.identity) // there at once, not faded in at the pace the key fills
                }
            }
            .onLongPressGesture(minimumDuration: seconds) {
                holding = false
                action()
            } onPressingChanged: { pressing in
                withAnimation(pressing ? .linear(duration: seconds) : .easeOut(duration: 0.15)) { holding = pressing }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("מחזיקים עד שהמקש מתמלא")
            .accessibilityAction(named: name, action)
    }
}
