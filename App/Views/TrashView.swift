import SwiftUI

/// What was deleted in the last 30 days: each row can be put back in its place, or deleted
/// for good by holding its key. Several can be put back at once.
struct TrashView: View {
    @Environment(NotebookStore.self) private var store
    /// The rows chosen while choosing; nil when not choosing.
    @State private var chosen: Set<UUID>?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("מה שנמחק נשאר כאן 30 יום. שחזור מחזיר אותו בדיוק למקומו. כדי למחוק לצמיתות, מחזיקים את המקש עד שהוא מתמלא.")
                    .font(.app(.label))
                    .lineSpacing(4)
                    .foregroundStyle(Color.text2)
                    .padding(.bottom, Space.s4)
                if store.trashItems.count > 1 { choosing }
                ForEach(store.trashItems) { item in
                    row(item)
                    Color.hair.frame(height: Size.hair)
                }
            }
            .padding(.horizontal, LibraryView.margin)
            .padding(.bottom, Space.s9)
        }
    }

    private var choosing: some View {
        HStack(spacing: Space.s4) {
            if let chosen {
                let items = store.trashItems.filter { chosen.contains($0.id) }
                Button(items.isEmpty ? "שחזור" : "שחזור של \(items.count)") {
                    for item in items { store.restore(item) }
                    self.chosen = nil
                }
                .buttonStyle(KeyStyle(filled: true))
                .disabled(items.isEmpty)
                .accessibilityIdentifier("trash.restoreChosen")
                Button { self.chosen = items.isEmpty ? Set(store.trashItems.map(\.id)) : [] } label: {
                    Text(items.isEmpty ? "בחירת הכול" : "ביטול הבחירה").modifier(LinkLook())
                }
                Spacer(minLength: 0)
                Button("סיום") { self.chosen = nil }.buttonStyle(KeyStyle())
            } else {
                Button("בחירה") { chosen = [] }.buttonStyle(KeyStyle()).accessibilityIdentifier("trash.choose")
            }
        }
        .padding(.bottom, Space.s4)
    }

    /// Whether the row is chosen, and the key that chooses it or lets it go.
    @ViewBuilder private func tick(_ item: TrashItem) -> some View {
        if let chosen {
            let on = chosen.contains(item.id)
            Button { self.chosen?.formSymmetricDifference([item.id]) } label: {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.iconBar).foregroundStyle(on ? Color.ink : Color.text3).modifier(TapTarget())
            }
            .accessibilityLabel(item.title)
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }

    private func row(_ item: TrashItem) -> some View {
        HStack(spacing: Space.s4) {
            tick(item)
            if let cover = item.cover {
                // One column for every picture: an upright page stands in it, a slide lies across it.
                PageThumbnail(notebook: item.notebook.id, page: cover)
                    .border(Color(UIColor.pageEdge))
                    .frame(width: cover.size.height < cover.size.width ? 90 : 60)
                    .frame(width: 96)
            }
            VStack(alignment: .leading, spacing: Space.nudge) {
                Text(item.title).font(.app(.body, .medium)).foregroundStyle(Color.text)
                Text(item.details(now: .now)).font(.app(.note)).foregroundStyle(Color.text3).monospacedDigit()
            }
            Spacer(minLength: 12)
            HStack(spacing: Space.s2) {
                Button { store.restore(item) } label: {
                    HStack(spacing: Space.s2) {
                        Image(systemName: "arrow.counterclockwise").font(.iconSmall).foregroundStyle(Color.text2)
                        Text("שחזור")
                    }
                    .font(.app(.label, .medium))
                    .foregroundStyle(Color.text)
                    .padding(.horizontal, Space.s4)
                    .frame(height: Size.control)
                    .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color.edge) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("trash.restore")
                HoldToDelete(name: "מחיקה לצמיתות", square: true) { store.deleteForever(item) } label: {
                    Image(systemName: "trash").font(.iconRow)
                }
                .accessibilityIdentifier("trash.deleteForever")
            }
        }
        .padding(.vertical, Space.s4)
        .padding(.horizontal, Space.s1)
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
            .font(.app(.label, .medium))
            .foregroundStyle(holding ? Color.danger : rest)
            .padding(.horizontal, square ? 0 : Space.s5)
            .frame(minWidth: Size.control, minHeight: Size.control)
            .background(alignment: .leading) {
                // Fills from the side the line starts at.
                GeometryReader { key in
                    Color.danger.opacity(0.22).frame(width: holding ? key.size.width : 0)
                }
            }
            .background(Color(.systemBackground))
            .clipShape(RoundedRectangle(cornerRadius: Radius.key))
            .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(holding ? Color.danger.opacity(0.3) : Color.edge) }
            .contentShape(Rectangle())
            .overlay(alignment: hintBelow ? .bottomTrailing : .topTrailing) {
                if holding {
                    Text("ממשיכים להחזיק כדי למחוק לצמיתות")
                        .font(.app(.note, .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, Space.s3)
                        .frame(height: Space.s9)
                        .background(Color.ink, in: RoundedRectangle(cornerRadius: Radius.key))
                        .fixedSize()
                        .offset(y: hintBelow ? Size.control : -Size.control)
                        .transition(.identity) // there at once, not faded in at the pace the key fills
                }
            }
            .onLongPressGesture(minimumDuration: seconds) {
                holding = false
                action()
            } onPressingChanged: { pressing in
                withAnimation(pressing ? .linear(duration: seconds) : Motion.quick) { holding = pressing }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("מחזיקים עד שהמקש מתמלא")
            .accessibilityAction(named: name, action)
    }
}
