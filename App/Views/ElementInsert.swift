import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The key that puts something on the page.
struct InsertKey: View {
    let objects: PageObjects
    /// In a box of tools that stands upright.
    var upright = false
    /// What the last note had on it, and the next one starts with.
    @AppStorage("note.pattern") private var pattern = ""

    var body: some View {
        Menu {
            Section {
                Menu("פתק", systemImage: "note") {
                    ForEach(TextBody.Note.allCases, id: \.self) { note in
                        Button { objects.insert(.note(note, TextBody.Ground.Pattern(rawValue: pattern))) } label: {
                            Label { Text(note.title) } icon: { Image(uiImage: note.patch) }
                        }
                    }
                    Picker("על הפתק", selection: $pattern) {
                        Text("חלק").tag("")
                        ForEach(TextBody.Ground.Pattern.allCases, id: \.self) { Label($0.title, systemImage: $0.icon).tag($0.rawValue) }
                    }
                }
            }
            Section {
                Button("טבלה…", systemImage: "tablecells") { objects.ask(.table) }
                Button("נוסחה…", systemImage: "function") { objects.ask(.formula("")) }
                Button("גרף…", systemImage: "chart.xyaxis.line") { objects.ask(.graph(GraphBody())) }
                Button("קוד", systemImage: "chevron.left.forwardslash.chevron.right") { objects.insert(.code) }
            }
            Section {
                Button("כתב יד לטקסט…", systemImage: "text.viewfinder") { objects.ask(.handwriting) }
            }
            Section {
                Button("תמונות", systemImage: "photo.on.rectangle") { objects.insert(.photos) }
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button("צילום", systemImage: "camera") { objects.insert(.camera) }
                }
                if DocumentScanner.isSupported {
                    Button("סריקת מסמך…", systemImage: "doc.viewfinder") { objects.show(.scan) }
                }
                Button("תמונה מקובץ", systemImage: "folder") { objects.insert(.file) }
                Button("קישור לאתר או לסרטון…", systemImage: "link") { objects.show(.link(LinkAsk())) }
                Button("מדבקות", systemImage: "face.smiling") { objects.openStickers() }
                if PictureMaker.isAvailable {
                    Button("ציור לפי תיאור…", systemImage: "paintbrush.pointed") { objects.show(.draw) }
                }
                Button("הדבקה", systemImage: "doc.on.clipboard") { objects.insert(.paste) }
            }
            Section {
                Button("בחירה והזזה", systemImage: "hand.point.up.left") { objects.mode = .objects }
            }
        } label: {
            GlyphView(glyph: .plus, on: objects.mode == .objects).modifier(BarPlace(upright: upright))
        }
        .menuOrder(.fixed)
        .menuStyle(.button)
        .buttonStyle(PressStyle(isKey: true))
        .accessibilityLabel("הוספה לדף")
        .accessibilityIdentifier("notebook.insert")
    }
}

extension TextBody.Note {
    var title: String {
        switch self {
        case .yellow: "צהוב"
        case .green: "ירוק"
        case .blue: "כחול"
        case .pink: "ורוד"
        case .orange: "כתום"
        case .purple: "סגול"
        case .turquoise: "טורקיז"
        }
    }

    /// A patch of the note's colour, for a row of a menu: there only a picture keeps its colour.
    var patch: UIImage {
        let side = CGRect(x: 0, y: 0, width: Size.swatch, height: Size.swatch)
        return UIGraphicsImageRenderer(bounds: side).image { _ in
            let shape = UIBezierPath(roundedRect: side.insetBy(dx: Size.hair, dy: Size.hair), cornerRadius: Radius.small)
            UIColor.note(self, dark: false).setFill()
            shape.fill()
            UIColor.noteEdge(dark: false).setStroke()
            shape.stroke()
        }.withRenderingMode(.alwaysOriginal)
    }
}

/// The screens that ask for a picture: the photos, the camera and the files.
struct PictureSources: ViewModifier {
    @Bindable var objects: PageObjects
    @State private var photos: [PhotosPickerItem] = []

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: asking(.photos), selection: $photos, selectionBehavior: .ordered, matching: .images)
            .onChange(of: photos) { _, chosen in
                guard !chosen.isEmpty else { return }
                photos = []
                bring(chosen.map { photo in
                    {
                        guard let data = try await photo.loadTransferable(type: Data.self) else { throw PictureError.unreadable }
                        return data
                    }
                })
            }
            .fileImporter(isPresented: asking(.file), allowedContentTypes: [.image], allowsMultipleSelection: true) { chosen in
                guard let files = try? chosen.get() else { return }
                bring(files.map { file in { try Self.read(file) } })
            }
            .fullScreenCover(isPresented: asking(.camera)) {
                Camera { photo in
                    objects.asking = nil
                    guard let photo else { return }
                    let tray = PictureTray(shoots: true)
                    tray.add(photo)
                    objects.next(.order(tray))
                }
                .ignoresSafeArea()
            }
            .alert(objects.trouble ?? "", isPresented: Binding(get: { objects.trouble != nil }, set: { if !$0 { objects.trouble = nil } })) {
                Button("סגירה") {}
            }
    }

    /// One goes straight to the page; of several, the student first sets the order.
    private func bring(_ sources: [() async throws -> Data]) {
        if sources.count > 1 { objects.next(.order(PictureTray(sources))) } else { objects.layer?.bring(sources) }
    }

    private func asking(_ source: PageObjects.Source) -> Binding<Bool> {
        Binding(get: { objects.asking == source }, set: { if !$0, objects.asking == source { objects.asking = nil } })
    }

    /// A file of another app is open to this one only between these two calls.
    private static func read(_ file: URL) throws -> Data {
        let opened = file.startAccessingSecurityScopedResource()
        defer { if opened { file.stopAccessingSecurityScopedResource() } }
        return try Data(contentsOf: file)
    }
}

/// The system's camera, for one photo.
struct Camera: UIViewControllerRepresentable {
    let onDone: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let camera = UIImagePickerController()
        camera.sourceType = .camera
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onDone) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onDone: (UIImage?) -> Void
        init(_ onDone: @escaping (UIImage?) -> Void) { self.onDone = onDone }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onDone(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onDone(nil) }
    }
}
