import PDFKit
import PencilKit
import SwiftUI

/// A PDF the student chose in Files: open, checked, and readable for as long as the sheet is up.
struct PickedPDF: Identifiable {
    let id = UUID()
    let url: URL
    let document: PDFDocument
    /// The first slide on its page, for each place the writing room can go.
    let previews: [Margin: UIImage]
    private let bytes: Int
    /// A file outside the app is read under a permission that is taken and given back.
    private let scoped: Bool

    /// Throws `ImportError.unreadable` for a file that is not a PDF with pages to show.
    init(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        do {
            document = try PDFImportJob.open(url)
        } catch {
            if scoped { url.stopAccessingSecurityScopedResource() }
            throw error
        }
        (self.url, self.scoped) = (url, scoped)
        var previews: [Margin: UIImage] = [:]
        for option in Margin.allCases {
            guard let page = PDFImportJob.page(forSlide: 0, of: document, source: "", margin: option) else { continue }
            previews[option] = PageImage.image(page, ink: PKDrawing(), source: document, width: 160, scale: 2)
        }
        self.previews = previews
        bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    func release() {
        if scoped { url.stopAccessingSecurityScopedResource() }
    }

    /// The file's name without ".pdf": the notebook's name unless the student types another.
    var name: String { url.deletingPathExtension().lastPathComponent }

    /// "קובץ PDF · 40 שקפים · 6.1 מ״ב"
    var details: String {
        let slides = document.pageCount == 1 ? "שקף אחד" : "\(document.pageCount) שקפים"
        let size = bytes >= 1_000_000 ? String(format: "%.1f מ״ב", Double(bytes) / 1_000_000) : "\(max(1, bytes / 1000)) ק״ב"
        return "קובץ PDF · \(slides) · \(size)"
    }
}

/// What the student decides before slides become a notebook: its name, where the writing room
/// goes, and whether a blank page follows each slide.
struct ImportSheet: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let file: PickedPDF
    /// Called with the new notebook, once it holds its first slide.
    let onImport: (UUID) -> Void

    @State private var title: String
    /// The choice is kept for the next import.
    @AppStorage("import.margin") private var margin = Margin.side
    @State private var blankAfterEach = false
    @State private var failure: String?

    private static let names: [Margin: String] = [.none: "בלי", .side: "בצד", .bottom: "למטה"]

    init(file: PickedPDF, onImport: @escaping (UUID) -> Void) {
        self.file = file
        self.onImport = onImport
        _title = State(initialValue: file.name)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "ייבוא מצגת") {
                Button { dismiss() } label: { Text("ביטול").modifier(LinkLook()) }
                    .padding(.leading, -Space.s2)
            } trailing: {
                Button("ייבוא") { start() }
                    .buttonStyle(KeyStyle(filled: true))
            }
            ScrollView { form }
        }
        .frame(idealWidth: 620)
        .fittedSheet(vertical: false)
        .onDisappear { file.release() }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { dismiss() } })) {
            Button("הבנתי", role: .cancel) {}
        }
    }

    /// The file, the notebook's name, and the two choices.
    var form: some View {
        VStack(alignment: .leading, spacing: Space.s6) {
            HStack(spacing: Space.s4) {
                Image(systemName: "doc.text")
                    .font(.iconLarge)
                    .foregroundStyle(Color.text2)
                VStack(alignment: .leading, spacing: Space.nudge) {
                    Text(file.name).font(.app(.body, .medium)).foregroundStyle(Color.text).lineLimit(1)
                    Text(file.details).font(.app(.note)).foregroundStyle(Color.text3).monospacedDigit()
                }
            }
            .padding(.horizontal, Space.s4)
            .padding(.vertical, Space.s4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
            VStack(alignment: .leading, spacing: Space.s2) {
                Text("שם המחברת").font(.app(.note, .medium)).foregroundStyle(Color.text2)
                TextField("שם המחברת", text: $title)
                    .font(.app(.body))
                    .foregroundStyle(Color.text)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, Space.s4)
                    .frame(minHeight: Size.field)
                    .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
            }
            VStack(alignment: .leading, spacing: Space.s2) {
                Text("מקום לכתוב ליד כל שקף · כך ייראה השקף הראשון").font(.app(.note, .medium)).foregroundStyle(Color.text2)
                HStack(spacing: Space.s4) {
                    ForEach(Margin.allCases, id: \.self) { card($0) }
                }
            }
            Toggle(isOn: $blankAfterEach) {
                VStack(alignment: .leading, spacing: Space.nudge) {
                    Text("דף ריק אחרי כל שקף").font(.app(.body, .medium)).foregroundStyle(Color.text)
                    Text("אפשר גם אחר כך, רק אחרי שקפים מסוימים").font(.app(.note)).foregroundStyle(Color.text3)
                }
            }
            .tint(Color.keyFill)
            .frame(minHeight: Size.control)
        }
        .padding(.horizontal, Space.s7)
        .padding(.top, Space.s6)
        .padding(.bottom, Space.s6)
    }

    /// One place for the writing room, shown on the file's own first slide.
    private func card(_ option: Margin) -> some View {
        let chosen = margin == option
        return Button { margin = option } label: {
            VStack(spacing: Space.s2) {
                Group {
                    if let preview = file.previews[option] {
                        Image(uiImage: preview)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .border(Color(UIColor.pageEdge))
                    } else {
                        Color.clear
                    }
                }
                .frame(height: Space.steps(22))
                Text(Self.names[option] ?? "")
                    .font(.app(.label, .medium))
                    .foregroundStyle(chosen ? Color.text : Color.text2)
            }
            .padding(.horizontal, Space.s2)
            .padding(.top, Space.s4)
            .padding(.bottom, Space.s3)
            .frame(maxWidth: .infinity, minHeight: Size.control)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.key))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.key).strokeBorder(chosen ? Color.text2 : Color.edge)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func start() {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let options = ImportOptions(title: name.isEmpty ? file.name : name, margin: margin, blankAfterEach: blankAfterEach)
        do {
            let notebook = try store.importPDF(at: file.url, options: options).notebookID
            dismiss()
            onImport(notebook)
        } catch {
            failure = error.localizedDescription
        }
    }
}

/// At the top of a notebook that slides are still coming into, came into with some left out,
/// or stopped coming into when the app was closed.
struct ImportBanner: View {
    @Environment(NotebookStore.self) private var store
    let notebookID: UUID
    /// Writes the canvas' ink, before pages are added between the ones it shows.
    let flush: () -> Void

    var body: some View {
        if let job = store.imports[notebookID] {
            switch job.state {
            case .running(let done, let total):
                VStack(alignment: .leading, spacing: Space.s2) {
                    HStack(spacing: Space.s2) {
                        ProgressView().controlSize(.small)
                        Text(job.progress).font(.app(.label, .medium)).foregroundStyle(Color.text).monospacedDigit()
                    }
                    // The share of the slides that are in, as a line that fills from the side the line starts.
                    Color.field.frame(height: Space.s1)
                        .overlay(alignment: .leading) {
                            GeometryReader { bar in
                                Color.keyFill.frame(width: bar.size.width * CGFloat(done) / CGFloat(max(total, 1)))
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                    Text("אפשר כבר לכתוב בשקפים שהגיעו").font(.app(.small)).foregroundStyle(Color.text3)
                }
                .frame(width: 260, alignment: .leading)
                .padding(.top, Space.s3)
                .padding(.bottom, Space.s3)
                .padding(.horizontal, Space.nudge)
                .modifier(BannerCard(lifted: true))
                .allowsHitTesting(false) // nothing to tap, and the pen goes through
            case .finished(let skipped) where skipped > 0:
                line(job.summary, action: "לנסות שוב", close: true) {
                    flush()
                    job.retrySkipped()
                }
            case .failed(let message):
                line(message, action: nil, close: true) {}
            case .finished:
                EmptyView()
            }
        } else if store.importWaits(in: notebookID) {
            line("הייבוא נעצר באמצע", action: "להמשיך את הייבוא", close: false) { store.resumeImports() }
        }
    }

    private func line(_ text: String, action: String?, close: Bool, perform: @escaping () -> Void) -> some View {
        HStack(spacing: Space.nudge) {
            Image(systemName: "exclamationmark.circle")
                .font(.iconSmall)
                .foregroundStyle(SaveChip.warningInk)
            Text(text)
                .foregroundStyle(Color.text2)
                .monospacedDigit()
                .padding(.horizontal, Space.s3)
            if let action {
                Button(action: perform) {
                    Text(action)
                        .font(.app(.label, .medium))
                        .foregroundStyle(Color.link)
                        .fixedSize() // in a narrow window the sentence wraps, not the button
                        .padding(.horizontal, Space.s3)
                        .modifier(TapTarget())
                }
                .accessibilityIdentifier("import.action")
            }
            if close {
                Button { store.imports[notebookID] = nil } label: {
                    Label("סגירה", systemImage: "xmark")
                        .labelStyle(.iconOnly)
                        .font(.iconSmall)
                        .foregroundStyle(Color.text3)
                        .modifier(TapTarget())
                }
            }
        }
        .font(.app(.label))
        .frame(minHeight: Size.line)
        .padding(.trailing, -Space.s3)
        .modifier(BannerCard())
    }
}

private struct BannerCard: ViewModifier {
    /// What passes (slides coming in) floats over the page; what waits for an answer lies flat.
    var lifted = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, Space.s4)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.surface))
            .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
            .shadow(color: Color.ink.opacity(lifted ? 0.2 : 0), radius: 14, y: 10)
    }
}
