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
            .font(.app(.label, .medium))
            .monospacedDigit()
            .foregroundStyle(failed ? Self.warningInk : Color.text2)
            .padding(.horizontal, Space.s4)
            .frame(height: Size.control)
            .background(failed ? Self.warningGround : Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.surface))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.surface)
                    .strokeBorder(open ? Color.keyFill : failed ? Self.warning.opacity(0.45) : Color.edge,
                                  lineWidth: open ? Size.ring : Size.hair)
            }
        }
        .buttonStyle(PressStyle())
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
        HStack(spacing: Space.s2) {
            switch state {
            case .saving: ProgressView().controlSize(.small)
            case .saved: Circle().fill(Self.good).frame(width: Size.dot, height: Size.dot)
            case .failed: Circle().fill(Self.warning).frame(width: Size.dot, height: Size.dot)
            }
            Text(state.label)
        }
    }
}

extension SaveState {
    /// What to do about a picture, or a page's text and pictures, that could not be stored.
    /// Nothing tries those again, so nothing here says that it will be. Nil for what the store
    /// does go on trying to write.
    var byHand: String? {
        guard case .failed(let reason) = self else { return nil }
        if reason == NotebookStore.notKept { return "הדף נשאר כמו שהיה. אפשר לעשות את השינוי שוב." }
        guard reason.hasPrefix(NotebookStore.pictureNotAdded) else { return nil }
        return reason.hasSuffix(NotebookStore.noSpace)
            ? "\(NotebookStore.noSpace) אחרי שיתפנה מקום אפשר להוסיף את התמונה שוב."
            : "שאר הדף לא השתנה. אפשר להוסיף את התמונה שוב."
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
            .font(.app(.label))
            .lineSpacing(4)
            .foregroundStyle(Color.text2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Space.s6)
            .padding(.vertical, Space.s5)
            .fileExporter(isPresented: $exporting, document: copy, contentType: .pdf,
                          defaultFilename: store.notebook(notebookID)?.title) { result in
                if case .failure(let error) = result { store.lastError = "העותק לא נשמר: \(error.localizedDescription)" }
                copy = nil
                open = false
            }
    }

    @ViewBuilder private var details: some View {
        if case .failed(let reason) = store.saveState {
            let byHand = store.saveState.byHand
            let noSpace = reason.hasSuffix(NotebookStore.noSpace)
            VStack(alignment: .leading, spacing: 0) {
                Text(byHand == nil ? "השינויים מאז \(SaveState.time(store.lastSaved)) עוד לא נשמרו" : store.saveState.label)
                    .font(.app(.heading, .medium))
                    .foregroundStyle(Color.text)
                Text(byHand ?? "\(reason) ננסה לשמור שוב כל כמה שניות. הדף נשאר פתוח, ואפשר להמשיך לכתוב.")
                    .padding(.top, Space.s2)
                if byHand == nil || noSpace {
                    HStack(spacing: Space.s2) {
                        if byHand == nil {
                            Button("לנסות עכשיו") { store.retryFailedSaves() }
                                .buttonStyle(KeyStyle(filled: true, wide: true))
                        }
                        // Only when room is what is missing.
                        if noSpace, let settings = URL(string: UIApplication.openSettingsURLString) {
                            Button("לפנות מקום") { openURL(settings) }
                                .buttonStyle(KeyStyle(wide: true))
                        }
                    }
                    .padding(.top, Space.s4)
                }
            }
            .frame(width: 316, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Space.s2) {
                    Image(systemName: "checkmark")
                        .font(.iconSmall)
                        .foregroundStyle(SaveChip.goodInk)
                        .frame(width: Size.mark, height: Size.mark)
                        .background(SaveChip.goodGround, in: Circle())
                    Text("הכול נשמר")
                        .font(.app(.heading, .medium))
                        .foregroundStyle(Color.text)
                }
                Text("שמירה אחרונה: \(lastSave). כל קו נשמר ברגע שמרימים את העט.")
                    .padding(.top, Space.s3)
                Text("המחברת נשמרת באייפד עצמו, ולכן גם בלי אינטרנט לא הולך כלום לאיבוד.")
                    .padding(.top, Space.s1)
                Button("שמור עותק בקבצים", systemImage: "arrow.down.to.line") { saveCopy() }
                    .buttonStyle(KeyStyle(wide: true))
                    .padding(.top, Space.s4)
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
