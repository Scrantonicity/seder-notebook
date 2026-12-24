import SwiftUI
import VisionKit

/// The library before its first notebook: what will stand here, and the key that makes it.
struct EmptyLibrary: View {
    let create: () -> Void
    let bring: () -> Void

    var body: some View {
        VStack(spacing: Space.s5) {
            Image(uiImage: PaperRenderer.sample(.lined, color: .white, width: Size.dragged))
                .clipShape(RoundedRectangle(cornerRadius: Radius.surface))
                .modifier(Lifted())
                .accessibilityHidden(true)
            Text("כאן יופיעו המחברות שלך.")
                .font(.app(.heading))
                .foregroundStyle(Color.text2)
                .multilineTextAlignment(.center)
            Button(action: create) { Label("מחברת חדשה", icon: "plus") }
                .labelStyle(.titleAndIcon)
                .buttonStyle(KeyStyle(filled: true))
                .accessibilityIdentifier("library.new")
            // For who comes with notebooks from another app: how they come out of it, and in here.
            VStack(spacing: Space.s1) {
                Text("יש לך מחברות באפליקציה אחרת? מייצאים אותן שם כ־PDF לתיקייה, ובוחרים כאן את התיקייה.")
                    .font(.app(.label))
                    .foregroundStyle(Color.text2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: bring) { Text("בחירת קבצים או תיקייה").modifier(LinkLook()) }
                    .buttonStyle(PressStyle())
                    .accessibilityIdentifier("library.bring")
                RestoreLink()
            }
            .frame(maxWidth: 420)
            .padding(.top, Space.s5)
        }
        .padding(LibraryView.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
