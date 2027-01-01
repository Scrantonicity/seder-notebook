import SwiftUI
import VisionKit

/// The library before its first notebook, for who has notebooks elsewhere: the three steps that
/// bring them, and the key of the last one. The ways to begin a new one stand under it.
struct EmptyLibrary: View {
    @Environment(\.dynamicTypeSize) private var textSize
    /// The room there is between the edges of the sheet.
    let width: CGFloat
    let bring: () -> Void

    var body: some View {
        // The steps side by side, and one under the other where a window or large words leave no room.
        let isTall = width < 700 || textSize.isAccessibilitySize
        let steps = isTall ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s5)) : AnyLayout(HStackLayout(alignment: .top, spacing: Space.s6))
        let step = isTall ? AnyLayout(HStackLayout(alignment: .top, spacing: Space.s4)) : AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s3))
        let foot = isTall ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s3)) : AnyLayout(HStackLayout(spacing: Space.s5))
        VStack(alignment: .leading, spacing: Space.s4) {
            VStack(alignment: .leading, spacing: Space.s8) {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text("להביא את המחברות שלי").font(.appTitle(.title)).foregroundStyle(Color.text).accessibilityAddTraits(.isHeader)
                    Text("מאפליקציה אחרת, עם כל מה שכתוב בהן.").font(.app(.body)).foregroundStyle(Color.text2)
                }
                steps {
                    ForEach(Array(MoveInScreen.steps.enumerated()), id: \.offset) { at, words in
                        step {
                            Text("\(at + 1)")
                                .font(.app(.body, .medium))
                                .foregroundStyle(Color.text)
                                .frame(minWidth: Size.pill, minHeight: Size.pill)
                                .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                            VStack(alignment: .leading, spacing: Space.s1) {
                                Text(words.title).font(.app(.body, .medium)).foregroundStyle(Color.text)
                                Text(words.text).font(.app(.label)).foregroundStyle(Color.text2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .accessibilityElement(children: .combine)
                    }
                }
                foot {
                    Button(action: bring) { Text("בחירת תיקייה או קבצים") }
                        .buttonStyle(KeyStyle(filled: true))
                        .accessibilityIdentifier("library.bring")
                    Text("אפשר לכתוב על הדפים שנכנסו. את הכתב הישן אי אפשר למחוק במחק.").font(.app(.note)).foregroundStyle(Color.text2)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(Space.s8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { RoundedRectangle(cornerRadius: Radius.surface, style: .continuous).fill(Color.box).modifier(Lifted()) }
            RestoreLink()
        }
        .padding(.horizontal, LibraryView.margin)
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
