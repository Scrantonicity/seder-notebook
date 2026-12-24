import SwiftUI

/// The iPad's own printing screen, with the notebook as it goes out to a PDF: which pages, how
/// many copies and how many pages to a sheet are chosen there.
struct Prints: ViewModifier {
    let notebookID: UUID
    @Binding var asked: Bool
    /// Called once the printing screen is gone.
    let done: () -> Void
    @Environment(NotebookStore.self) private var store
    @State private var working = false
    /// What went wrong, in the student's words.
    @State private var said: String?
    /// What is printed once the student read `said`.
    @State private var waiting: URL?

    func body(content: Content) -> some View {
        content
            .overlay {
                if working {
                    HStack(spacing: Space.s2) {
                        ProgressView()
                        Text("מכינים להדפסה…").font(.app(.label)).foregroundStyle(Color.text)
                    }
                    .padding(.horizontal, Space.s4)
                    .frame(height: Size.control)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.surface))
                    .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
                    .modifier(Lifted())
                }
            }
            .onChange(of: asked) {
                guard asked else { return }
                asked = false
                if !working { Task { await start() } }
            }
            .alert("הדפסה", isPresented: Binding(get: { said != nil }, set: { if !$0 { said = nil } })) {
                Button("הבנתי", role: .cancel) {
                    guard let file = waiting else { return }
                    waiting = nil
                    Task {
                        try? await Task.sleep(for: .milliseconds(500)) // this alert is on its way out
                        show(file)
                    }
                }
            } message: {
                Text(said ?? "")
            }
    }

    private func start() async {
        guard let notebook = store.notebook(notebookID), !notebook.livePages.isEmpty else { return }
        guard UIPrintInteractionController.isPrintingAvailable else {
            said = "האייפד הזה לא יכול להדפיס."
            return
        }
        working = true
        defer { working = false }
        do {
            let made = try await ExportJob([notebook], store: store).files()
            guard let file = made.urls.first else { return }
            guard made.unread.isEmpty else {
                // Not on paper without the student knowing: what could not be read is missing there.
                (said, waiting) = (Words.unread(made.unread, ofOne: true), file)
                return
            }
            show(file)
        } catch {
            said = NotebookStore.isOutOfSpace(error) ? "אין מספיק מקום פנוי באייפד כדי להכין את הדפים להדפסה." : "הדפים לא הוכנו להדפסה: \(error.localizedDescription)"
        }
    }

    private func show(_ file: URL) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.keyWindow else { return }
        let info = UIPrintInfo.printInfo()
        (info.jobName, info.outputType) = (store.notebook(notebookID)?.title ?? "", .general)
        let printer = UIPrintInteractionController.shared
        (printer.printInfo, printer.printingItem) = (info, file)
        // An iPad shows it as a bubble: from the middle of the top, where the notebook's name is.
        let from = CGRect(x: window.bounds.midX, y: window.safeAreaInsets.top + Size.control, width: 1, height: 1)
        printer.present(from: from, in: window, animated: true) { _, _, _ in
            try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) // the export's own folder
            done()
        }
    }
}
