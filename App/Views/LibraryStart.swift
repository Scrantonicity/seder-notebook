import SwiftUI
import VisionKit

/// The library before its first notebook: two doors, a new notebook and a file to bring in.
struct EmptyLibrary: View {
    let create: () -> Void
    let pickFile: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s10) {
                Text("עוד אין כאן מחברות. כל מחברת תופיע כאן עם הדף הראשון שלה, כדי שיהיה קל לזהות אותה.")
                    .font(.app(.heading))
                    .lineSpacing(5)
                    .foregroundStyle(Color.text2)
                    .frame(maxWidth: Size.sentence, alignment: .leading)
                // Side by side where there is room for both.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Size.door.least, maximum: Size.door.most), spacing: Space.s6)], alignment: .leading, spacing: Space.s4) { doors }
            }
            .padding(.horizontal, LibraryView.margin)
            .padding(.bottom, Space.s9)
        }
    }

    @ViewBuilder private var doors: some View {
        door("מחברת חדשה", "נפתחת מיד, עם דף אחד מוכן לכתיבה. את הנייר אפשר להחליף בכל דף.", badge: "plus", action: create) {
            // The ruling drawn coarse, so that it reads at this size.
            Image(uiImage: PaperRenderer.sample(.lined, color: .white, width: 100))
                .border(Color(UIColor.pageEdge))
        }
        .accessibilityIdentifier("library.firstNotebook")
        door("ייבוא קובץ", "PDF או תמונה, מהקבצים באייפד. כל עמוד הופך לדף שאפשר לכתוב עליו.", badge: "arrow.down.doc", action: pickFile) {
            // A slide with a heading, and room to write beside it.
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: Space.s2) {
                    Color.slideHead.frame(height: Space.s4)
                    ForEach([62, 48, 54], id: \.self) { Color.ink.opacity(0.3).frame(width: $0, height: Space.nudge).padding(.horizontal, Space.s2) }
                    Spacer(minLength: 0)
                }
                .frame(width: 100)
                Image(uiImage: PaperRenderer.sample(.lined, color: .white, width: 96))
                    .resizable()
                    .frame(width: Space.steps(12))
            }
            .frame(height: Space.steps(14))
            .background(Color.white)
            .border(Color(UIColor.pageEdge))
        }
        .accessibilityIdentifier("library.firstImport")
    }

    private func door(_ title: String, _ text: String, badge: String, action: @escaping () -> Void,
                      @ViewBuilder picture: () -> some View) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s6) {
                picture()
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: badge)
                            .font(.iconRow)
                            // Quiet: the one dark key on this screen is the one that makes a notebook.
                            .foregroundStyle(Color.text2)
                            .frame(width: Space.s10, height: Space.s10)
                            .background(Color(.systemBackground), in: Circle())
                            .overlay { Circle().strokeBorder(Color.outline) }
                            .offset(x: -Space.s2, y: Space.s2)
                    }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text(title).font(.app(.heading, .medium)).foregroundStyle(Color.text)
                    Text(text).font(.app(.label)).lineSpacing(3).foregroundStyle(Color.text3).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(Space.s6)
            .frame(maxWidth: .infinity, minHeight: Size.door.high)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.key))
            .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color.edge) }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

/// The system's camera for paper pages: it finds the page's edges, straightens it, and hands
/// over a picture of each page.
struct DocumentScanner: UIViewControllerRepresentable {
    /// False where there is no camera to scan with.
    static var isSupported: Bool { VNDocumentCameraViewController.isSupported }

    /// Called once: the pages in the order they were scanned, none when the student gave up,
    /// nil when the scan failed.
    let onDone: ([UIImage]?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onDone: ([UIImage]?) -> Void

        init(onDone: @escaping ([UIImage]?) -> Void) {
            self.onDone = onDone
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onDone((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onDone([])
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onDone(nil)
        }
    }
}
