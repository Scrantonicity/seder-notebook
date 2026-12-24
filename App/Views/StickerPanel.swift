import ImageIO
import PencilKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// A picture on its way to be a sticker, before it has a name.
nonisolated struct StickerDraft: Hashable, Identifiable {
    let id = UUID()
    let data: Data
    /// How wide it lay on the page. Nil: it was on none.
    var width: Double?
    var title = ""
    var pack: UUID?

    static func == (one: StickerDraft, other: StickerDraft) -> Bool { one.id == other.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension PageObjects {
    /// The panel, at the last used ones, or at a collection while none was used.
    func openStickers() {
        guard let shelf = layer?.store.stickers else { return }
        do {
            try shelf.give(StickerArt.labels, StickerArt.labelPack)
            try shelf.give(StickerArt.signs, StickerArt.signPack)
            try shelf.give(StickerArt.numbers, StickerArt.numberPack)
        } catch { trouble = "המדבקות המוכנות לא נוספו. \(NotebookStore.noSpace)" }
        stickers = shelf.recent.isEmpty ? shelf.packs.first.map { .pack($0.id) } ?? .all : .recent
    }
}

extension ElementLayer {
    /// The chosen element as a sticker. A picture is first asked about: its background can go.
    func keepAsSticker(_ element: PageElement) {
        guard element.picture != nil else { return _ = makeSticker(of: [element], named: element.letters?.plain.prefix(40).description ?? "") }
        guard let made = StickerArt.picture(of: [element], ink: PKDrawing(), media: underlay.media) else {
            objects?.trouble = PictureError.unreadable.localizedDescription
            return
        }
        objects?.media = .sticker(StickerDraft(data: made.picture.data, width: made.width, title: element.picture?.look?.caption ?? ""))
    }

    /// What the student finished in `StickerMaker`.
    func keep(_ draft: StickerDraft) {
        do {
            try store.stickers.add(PictureFile(draft.data), title: draft.title, width: draft.width, to: draft.pack)
            objects?.stickers = .pack(draft.pack ?? StickerShelf.mine)
        } catch {
            objects?.trouble = "המדבקה לא נשמרה. \(NotebookStore.noSpace)"
        }
    }
}

/// The stickers beside the page: a tap puts one where the student looks, and a drag where they
/// let go. It stays open, so that several go in one after the other.
struct StickerPanel: View {
    let shelf: StickerShelf
    let objects: PageObjects
    @Binding var place: StickerPlace
    @State private var query = ""
    /// Those that were ticked; nil while a tap puts a sticker on the page.
    @State private var ticked: Set<UUID>?
    @State private var dragged: UUID?
    @State private var asking = false
    @State private var photo: PhotosPickerItem?
    /// What a name is being given to, and what is about to be deleted.
    @State private var naming: Named?
    @State private var name = ""
    @State private var leaving: Named?

    private enum Named: Equatable {
        case sticker(UUID), pack(UUID), newPack, stickers(Set<UUID>)
    }

    private var shown: [Sticker] { query.trimmingCharacters(in: .whitespaces).isEmpty ? shelf.stickers(in: place) : shelf.search(query) }
    private var pack: UUID? { if case .pack(let id) = place { id } else { nil } }

    var body: some View {
        VStack(spacing: 0) {
            head
            TextField("חיפוש מדבקה", text: $query)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.search)
                .padding(.horizontal, Space.s3)
                .accessibilityIdentifier("stickers.search")
            places
            Divider()
            grid
            if let ticked { Divider(); actions(ticked) }
        }
        .frame(width: Size.stickers.width)
        .frame(maxHeight: Size.stickers.height)
        .background(Color(.systemBackground))
        .clipShape(.rect(cornerRadius: Radius.surface))
        .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
        .modifier(Lifted())
        .environment(\.layoutDirection, .rightToLeft)
        .photosPicker(isPresented: $asking, selection: $photo, matching: .images)
        .onChange(of: photo) { _, chosen in
            guard let chosen else { return }
            photo = nil
            Task { draft(try? await chosen.loadTransferable(type: Data.self)) }
        }
        .alert(naming == .newPack ? "אוסף חדש" : "שינוי שם", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } }), presenting: naming) { what in
            TextField("שם", text: $name)
            Button("שמירה") { rename(what) }
            Button("ביטול", role: .cancel) {}
        }
        .confirmationDialog(question, isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }), titleVisibility: .visible, presenting: leaving) { what in
            Button("מחיקה", role: .destructive) { remove(what) }
            Button("ביטול", role: .cancel) {}
        } message: { _ in Text("מדבקות שכבר נמצאות בדפים יישארו שם.") }
        .accessibilityIdentifier("stickers")
    }

    // MARK: Its parts

    private var head: some View {
        HStack(spacing: 0) {
            key("סגירת המדבקות", "xmark") { objects.stickers = nil }
            Text("מדבקות").font(.app(.heading, .medium)).frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
            key(ticked == nil ? "בחירת כמה מדבקות" : "סיום הבחירה", ticked == nil ? "checkmark.circle" : "checkmark.circle.fill") { ticked = ticked == nil ? [] : nil }
            Menu {
                Button("מדבקה מתמונה…", systemImage: "photo") { asking = true }
                Button("אוסף חדש…", systemImage: "folder.badge.plus") { ask(.newPack, "") }
            } label: { Image(systemName: "plus").frame(width: Size.control, height: Size.control).contentShape(Rectangle()) }
                .accessibilityLabel("מדבקה או אוסף חדש")
                .accessibilityIdentifier("stickers.new")
        }
        .foregroundStyle(Color.text)
    }

    private var places: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.s2) {
                chip("אחרונות", .recent)
                chip("מסומנות", .starred)
                ForEach(shelf.packs) { pack in
                    chip(pack.title, .pack(pack.id))
                        .contextMenu {
                            Button("שינוי שם…", systemImage: "pencil") { ask(.pack(pack.id), pack.title) }
                            if pack != shelf.packs.first { Button("הזזה קדימה", systemImage: "arrow.right") { attempt { try shelf.movePack(pack.id, by: -1) } } }
                            if pack != shelf.packs.last { Button("הזזה אחורה", systemImage: "arrow.left") { attempt { try shelf.movePack(pack.id, by: 1) } } }
                            Button("מחיקת האוסף…", systemImage: "trash", role: .destructive) { leaving = .pack(pack.id) }
                        }
                        .onDrop(of: [.image], isTargeted: nil) { land($0, before: nil, in: pack.id) }
                }
                chip("הכול לפי א״ב", .all)
            }
            .padding(.horizontal, Space.s3)
        }
        .scrollIndicators(.hidden)
        .padding(.vertical, Space.s1)
    }

    private func chip(_ title: String, _ to: StickerPlace) -> some View {
        let isOn = place == to && query.isEmpty
        return Button {
            (place, query) = (to, "")
        } label: {
            Text(title).font(.app(.label, isOn ? .medium : .regular)).lineLimit(1)
                .padding(.horizontal, Space.s3).frame(minHeight: Size.iconBox)
                .background(isOn ? Color.marker : Color.desk, in: Capsule())
                .frame(minHeight: Size.control).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .foregroundStyle(Color.text)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var grid: some View {
        ScrollView {
            if shown.isEmpty { Text(empty).font(.app(.label)).foregroundStyle(Color.text2).multilineTextAlignment(.center).padding(Space.s6) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Size.sticker), spacing: Space.s2)], spacing: Space.s2) {
                ForEach(shown) { cell($0) }
            }
            .padding(Space.s3)
        }
        .frame(maxHeight: .infinity)
        // A picture of another app, dragged here, becomes a sticker.
        .onDrop(of: [.image], isTargeted: nil) { land($0, before: nil, in: pack) }
    }

    private var empty: String {
        if !query.isEmpty { return "לא נמצאה מדבקה בשם הזה." }
        return switch place {
        case .recent: "המדבקות האחרונות שהיו בשימוש יופיעו כאן."
        case .starred: "לחיצה ארוכה על מדבקה וסימון בכוכב מביאים אותה לכאן."
        case .all, .pack: "אין כאן מדבקות. אפשר ליצור מדבקה מתמונה, או לבחור משהו בדף ולשמור אותו כמדבקה."
        }
    }

    private func cell(_ sticker: Sticker) -> some View {
        let isTicked = ticked?.contains(sticker.id) == true
        return Button {
            if ticked == nil { objects.layer?.add([sticker]) } else if isTicked { ticked?.remove(sticker.id) } else { ticked?.insert(sticker.id) }
        } label: {
            VStack(spacing: Space.nudge) {
                StickerPicture(file: shelf.file(sticker)).frame(height: Size.sticker - Space.s4)
                Text(sticker.title).font(.app(.small)).lineLimit(1).foregroundStyle(Color.text2)
            }
            .padding(Space.s1)
            .frame(maxWidth: .infinity)
            .background(isTicked ? Color.marker : .clear, in: RoundedRectangle(cornerRadius: Radius.key))
            .overlay(alignment: .topLeading) {
                if sticker.isStarred { Image(systemName: "star.fill").font(.iconTiny).foregroundStyle(Color.text2).padding(Space.nudge) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(sticker.title + (sticker.isStarred ? ", מסומנת" : ""))
        .accessibilityHint(ticked == nil ? "הוספה לדף" : "")
        .accessibilityAddTraits(isTicked ? .isSelected : [])
        .contextMenu { choices(sticker) }
        .onDrag {
            dragged = sticker.id
            return Self.parcel(shelf.file(sticker), sticker.id)
        }
        .onDrop(of: [.image], isTargeted: nil) { land($0, before: sticker.id, in: pack) }
    }

    @ViewBuilder private func choices(_ sticker: Sticker) -> some View {
        Button(sticker.isStarred ? "ביטול הסימון" : "סימון בכוכב", systemImage: sticker.isStarred ? "star.slash" : "star") { attempt { try shelf.star(!sticker.isStarred, [sticker.id]) } }
        Button("שינוי שם…", systemImage: "pencil") { ask(.sticker(sticker.id), sticker.title) }
        if let pack, query.isEmpty, let first = shown.first, first != sticker {
            Button("הזזה להתחלה", systemImage: "arrow.up.to.line") { attempt { try shelf.put([sticker.id], before: first.id, in: pack) } }
        }
        moving([sticker.id])
        Button("מחיקה…", systemImage: "trash", role: .destructive) { leaving = .stickers([sticker.id]) }
    }

    private func moving(_ ids: Set<UUID>) -> some View {
        Menu("העברה לאוסף", systemImage: "folder") {
            ForEach(shelf.packs) { pack in
                Button(pack.title) {
                    attempt { try shelf.put(shown.map(\.id).filter(ids.contains), in: pack.id) }
                    if ticked != nil { ticked = [] }
                }
            }
        }
    }

    private func actions(_ ids: Set<UUID>) -> some View {
        HStack(spacing: 0) {
            Button("הוספה לדף") {
                objects.layer?.add(shown.filter { ids.contains($0.id) })
                ticked = nil
            }
            .buttonStyle(KeyStyle(filled: true))
            Spacer(minLength: 0)
            key("סימון בכוכב", "star") { attempt { try shelf.star(true, ids) } }
            moving(ids).labelStyle(.iconOnly).frame(minWidth: Size.control, minHeight: Size.control)
            key("מחיקה", "trash") { leaving = .stickers(ids) }
        }
        .foregroundStyle(Color.text)
        .padding(Space.s2)
        .disabled(ids.isEmpty)
    }

    private func key(_ title: String, _ icon: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: icon).frame(width: Size.control, height: Size.control).contentShape(Rectangle()) }
            .buttonStyle(PressStyle())
            .accessibilityLabel(title)
    }

    // MARK: What is done

    private var question: String {
        switch leaving {
        case .pack(let id): "למחוק את האוסף ״\(shelf.packs.first { $0.id == id }?.title ?? "")״ ואת כל המדבקות שבו?"
        case .stickers(let ids) where ids.count > 1: "למחוק \(ids.count) מדבקות?"
        default: "למחוק את המדבקה?"
        }
    }

    private func attempt(_ change: () throws -> Void) {
        do { try change() } catch { objects.trouble = "השינוי במדבקות לא נשמר. \(NotebookStore.noSpace)" }
    }

    private func ask(_ what: Named, _ now: String) { (name, naming) = (now, what) }

    private func rename(_ what: Named) {
        attempt {
            switch what {
            case .sticker(let id): try shelf.rename(id, to: name)
            case .pack(let id): try shelf.renamePack(id, to: name)
            case .newPack: place = .pack(try shelf.addPack(name))
            case .stickers: break
            }
        }
    }

    private func remove(_ what: Named) {
        attempt {
            switch what {
            case .pack(let id):
                try shelf.removePack(id)
                if place == .pack(id) { place = .recent }
            case .stickers(let ids):
                try shelf.remove(ids)
                if ticked != nil { ticked = [] }
            case .sticker, .newPack: break
            }
        }
    }

    private func draft(_ data: Data?) {
        guard let data else { return objects.trouble = PictureError.unreadable.localizedDescription }
        objects.next(.sticker(StickerDraft(data: data, pack: pack)))
    }

    /// One of these changes its place; a picture from elsewhere becomes a sticker.
    private func land(_ providers: [NSItemProvider], before other: UUID?, in pack: UUID?) -> Bool {
        if providers.contains(where: { $0.hasItemConformingToTypeIdentifier(ElementLayer.stickerType) }) {
            guard let dragged, let pack, dragged != other else { return false }
            self.dragged = nil
            attempt { try shelf.put([dragged], before: other, in: pack) }
            return true
        }
        guard let picture = providers.first else { return false }
        Task { draft(await Self.data(in: picture)) }
        return true
    }

    nonisolated private static func data(in dragged: NSItemProvider) async -> Data? {
        await withCheckedContinuation { done in
            _ = dragged.loadDataRepresentation(for: .image) { data, _ in done.resume(returning: data) }
        }
    }

    /// For the page the sticker's name, and for any other app its picture.
    nonisolated private static func parcel(_ file: URL, _ id: UUID) -> NSItemProvider {
        let parcel = NSItemProvider(contentsOf: file) ?? NSItemProvider()
        parcel.registerDataRepresentation(forTypeIdentifier: "study.seder.notebook.sticker", visibility: .ownProcess) { done in
            done(Data(id.uuidString.utf8), nil)
            return nil
        }
        return parcel
    }
}

/// A sticker as the panel shows it, read small and away from the main thread.
private struct StickerPicture: View {
    let file: URL
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.clear
            if let image { Image(uiImage: image).resizable().scaledToFit() }
        }
        .task(id: file) { image = await Self.small(file) }
    }

    @concurrent private static func small(_ file: URL) async -> UIImage? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: Size.sticker * 3]
        return CGImageSourceCreateWithURL(file as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }.map { UIImage(cgImage: $0) }
    }
}

/// A picture before it is a sticker: with its background or without, its name and its collection.
struct StickerMaker: View {
    let shelf: StickerShelf
    let keep: (StickerDraft) -> Void
    @State private var draft: StickerDraft
    @State private var cut: Data?
    @State private var isLooking = true
    @State private var isCut = true

    init(draft: StickerDraft, shelf: StickerShelf, keep: @escaping (StickerDraft) -> Void) {
        (self.shelf, self.keep) = (shelf, keep)
        _draft = State(initialValue: draft)
    }

    private var data: Data { isCut ? cut ?? draft.data : draft.data }

    var body: some View {
        BlockScreen(title: "מדבקה חדשה", action: "שמירה", ready: !isLooking, done: {
            keep(StickerDraft(data: data, width: draft.width, title: draft.title, pack: draft.pack))
        }) {
            VStack(spacing: 0) {
                ZStack {
                    Color.desk
                    if isLooking { ProgressView() } else if let image = UIImage(data: data) { Image(uiImage: image).resizable().scaledToFit().padding(Space.s4) }
                }
                .frame(height: Size.pictureLook)
                .accessibilityHidden(true)
                Form {
                    Section {
                        Toggle("בלי הרקע", isOn: $isCut).disabled(cut == nil).accessibilityIdentifier("sticker.cut")
                    } footer: {
                        if !isLooking, cut == nil { Text("לא נמצא בתמונה משהו שבולט מהרקע, ולכן הרקע נשאר.") }
                    }
                    Section {
                        TextField("שם", text: $draft.title).accessibilityIdentifier("sticker.name")
                        Picker("אוסף", selection: $draft.pack) {
                            if !shelf.packs.contains(where: { $0.id == StickerShelf.mine }) { Text(StickerShelf.mineTitle).tag(UUID?.none) }
                            ForEach(shelf.packs) { Text($0.title).tag($0.id == StickerShelf.mine ? UUID?.none : $0.id) }
                        }
                    }
                }
            }
        }
        .task {
            if draft.pack == StickerShelf.mine { draft.pack = nil }
            // One that moves would stand still without its background.
            if let picture = try? PictureFile(draft.data), !picture.name.hasSuffix(".gif") { cut = await StickerArt.cutOut(draft.data) }
            isLooking = false
        }
    }
}
