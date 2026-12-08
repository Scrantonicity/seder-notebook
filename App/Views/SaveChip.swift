import SwiftUI
import UniformTypeIdentifiers

/// The save state in the top bar, always in words: saved and when, saving, or not saved.
/// A tap says more, and offers a copy in Files or, after a failed save, another try.
struct SaveChip: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    let notebookID: UUID
    @State private var open = false

    // The neutral colours are the system's, so the chip also reads in dark mode.
    static let good = Color(red: 0.431, green: 0.541, blue: 0.071)
    static let goodGround = Color(red: 0.937, green: 1, blue: 0.851)
    static let goodInk = Color(red: 0.302, green: 0.369, blue: 0.031)
    static let warning = Color(red: 0.961, green: 0.620, blue: 0.043)
    static let warningGround = Color(red: 0.996, green: 0.953, blue: 0.863)
    static let warningInk = Color(red: 0.478, green: 0.306, blue: 0)

    private var failed: Bool {
        if case .failed = store.saveState { true } else { false }
    }

    var body: some View {
        Button { open = true } label: {
            ZStack {
                words(store.saveState)
                // While saving, the chip keeps the width it has when saved, so the bar
                // does not move with every stroke.
                if store.saveState == .saving { words(.saved(store.lastSaved)).hidden() }
            }
            .font(.subheadline.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(failed ? AnyShapeStyle(Self.warningInk) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(failed ? Self.warningGround : Color(.systemBackground), in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(open ? Color.primary : failed ? Self.warning.opacity(0.45) : Color.primary.opacity(0.13),
                                  lineWidth: open ? 2 : 1)
            }
        }
        .buttonStyle(.plain)
        .allowsHitTesting(store.saveState != .saving) // a moment later there is something to say
        .popover(isPresented: $open) {
            SaveDetails(notebookID: notebookID, open: $open).presented(with: store, thumbnails)
        }
        .task {
            // The screenshot script asks for the chip with its details open.
            guard Launch.sample == "saved" else { return }
            try? await Task.sleep(for: .seconds(2))
            open = true
        }
    }

    private func words(_ state: SaveState) -> some View {
        HStack(spacing: 8) {
            switch state {
            case .saving: ProgressView().controlSize(.small)
            case .saved: Circle().fill(Self.good).frame(width: 8, height: 8)
            case .failed: Circle().fill(Self.warning).frame(width: 8, height: 8)
            }
            Text(state.label)
        }
    }
}

/// What a tap on the chip opens: the state in full sentences, with a copy in Files to take
/// or, after a failed save, another try.
struct SaveDetails: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.openURL) private var openURL
    let notebookID: UUID
    @Binding var open: Bool
    @State private var copy: PDFFile?
    @State private var exporting = false

    var body: some View {
        details
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 22)
            .padding(.vertical, 20)
            .fileExporter(isPresented: $exporting, document: copy, contentType: .pdf,
                          defaultFilename: store.notebook(notebookID)?.title) { result in
                if case .failure(let error) = result { store.lastError = "העותק לא נשמר: \(error.localizedDescription)" }
                copy = nil
                open = false
            }
    }

    @ViewBuilder private var details: some View {
        if case .failed(let reason) = store.saveState {
            VStack(alignment: .leading, spacing: 0) {
                Text("השינויים מאז \(SaveState.time(store.lastSaved)) עוד לא נשמרו")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text("\(reason) ננסה לשמור שוב כל כמה שניות. הדף נשאר פתוח, ואפשר להמשיך לכתוב.")
                    .padding(.top, 10)
                HStack(spacing: 10) {
                    Button("לנסות עכשיו") { store.retryFailedSaves() }
                        .buttonStyle(ChipButton(filled: true))
                    // Only when room is what is missing.
                    if reason == NotebookStore.noSpace, let settings = URL(string: UIApplication.openSettingsURLString) {
                        Button("לפנות מקום") { openURL(settings) }
                            .buttonStyle(ChipButton(filled: false))
                    }
                }
                .padding(.top, 16)
            }
            .frame(width: 316, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(SaveChip.goodInk)
                        .frame(width: 28, height: 28)
                        .background(SaveChip.goodGround, in: Circle())
                    Text("הכול נשמר")
                        .font(.headline)
                        .foregroundStyle(.primary)
                }
                Text("שמירה אחרונה: \(lastSave). כל קו נשמר ברגע שמרימים את העט.")
                    .padding(.top, 12)
                Text("המחברת נשמרת באייפד עצמו, ולכן גם בלי אינטרנט לא הולך כלום לאיבוד.")
                    .padding(.top, 4)
                Button("שמור עותק בקבצים", systemImage: "arrow.down.to.line") { saveCopy() }
                    .buttonStyle(ChipButton(filled: false))
                    .padding(.top, 16)
            }
            .frame(width: 296, alignment: .leading)
        }
    }

    /// "היום ב־12:41", or the date when the last save was on another day.
    private var lastSave: String {
        let date = store.lastSaved
        let day = Calendar.current.isDateInToday(date)
            ? "היום" : date.formatted(.dateTime.day().month(.defaultDigits).locale(Locale(identifier: "he")))
        return "\(day) ב־\(SaveState.time(date))"
    }

    /// A PDF of the notebook, for the student to put where they choose. The chip says "saved"
    /// only when every stroke is on disk, so the file on disk is the whole notebook.
    private func saveCopy() {
        guard let notebook = store.notebook(notebookID) else { return }
        do {
            copy = PDFFile(url: try PDFExport.write(notebook, store: store))
            exporting = true
        } catch {
            store.lastError = "ה־PDF לא נוצר: \(error.localizedDescription)"
        }
    }
}

private struct ChipButton: ButtonStyle {
    let filled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(filled ? .semibold : .medium))
            .foregroundStyle(filled ? Color(.systemBackground) : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(filled ? Color.primary : .clear, in: RoundedRectangle(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(filled ? 0 : 0.2)) }
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// A PDF already written to disk, in the form the Files exporter takes.
nonisolated struct PDFFile: FileDocument {
    static let readableContentTypes = [UTType.pdf]
    let url: URL

    init(url: URL) { self.url = url }

    /// Never opened, only saved.
    init(configuration: ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: url, options: .immediate)
    }
}
