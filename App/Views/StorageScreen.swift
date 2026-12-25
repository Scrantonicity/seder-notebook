import SwiftUI

/// What takes room: how much is left on the iPad, what the notebooks take by kind, the heaviest
/// of them, and the trash, which can be emptied here.
struct StorageScreen: View {
    @Environment(NotebookStore.self) private var store
    @State private var storage: Storage?
    @State private var room: Int?
    /// How many of the notebooks are listed.
    private static let most = 20

    var body: some View {
        Form {
            Section {
                LabeledContent("פנוי באייפד", value: room.map(Words.weight) ?? "לא ידוע")
                    .foregroundStyle(Storage.isLow(room) ? Color.caution : Color.text)
                    .accessibilityIdentifier("storage.room")
                LabeledContent("המחברות תופסות", value: storage.map { Words.weight($0.total) } ?? "בודקים…")
                    .accessibilityIdentifier("storage.total")
            } footer: {
                Text("כשנשאר באייפד פחות מ־\(Words.weight(Storage.low)), הספרייה אומרת זאת. גרסאות קודמות לא נשמרות כשנשאר פחות מ־\(Words.weight(History.room)).")
            }
            if let storage {
                Section("מה תופס מקום") {
                    ForEach(Storage.Kind.allCases.filter { storage.kinds[$0, default: 0] > 0 }) { kind in
                        LabeledContent(kind.title, value: Words.weight(storage.kinds[kind, default: 0]))
                    }
                }
                let heaviest = store.liveNotebooks.sorted { storage.notebooks[$0.id, default: 0] > storage.notebooks[$1.id, default: 0] }.prefix(Self.most)
                if !heaviest.isEmpty {
                    Section("המחברות הכבדות") {
                        ForEach(heaviest) { LabeledContent($0.title, value: Words.weight(storage.notebooks[$0.id, default: 0])) }
                    }
                }
            }
            if !store.trashItems.isEmpty {
                Section {
                    HoldToDelete(name: "ריקון הסל", rest: .danger) { store.emptyTrash() } label: { Text("ריקון הסל") }
                        .accessibilityIdentifier("storage.emptyTrash")
                } footer: {
                    Text("מחזיקים את המקש עד שהוא מתמלא. מה שבסל נמחק לתמיד.")
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("מקום באייפד")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.trashItems.map(\.id)) {
            room = await LowRoomLine.room(store)
            let measured = await Storage.measure(store.notebooks.map(Storage.Book.init), in: store.directory)
            if !Task.isCancelled { storage = measured }
        }
    }
}

/// The same by itself, with its own way out: from the line over the notebooks, and from a save that
/// failed for want of room.
struct StorageSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "מקום באייפד") {
                RoundKey("סגירה", "xmark", raised: true) { dismiss() }
            } trailing: { EmptyView() }
            StorageScreen()
        }
        .background(Color.ground)
    }
}

/// Over the notebooks, while the iPad is nearly full: how much is left, and the way to what takes it.
struct LowRoomLine: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.scenePhase) private var phase
    let show: () -> Void
    @State private var room: Int?

    var body: some View {
        Group {
            if let room, Storage.isLow(room) {
                Button(action: show) {
                    HStack(spacing: Space.s3) {
                        Image(icon: "externaldrive.badge.exclamationmark").font(.iconRow).foregroundStyle(Color.caution)
                        Text("נשארו באייפד רק \(Words.weight(room)). כשלא יישאר מקום, אי אפשר יהיה לשמור.")
                            .font(.app(.label))
                            .foregroundStyle(Color.text)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: Space.s2)
                        Text("מה תופס מקום").modifier(LinkLook())
                    }
                    .padding(.horizontal, Space.s4)
                    .frame(minHeight: Size.control)
                    .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color.edge) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .padding(.horizontal, LibraryView.margin)
                .padding(.bottom, Space.s5)
                .accessibilityIdentifier("library.lowRoom")
            }
        }
        // Read when the library comes on screen and when the app comes back, not while it stands.
        .task(id: phase) { if phase != .background { room = await Self.room(store) } }
    }

    /// A picture of the line has a made-up number.
    static func room(_ store: NotebookStore) async -> Int? {
        if Launch.sample?.hasPrefix("low-room") == true { return 320_000_000 }
        return await Storage.room(at: store.directory)
    }
}
