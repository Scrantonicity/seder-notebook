import SwiftUI
import UIKit

/// A paper is scanned from inside a notebook, and then the student says what becomes of it: pages
/// of its own, pictures on the page, or ink to go on with.
struct PageScan: ViewModifier {
    let canvas: CanvasHandle
    @Environment(NotebookStore.self) private var store
    @State private var scans: [UIImage] = []
    @State private var asks = false

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: Binding(get: { canvas.objects.media == .scan }, set: { if !$0, canvas.objects.media == .scan { canvas.objects.media = nil } }),
                             onDismiss: { asks = !scans.isEmpty }) {
                DocumentScanner { pages in
                    scans = pages ?? []
                    canvas.objects.media = nil
                    if pages == nil { canvas.objects.trouble = "הסריקה לא הצליחה." }
                }
                .ignoresSafeArea()
            }
            .alert("איך להוסיף את הסריקה?", isPresented: $asks) {
                if onBoard {
                    Button(scans.count == 1 ? "כתמונה" : "כתמונות") { asPictures() }
                } else {
                    Button(scans.count == 1 ? "כדף חדש" : "כדפים חדשים") { asPages() }
                    Button(scans.count == 1 ? "כתמונה בדף הזה" : "כתמונות בדף הזה") { asPictures() }
                }
                Button("ככתב יד") { asInk() }
                Button("ביטול", role: .cancel) { scans = [] }
            } message: {
                Text(onBoard ? "ככתב יד אפשר למחוק ולהזיז כל קו." : "בדף חדש הסריקה היא הרקע, וכותבים עליה. ככתב יד אפשר למחוק ולהזיז כל קו.")
            }
    }

    /// A board has no pages, so none can be added to it.
    private var onBoard: Bool { canvas.objects.layer?.layout.isBoard == true }

    private func take() -> [UIImage] {
        defer { scans = [] }
        return scans
    }

    /// At the end of the notebook, as every file that is added to it.
    private func asPages() {
        guard let id = canvas.objects.layer?.notebookID else { return }
        do {
            let file = try scanPDF(take())
            defer { try? FileManager.default.removeItem(at: file) } // the notebook has its own copy
            canvas.view?.flush()
            try store.importPDF(at: file, joining: id, options: ImportOptions(title: "", margin: .none, blankAfterEach: false))
        } catch {
            canvas.objects.trouble = error.localizedDescription
        }
    }

    private func asPictures() {
        canvas.objects.layer?.bring(take().map { scan in
            {
                guard let data = scan.jpegData(compressionQuality: 0.85) else { throw PictureError.unreadable }
                return data
            }
        })
    }

    private func asInk() { canvas.objects.layer?.trace(take()) { canvas.view?.flush() } }
}
