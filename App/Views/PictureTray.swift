import ImageIO
import SwiftUI
import UIKit

/// Pictures on their way to the page, while the student sets their order: several that were
/// chosen together, or photos taken one after the other.
@Observable
final class PictureTray {
    struct Item: Identifiable {
        let id = UUID()
        /// The bytes are read when they are needed, so a dozen large photos are not all in memory.
        let read: () async throws -> Data
        var small: UIImage?
        var isBroken = false
    }

    /// The camera's photos in one go.
    static let most = 10

    var items: [Item] = []
    /// Whether the camera can add to them.
    let shoots: Bool

    init(_ sources: [() async throws -> Data] = [], shoots: Bool = false) {
        items = sources.map { Item(read: $0) }
        self.shoots = shoots
    }

    var hasRoom: Bool { items.count < Self.most }

    /// A photo is packed at once and away from the main thread: as it comes from the camera it
    /// is tens of megabytes.
    func add(_ photo: UIImage) {
        guard hasRoom else { return }
        let packed = Task { try await Self.packed(photo) }
        items.append(Item(read: { try await packed.value }))
    }

    /// Small ones to tell the pictures apart, one after the other.
    func look() async {
        while let at = items.firstIndex(where: { $0.small == nil && !$0.isBroken }) {
            let id = items[at].id
            let small = try? await Self.small(items[at].read())
            guard !Task.isCancelled else { return }
            guard let now = items.firstIndex(where: { $0.id == id }) else { continue } // taken out meanwhile
            (items[now].small, items[now].isBroken) = (small, small == nil)
        }
    }

    @concurrent private static func packed(_ photo: UIImage) async throws -> Data {
        guard let data = photo.jpegData(compressionQuality: 0.9) else { throw PictureError.unreadable }
        return data
    }

    @concurrent private static func small(_ data: Data) async -> UIImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: Size.trayPicture * 3]
        return CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }.map { UIImage(cgImage: $0) }
    }
}

/// A tray is itself and no other, whatever is in it.
extension PictureTray: nonisolated Hashable {
    nonisolated static func == (one: PictureTray, other: PictureTray) -> Bool { one === other }
    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

/// The pictures in the order they go in, to be dragged into another or taken out.
struct TraySheet: View {
    let tray: PictureTray
    let add: ([() async throws -> Data]) -> Void
    @State private var shooting = false

    var body: some View {
        BlockScreen(title: tray.items.count == 1 ? "תמונה אחת" : "\(tray.items.count) תמונות", action: "הוספה", ready: !tray.items.isEmpty,
                    done: { add(tray.items.map(\.read)) }) {
            List {
                Section {
                    ForEach(Array(tray.items.enumerated()), id: \.element.id) { place, item in row(item, place + 1) }
                        .onMove { tray.items.move(fromOffsets: $0, toOffset: $1) }
                        .onDelete { tray.items.remove(atOffsets: $0) }
                } footer: {
                    if tray.items.count > 1 { Text("התמונות ייכנסו לדף בסדר הזה. כדי לשנות אותו, גוררים שורה.") }
                }
                if tray.shoots {
                    Button("צילום נוסף", systemImage: "camera") { shooting = true }
                        .disabled(!tray.hasRoom)
                        .accessibilityIdentifier("tray.shoot")
                }
            }
            .environment(\.editMode, .constant(.active))
        }
        .interactiveDismissDisabled(tray.shoots) // photos that were taken are nowhere else
        .task(id: tray.items.count) { await tray.look() }
        .fullScreenCover(isPresented: $shooting) {
            Camera { photo in
                shooting = false
                if let photo { tray.add(photo) }
            }
            .ignoresSafeArea()
        }
    }

    private func row(_ item: PictureTray.Item, _ place: Int) -> some View {
        HStack(spacing: Space.s3) {
            ZStack {
                Color.desk
                if let small = item.small {
                    Image(uiImage: small).resizable().scaledToFit()
                } else if item.isBroken {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.text2)
                } else {
                    ProgressView()
                }
            }
            .frame(width: Size.trayPicture, height: Size.trayPicture)
            .clipShape(.rect(cornerRadius: Radius.small))
            Text(item.isBroken ? "תמונה \(place) לא נפתחה" : "תמונה \(place)").foregroundStyle(Color.text)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.isBroken ? "תמונה \(place) לא נפתחה" : "תמונה \(place)")
    }
}
