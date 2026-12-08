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
    private static let ink = Color(red: 0.102, green: 0.102, blue: 0.192)
    private static let mark = Color(red: 0.851, green: 0.976, blue: 0.392)

    init(file: PickedPDF, onImport: @escaping (UUID) -> Void) {
        self.file = file
        self.onImport = onImport
        _title = State(initialValue: file.name)
    }

    var body: some View {
        NavigationStack {
            ScrollView { form }
            .navigationTitle("ייבוא מצגת")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("ביטול") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("ייבוא") { start() }
                        .buttonStyle(.borderedProminent)
                        .tint(Self.ink)
                }
            }
        }
        .onDisappear { file.release() }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { dismiss() } })) {
            Button("הבנתי", role: .cancel) {}
        }
    }

    /// The file, the notebook's name, and the two choices.
    var form: some View {
        VStack(alignment: .leading, spacing: 28) {
            HStack(spacing: 14) {
                Image(systemName: "doc.text")
                    .font(.title)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(file.name).font(.headline).lineLimit(1)
                    Text(file.details).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 10) {
                Text("שם המחברת").font(.subheadline).foregroundStyle(.secondary)
                TextField("שם המחברת", text: $title)
                    .font(.title3)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 48)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("מקום לכתוב ליד כל שקף · כך ייראה השקף הראשון").font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 14) {
                    ForEach(Margin.allCases, id: \.self) { card($0) }
                }
            }

            Toggle(isOn: $blankAfterEach) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("דף ריק אחרי כל שקף").font(.headline)
                    Text("אפשר גם אחר כך, רק אחרי שקפים מסוימים").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 44)
        }
        .padding(24)
    }

    /// One place for the writing room, shown on the file's own first slide.
    private func card(_ option: Margin) -> some View {
        let chosen = margin == option
        return Button { margin = option } label: {
            VStack(spacing: 12) {
                Group {
                    if let preview = file.previews[option] {
                        Image(uiImage: preview)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .border(Color.primary.opacity(0.12))
                    } else {
                        Color.clear
                    }
                }
                .frame(height: 84)
                Text(Self.names[option] ?? "")
                    .font(.callout.weight(chosen ? .semibold : .regular))
                    .foregroundStyle(chosen ? Self.ink : Color.primary)
                    .padding(.horizontal, 4)
                    .background(chosen ? Self.mark : .clear)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(chosen ? Color.primary : Color.primary.opacity(0.13), lineWidth: chosen ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(job.progress).font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    ProgressView(value: Double(done), total: Double(max(total, 1))).tint(.primary)
                    Text("אפשר כבר לכתוב בשקפים שהגיעו").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(width: 252, alignment: .leading)
                .padding(.vertical, 14)
                .modifier(BannerCard())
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
        HStack(spacing: 4) {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(Color(red: 0.478, green: 0.306, blue: 0))
            Text(text)
                .monospacedDigit()
                .padding(.horizontal, 8)
            if let action {
                Button(action: perform) {
                    Text(action)
                        .fontWeight(.semibold)
                        .fixedSize() // in a narrow window the sentence wraps, not the button
                        .padding(.horizontal, 12)
                        .modifier(TapTarget())
                }
                .accessibilityIdentifier("import.action")
            }
            if close {
                Button { store.imports[notebookID] = nil } label: {
                    Label("סגירה", systemImage: "xmark")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(Color.secondary)
                        .modifier(TapTarget())
                }
            }
        }
        .font(.subheadline)
        .frame(minHeight: 50)
        .modifier(BannerCard())
    }
}

private struct BannerCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 18)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.13)) }
            .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
    }
}
