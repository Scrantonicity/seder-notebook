import SwiftUI

/// What was deleted in the last 30 days: each row can be put back in its place, or deleted
/// for good by holding its key.
struct TrashView: View {
    @Environment(NotebookStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("מה שנמחק נשאר כאן 30 יום. שחזור מחזיר אותו בדיוק למקומו. כדי למחוק לצמיתות, מחזיקים את המקש עד שהוא מתמלא.")
                    .font(.app(15))
                    .lineSpacing(4)
                    .foregroundStyle(Color.text2)
                    .padding(.bottom, 18)
                ForEach(store.trashItems) { item in
                    row(item)
                    Color.hair.frame(height: 1)
                }
            }
            .padding(.horizontal, 36)
            .padding(.bottom, 36)
        }
    }

    private func row(_ item: TrashItem) -> some View {
        HStack(spacing: 18) {
            if let cover = item.cover {
                // One column for every picture: an upright page stands in it, a slide lies across it.
                PageThumbnail(notebook: item.notebook.id, page: cover)
                    .border(Color(UIColor.pageEdge))
                    .frame(width: cover.size.height < cover.size.width ? 90 : 60)
                    .frame(width: 96)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.app(16, .medium)).foregroundStyle(Color.text)
                Text(item.details(now: .now)).font(.app(14)).foregroundStyle(Color.text3).monospacedDigit()
            }
            Spacer(minLength: 12)
            HStack(spacing: 10) {
                Button { store.restore(item) } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.counterclockwise").font(.icon(18)).foregroundStyle(Color.text2)
                        Text("שחזור")
                    }
                    .font(.app(15, .medium))
                    .foregroundStyle(Color.text)
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.text.opacity(0.12)) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("trash.restore")
                HoldToDelete(name: "מחיקה לצמיתות", square: true) { store.deleteForever(item) } label: {
                    Image(systemName: "trash").font(.icon(20))
                }
                .accessibilityIdentifier("trash.deleteForever")
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 4)
    }
}

/// The key for what cannot be undone. A tap does nothing: it acts when it is held until it
/// has filled, and says so while it fills.
struct HoldToDelete<Label: View>: View {
    /// What it does, for a reader that cannot see the key.
    let name: String
    /// The key's colour while nobody holds it. Held, it is the colour of what cannot be undone.
    var rest = Color.text2
    /// A key that is only a picture: 44 points square.
    var square = false
    /// The hint opens under the key instead of over it: for a key at the top of the screen.
    var hintBelow = false
    let action: () -> Void
    @ViewBuilder let label: Label
    @State private var holding = false

    private let seconds = 1.2

    var body: some View {
        label
            .font(.app(15.5, .medium))
            .foregroundStyle(holding ? Color.danger : rest)
            .padding(.horizontal, square ? 0 : 20)
            .frame(minWidth: 44, minHeight: 44)
            .background(alignment: .leading) {
                // Fills from the side the line starts at.
                GeometryReader { key in
                    Color.danger.opacity(0.22).frame(width: holding ? key.size.width : 0)
                }
            }
            .background(Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(holding ? Color.danger.opacity(0.3) : Color.text.opacity(0.12)) }
            .contentShape(Rectangle())
            .overlay(alignment: hintBelow ? .bottomTrailing : .topTrailing) {
                if holding {
                    Text("ממשיכים להחזיק כדי למחוק לצמיתות")
                        .font(.app(13.5, .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(Color.ink, in: RoundedRectangle(cornerRadius: 5))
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
