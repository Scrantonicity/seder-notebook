import SwiftUI

/// What the top bar says of a save that failed, and nothing at any other time: that the writing
/// is saved goes without saying. A tap says more, and offers another try.
struct SaveChip: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @State private var open = false

    static let warning = Color(red: 0.961, green: 0.620, blue: 0.043)
    static let warningGround = Color(red: 0.996, green: 0.953, blue: 0.863)
    static let warningInk = Color(red: 0.478, green: 0.306, blue: 0)

    var body: some View {
        if case .failed = store.saveState {
            Button { open = true } label: {
                HStack(spacing: Space.s2) {
                    Circle().fill(Self.warning).frame(width: Size.dot, height: Size.dot)
                    Text(store.saveState.label)
                }
                .font(.app(.label, .medium))
                .foregroundStyle(Self.warningInk)
                .padding(.horizontal, Space.s4)
                .frame(height: Size.control)
                .background(Self.warningGround, in: RoundedRectangle(cornerRadius: Radius.surface))
                .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Self.warning.opacity(0.45), lineWidth: Size.hair) }
            }
            .buttonStyle(PressStyle())
            .popover(isPresented: $open) { SaveDetails().presented(with: store, thumbnails) }
            .transition(.opacity)
        }
    }
}

extension SaveState {
    /// What to do about a picture, or a page's text and pictures, that could not be stored.
    /// Nothing tries those again, so nothing here says that it will be. Nil for what the store
    /// does go on trying to write.
    var byHand: String? {
        guard case .failed(let reason) = self else { return nil }
        if reason == NotebookStore.notKept { return "הדף נשאר כמו שהיה. אפשר לעשות את השינוי שוב." }
        guard reason.hasPrefix(NotebookStore.pictureNotAdded) else { return nil }
        return reason.hasSuffix(NotebookStore.noSpace)
            ? "\(NotebookStore.noSpace) אחרי שיתפנה מקום אפשר להוסיף את התמונה שוב."
            : "שאר הדף לא השתנה. אפשר להוסיף את התמונה שוב."
    }
}

/// What a tap on it opens: the state in full sentences, with another try.
struct SaveDetails: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @State private var storageOpen = false

    var body: some View {
        if case .failed(let reason) = store.saveState {
            let byHand = store.saveState.byHand
            let noSpace = reason.hasSuffix(NotebookStore.noSpace)
            VStack(alignment: .leading, spacing: 0) {
                Text(byHand == nil ? "השינויים מאז \(SaveState.time(store.lastSaved)) עוד לא נשמרו" : store.saveState.label)
                    .font(.app(.heading, .medium))
                    .foregroundStyle(Color.text)
                Text(byHand ?? "\(reason) ננסה לשמור שוב כל כמה שניות. אפשר להמשיך לכתוב, אבל לא לסגור את האפליקציה עד שזה יישמר.")
                    .padding(.top, Space.s2)
                if byHand == nil || noSpace {
                    HStack(spacing: Space.s2) {
                        if byHand == nil {
                            Button("לנסות עכשיו") { store.retryFailedSaves() }
                                .buttonStyle(KeyStyle(filled: true, wide: true))
                        }
                        // Only when room is what is missing.
                        if noSpace {
                            Button("לפנות מקום") { storageOpen = true }
                                .buttonStyle(KeyStyle(wide: true))
                        }
                    }
                    .padding(.top, Space.s4)
                }
            }
            .frame(width: 316, alignment: .leading)
            .font(.app(.label))
            .lineSpacing(4)
            .foregroundStyle(Color.text2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Space.s6)
            .padding(.vertical, Space.s5)
            .sheet(isPresented: $storageOpen) { StorageSheet().presented(with: store, thumbnails) }
        }
    }
}

/// In an open notebook, while the iPad is nearly full: how much is left, before a save fails for it.
/// A tap opens what takes the room, and it is not said again until the notebook is opened again.
struct LowRoomChip: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(\.scenePhase) private var phase
    @State private var room: Int?
    @State private var open = false
    @State private var seen = false
    /// Then `SaveChip` says it.
    private var failed: Bool { if case .failed = store.saveState { true } else { false } }

    var body: some View {
        // A stack and not a group: with nothing in it there is still a view to ask from.
        VStack(spacing: 0) {
            if let room, Storage.isLow(room), !seen, !failed {
                Button { open = true } label: {
                    Text("נשארו באייפד רק \(Words.weight(room)). כדאי לפנות מקום")
                        .font(.app(.label, .medium))
                        .foregroundStyle(SaveChip.warningInk)
                        .padding(.horizontal, Space.s4)
                        .frame(height: Size.control)
                        .background(SaveChip.warningGround, in: RoundedRectangle(cornerRadius: Radius.surface))
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("notebook.lowRoom")
                .transition(.opacity)
            }
        }
        .task(id: phase) { if phase != .background { room = await LowRoomLine.room(store) } }
        .sheet(isPresented: $open, onDismiss: { seen = true }) { StorageSheet().presented(with: store, thumbnails) }
    }
}
