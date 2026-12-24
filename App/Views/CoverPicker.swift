import PhotosUI
import SwiftUI

/// What was chosen for a cover.
enum CoverChoice {
    case design(Cover, tint: String)
    case picture(UIImage)

    /// What the picker shows as chosen.
    var shown: (design: Cover, tint: String?) {
        switch self {
        case .design(let design, let tint): (design, tint)
        case .picture: (.picture, nil)
        }
    }
}

extension CoverChoice? {
    var title: String { self?.shown.design.title ?? "בלי כריכה" }
}

/// The covers: a design in a colour, a picture of the student's own, or none.
struct CoverPicker: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// Whether there is one now, which can be taken off.
    let has: Bool
    /// Nil: no cover.
    let onChoose: (CoverChoice?) -> Void

    @State private var design: Cover
    @State private var tint: String
    @State private var own: Color?
    @State private var photo: PhotosPickerItem?
    @State private var pickingFile = false
    @State private var trouble = false

    /// `now`: the cover that is there, or that was chosen for a notebook that is not made yet.
    init(design now: Cover?, tint: String?, onChoose: @escaping (CoverChoice?) -> Void) {
        has = now != nil
        self.onChoose = onChoose
        _design = State(initialValue: now.flatMap { $0 == .picture ? nil : $0 } ?? .label)
        _tint = State(initialValue: tint ?? Cover.colours[0].name)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "כריכה") {
                Button { dismiss() } label: { Text("ביטול").modifier(LinkLook()) }
                    .padding(.leading, -Space.s2)
            } trailing: {
                Button("סיום") { finish(.design(design, tint: tint)) }
                    .buttonStyle(KeyStyle(filled: true))
                    .accessibilityIdentifier("cover.done")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s5) {
                    colours
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Space.steps(24)), spacing: Space.s4)], spacing: Space.s4) {
                        ForEach(Cover.designs) { tile($0) }
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.s3) { others }
                        VStack(alignment: .leading, spacing: Space.s3) { others }
                    }
                }
                .padding(Space.s6)
            }
        }
        .frame(idealWidth: 640, idealHeight: 720)
        .fittedSheet()
        .onChange(of: photo) { _, chosen in
            guard let chosen else { return }
            photo = nil
            Task { take(try? await chosen.loadTransferable(type: Data.self)) }
        }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.image]) { picked in
            guard case .success(let url) = picked else { return }
            let open = url.startAccessingSecurityScopedResource()
            defer { if open { url.stopAccessingSecurityScopedResource() } }
            take(try? Data(contentsOf: url))
        }
        .alert("אי אפשר לפתוח את התמונה", isPresented: $trouble) { Button("אישור") {} }
        // The palette reports every point the finger passes.
        .task(id: own) {
            guard let own, (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
            var part: (r: CGFloat, g: CGFloat, b: CGFloat) = (0, 0, 0)
            guard UIColor(own).getRed(&part.r, green: &part.g, blue: &part.b, alpha: nil) else { return }
            tint = PaperTint.name(red: part.r, green: part.g, blue: part.b)
        }
    }

    private var colours: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Size.control + 2 * Space.s1), spacing: Space.nudge)], alignment: .leading, spacing: Space.nudge) {
            ForEach(Cover.colours, id: \.name) { colour in
                Button { tint = colour.name } label: {
                    Circle()
                        .fill(Color(UIColor(rgb: PaperTint.rgb(of: colour.name) ?? 0)))
                        .frame(width: Size.control, height: Size.control)
                        .padding(Space.s1)
                        .overlay { if tint == colour.name { Circle().strokeBorder(Color.keyFill, lineWidth: Size.ring) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(colour.title)
                .accessibilityAddTraits(tint == colour.name ? .isSelected : [])
            }
            ColorPicker("צבע משלך", selection: Binding(get: { own ?? Color(UIColor(rgb: PaperTint.rgb(of: tint) ?? 0)) }, set: { own = $0 }), supportsOpacity: false)
                .labelsHidden()
                .frame(width: Size.control + 2 * Space.s1, height: Size.control + 2 * Space.s1)
                .accessibilityLabel("צבע משלך")
        }
        .padding(.horizontal, -Space.s1)
    }

    private func tile(_ one: Cover) -> some View {
        Button { design = one } label: {
            PaperTile(image: PaperPicker.sample(one.style(tint)), title: one.title, chosen: design == one)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(design == one ? .isSelected : [])
        .accessibilityIdentifier("cover.\(one.rawValue)")
    }

    @ViewBuilder private var others: some View {
        PhotosPicker(selection: $photo, matching: .images) { KeyWords(title: "תמונה שלי", icon: "photo") }
            .buttonStyle(KeyStyle())
            .accessibilityIdentifier("cover.photo")
        Button { pickingFile = true } label: { KeyWords(title: "תמונה מקובץ", icon: "folder") }
            .buttonStyle(KeyStyle())
        if has {
            Button { finish(nil) } label: { KeyWords(title: "בלי כריכה", icon: "xmark") }
                .buttonStyle(KeyStyle())
                .accessibilityIdentifier("cover.none")
        }
    }

    private func take(_ data: Data?) {
        guard let image = data.flatMap(UIImage.init) else { return trouble = true }
        finish(.picture(image))
    }

    private func finish(_ choice: CoverChoice?) {
        dismiss()
        onChoose(choice)
    }
}

extension Cover {
    /// A page with this cover, to be shown small.
    func style(_ tint: String) -> PageStyle {
        var style = PageStyle()
        style.choose(tint: tint)
        (style.paper, style.form) = (.blank, name)
        return style
    }
}

extension NotebookStore {
    /// The cover of a notebook, if it has one.
    func cover(of id: UUID) -> Page? { notebook(id)?.livePages.first.flatMap { $0.isCover ? $0 : nil } }

    /// Gives the notebook that cover, or takes the one it has to the trash. A canvas that shows
    /// the notebook flushes first.
    func setCover(_ choice: CoverChoice?, in id: UUID) {
        do {
            switch choice {
            case .design(let cover, let tint): try setCover(cover, tint: tint, in: id)
            case .picture(let image):
                let file = try scanPDF([image])
                defer { try? FileManager.default.removeItem(at: file) } // the notebook has its own copy
                try setCover(.picture, tint: nil, picture: file, in: id)
            case nil: if let cover = cover(of: id) { trashPages([cover.id], in: id) }
            }
        } catch {
            lastError = "הכריכה לא נוספה: \(error.localizedDescription)"
        }
    }
}
