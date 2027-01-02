import SwiftUI
import UIKit

/// What is to go out of the app: whole notebooks, or pages of one.
struct ExportRequest: Identifiable {
    let id = UUID()
    let notebooks: [UUID]
    /// The page on screen, where there is one.
    var page: UUID?
    /// Pages the student has already chosen: they go out unless something else is asked for.
    var chosen: [UUID] = []
    /// The notebook answers an assignment and its file is to be handed in: what it is called until
    /// the student says otherwise.
    var handIn: String?
}

/// Files of notebooks, to send or to keep. It makes them at once as they were made last time, and
/// shows where they can go; "שינוי" opens the choices.
struct ExportSheet: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let request: ExportRequest

    // How is kept for the next time. Which pages is not: it would be the wrong ones.
    @AppStorage("export.kind") private var keptKind = ExportOptions.Kind.pdf
    @AppStorage("export.weight") private var weight = ExportOptions.Weight.full
    @AppStorage("export.lines") private var lines = true
    @AppStorage("export.tapes") private var tapes = ExportOptions.Tapes.asIs
    @AppStorage("export.recordings") private var recordings = true
    /// The same beside a PDF or a text, where they make a ZIP of the file.
    @AppStorage("export.sound") private var sound = false
    @AppStorage("export.edges") private var edges = false
    /// One of the notebooks has recordings, so whether they go along is asked.
    @State private var recorded = false
    /// The files made last had strips of tape in them, so what becomes of those is asked.
    @State private var taped = false
    @State private var locks = false
    @State private var password = ""
    @State private var scope: Scope
    @State private var range = ""
    @State private var changing: Bool
    @State private var made: ExportJob.Files?
    @State private var done = 0
    @State private var failure: String?
    /// Counts the tries, so that another one starts.
    @State private var tries = 0

    enum Scope: Hashable { case all, this, chosen, range }

    /// What the files are made from; when it changes they are made again.
    private struct Work: Hashable {
        let options: ExportOptions
        let pages: [UUID]?
        let tries: Int
    }

    init(request: ExportRequest, changing: Bool = false) {
        self.request = request
        _scope = State(initialValue: request.chosen.isEmpty ? .all : .chosen)
        _changing = State(initialValue: changing)
    }

    private var notebooks: [Notebook] { request.notebooks.compactMap { store.notebook($0) } }
    /// The one notebook, when only one goes out: then its pages can be chosen.
    private var single: Notebook? { notebooks.count == 1 ? notebooks[0] : nil }
    /// A board goes out as one page the size of what is on it: a PDF, not a picture.
    private var kinds: [ExportOptions.Kind] { notebooks.contains(where: \.isBoard) ? [.pdf, .notebook, .text] : ExportOptions.Kind.allCases }
    private var kind: ExportOptions.Kind { kinds.contains(keptKind) ? keptKind : .pdf }
    private var options: ExportOptions { ExportOptions(kind: kind, weight: weight, lines: lines, tapes: tapes, edges: kind == .pdf && edges,
                                                               password: locks && kind == .pdf ? password : "", recordings: kind.takesRecordings && takesSound.wrappedValue) }
    private var takesSound: Binding<Bool> { kind == .notebook ? $recordings : $sound }

    var body: some View {
        if let name = request.handIn, let notebook = request.notebooks.first { HandInSheet(id: notebook, usual: name) } else { sending }
    }

    private var sending: some View {
        VStack(spacing: 0) {
            SheetBar(title: notebooks.count > 1 ? "שיתוף \(notebooks.count) מחברות" : "שיתוף") {
                RoundKey("סגירה", "xmark") { dismiss() }
            } trailing: {
                if changing {
                    RoundKey("המשך", "checkmark", filled: true) { changing = false }
                        .disabled(places == nil || !ExportOptions.takes(options.password) || (locks && kind == .pdf && password.isEmpty))
                        .accessibilityIdentifier("export.continue")
                }
            }
            if changing {
                ScrollView { form }
            } else {
                summary
                Color.hair.frame(height: Size.hair)
                result.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(idealWidth: 620)
        .background(Color.box)
        .fittedSheet(vertical: false)
        .task { recorded = notebooks.contains { RecordingBook.sent(from: store.audioFolder($0.id)) != nil } }
        .task(id: changing ? nil : Work(options: options, pages: pages, tries: tries)) { await make() }
    }

    // MARK: What goes out

    /// The places from 0 of the pages asked for. Nil when what was typed is not pages of the notebook.
    private var places: [Int]? {
        guard let single, scope == .range else { return [] }
        return PageRange.places(range, of: single.ownPages.count)
    }

    /// The pages that go out, or nil for all of them.
    private var pages: [UUID]? {
        guard let single else { return nil }
        switch scope {
        case .all: return nil
        case .this: return request.page.map { [$0] }
        case .chosen: return request.chosen
        case .range: return places?.map { single.ownPages[$0].id }
        }
    }

    private func make() async {
        guard !changing else { return }
        (made, failure, done) = (nil, nil, 0)
        do {
            made = try await ExportJob(notebooks, pages: pages, options: options, store: store).files { count in
                Task { @MainActor in done = count }
            }
            taped = made?.taped == true
        } catch is CancellationError {
            // Something else was asked for, or the sheet is closed.
        } catch {
            failure = NotebookStore.isOutOfSpace(error) ? NotebookStore.noSpace : "הקובץ לא נוצר. אפשר לנסות שוב."
        }
    }

    // MARK: Sending

    /// "3 עמודים" over "PDF · גודל מלא", and the key that opens the choices.
    private var summary: some View {
        let count = pages?.count ?? notebooks.reduce(0) { $0 + $1.pageCount }
        return HStack(spacing: Space.s4) {
            VStack(alignment: .leading, spacing: Space.nudge) {
                Text(notebooks.count > 1 ? Words.pages(count) : [single?.title, single?.isBoard == true ? Words.board : Words.pages(count)].compactMap(\.self).joined(separator: "\u{200F} · ")) // a name in Latin letters takes no number along
                    .font(.app(.body, .medium))
                    .foregroundStyle(Color.text)
                    .lineLimit(2)
                Text(recorded && kind.takesRecordings ? "\(options.summary) · \(options.recordings ? "עם" : "בלי") ההקלטות" : options.summary).font(.app(.note)).foregroundStyle(Color.text2)
                if let unread = made?.unread, !unread.isEmpty {
                    Text(Words.unread(unread, ofOne: single != nil)).font(.app(.note)).foregroundStyle(Color.caution)
                }
                if let made, !made.untyped.isEmpty, !made.urls.isEmpty {
                    Text("בלי טקסט מוקלד, ולכן בלי קובץ: \(Words.notebooks(made.untyped.count))").font(.app(.note)).foregroundStyle(Color.text2)
                }
            }
            .monospacedDigit()
            Spacer(minLength: Space.s2)
            Button("שינוי") { changing = true }
                .buttonStyle(KeyStyle())
                .accessibilityLabel("שינוי הייצוא")
                .accessibilityIdentifier("export.change")
        }
        .padding(.horizontal, Space.s7)
        .padding(.vertical, Space.s4)
    }

    @ViewBuilder private var result: some View {
        if made?.urls.isEmpty == true {
            Text("אין כאן טקסט מוקלד. כתב היד והתמונות יוצאים בקובץ PDF.")
                .font(.app(.body)).foregroundStyle(Color.text).multilineTextAlignment(.center)
                .padding(Space.s7)
        } else if let made {
            ShareFiles(urls: made.urls).id(made.urls)
        } else if let failure {
            VStack(spacing: Space.s4) {
                Text(failure).font(.app(.body)).foregroundStyle(Color.text).multilineTextAlignment(.center)
                Button("ניסיון נוסף") { tries += 1 }.buttonStyle(KeyStyle())
            }
            .padding(Space.s7)
        } else {
            VStack(spacing: Space.s3) {
                ProgressView()
                Text(done == 0 ? "מכינים את הקובץ…" : "מכינים את הקובץ · עמוד \(done)")
                    .font(.app(.note))
                    .foregroundStyle(Color.text2)
                    .monospacedDigit()
            }
        }
    }

    // MARK: Choosing

    var form: some View {
        VStack(alignment: .leading, spacing: Space.s7) {
            if let single, !single.isBoard {
                VStack(alignment: .leading, spacing: Space.s1) {
                    FormLabel("מה מייצאים")
                    let live = single.ownPages
                    line(.all, "כל המחברת", Words.pages(single.pageCount))
                    if let place = live.firstIndex(where: { $0.id == request.page }) { line(.this, "העמוד הזה", "עמוד \(place + 1)") }
                    if !request.chosen.isEmpty { line(.chosen, "העמודים שנבחרו", Words.pages(request.chosen.count)) }
                    if single.pageCount > 1 {
                        line(.range, "עמודים לפי מספר", nil)
                        if scope == .range { RangeField(text: $range, count: single.pageCount).padding(.leading, Size.mark + Space.s4) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: Space.s2) {
                FormLabel("סוג הקובץ")
                ChoiceRow(options: kinds.map { ($0, $0.title) }, choice: Binding { kind } set: { keptKind = $0 })
                Text(about).font(.app(.note)).foregroundStyle(Color.text2)
            }
            if recorded, kind.takesRecordings {
                Toggle(isOn: takesSound) { Text(kind == .notebook ? "עם ההקלטות" : "עם ההקלטות, בקובץ ZIP אחד").font(.app(.body, .medium)).foregroundStyle(Color.text) }
                    .tint(Color.mark)
                    .frame(minHeight: Size.control)
                    .accessibilityIdentifier("export.recordings")
            }
            if kind == .pdf {
                VStack(alignment: .leading, spacing: Space.s2) {
                    FormLabel("גודל הקובץ")
                    ChoiceRow(options: ExportOptions.Weight.allCases.map { ($0, $0.title) }, choice: $weight)
                    Text(weight == .full ? "התמונות באיכות המקורית." : "התמונות דחוסות, והקובץ קל יותר לשליחה.")
                        .font(.app(.note)).foregroundStyle(Color.text2)
                }
            }
            if kind == .pdf {
                VStack(alignment: .leading, spacing: Space.s2) {
                    Toggle(isOn: $locks) { Text("הקובץ נפתח עם סיסמה").font(.app(.body, .medium)).foregroundStyle(Color.text) }
                        .tint(Color.mark)
                        .frame(minHeight: Size.control)
                        .accessibilityIdentifier("export.locks")
                    if locks {
                        // In plain sight: a slip in it would make a file that nobody opens.
                        TextField("הסיסמה של הקובץ", text: $password)
                            .font(.app(.body))
                            .foregroundStyle(Color.text)
                            .keyboardType(.asciiCapable)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, Space.s4)
                            .frame(minHeight: Size.field)
                            .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
                            .accessibilityIdentifier("export.password")
                        Text(ExportOptions.takes(password) ? "הסיסמה לא נשמרת כאן. בלי הסיסמה אי אפשר לפתוח את הקובץ."
                             : "עד 32 תווים: אותיות באנגלית, ספרות וסימנים, בלי רווחים.")
                            .font(.app(.note))
                            .foregroundStyle(ExportOptions.takes(password) ? Color.text2 : Color.caution)
                    }
                }
            }
            if kind == .pdf {
                Toggle(isOn: $edges) { Text("עם שוליים לבנים להדפסה ולתיוק").font(.app(.body, .medium)).foregroundStyle(Color.text) }
                    .tint(Color.mark)
                    .frame(minHeight: Size.control)
                    .accessibilityIdentifier("export.edges")
            }
            // Asked only where there is something to leave out.
            if kind.isDrawn, notebooks.contains(where: { $0.ownPages.contains { $0.paper != .blank } }) {
                Toggle(isOn: $lines) {
                    Text("עם השורות והמשבצות של הדף").font(.app(.body, .medium)).foregroundStyle(Color.text)
                }
                .tint(Color.mark)
                .frame(minHeight: Size.control)
            }
            if taped, kind.isDrawn {
                VStack(alignment: .leading, spacing: Space.s2) {
                    FormLabel("סרטי כיסוי")
                    ChoiceRow(options: ExportOptions.Tapes.allCases.map { ($0, $0.title) }, choice: $tapes)
                }
            }
        }
        .padding(.horizontal, Space.s7)
        .padding(.vertical, Space.s6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What the kind of file that is chosen is good for.
    private var about: String {
        switch kind {
        case .pdf where single?.isBoard == true: "\u{200F}PDF של עמוד אחד, בגודל של מה שעל הלוח. טקסט מוקלד נשאר טקסט."
        case .pdf: "קובץ אחד עם כל העמודים. טקסט מוקלד נשאר טקסט."
        case .notebook: "אפשר להמשיך לערוך ולכתוב בה. נפתחת רק באפליקציה הזאת, כמחברת חדשה."
        case .text: "רק מה שהוקלד, לעריכה בתוכנת מסמכים (קובץ RTF). כתב יד ותמונות לא נכללים."
        case .png, .jpeg: "תמונה לכל עמוד."
        }
    }

    private func line(_ value: Scope, _ title: String, _ detail: String?) -> some View {
        ChoiceLine(title: title, detail: detail, chosen: scope == value) { scope = value }
    }
}

/// Where the pages wanted are typed: "1-5, 8". Numbers and dashes run from the left.
struct RangeField: View {
    @Binding var text: String
    let count: Int

    private var wrong: Bool { !text.isEmpty && PageRange.places(text, of: count) == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            TextField("1-5, 8", text: $text)
                .font(.app(.body))
                .monospacedDigit()
                .foregroundStyle(Color.text)
                .multilineTextAlignment(.trailing)
                .environment(\.layoutDirection, .leftToRight)
                .keyboardType(.numbersAndPunctuation)
                .padding(.horizontal, Space.s4)
                .frame(minHeight: Size.field)
                .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
                .accessibilityLabel("מספרי העמודים")
                .accessibilityIdentifier("range")
            Text(wrong ? "אפשר לכתוב מספרים מ־1 עד \(count), למשל \u{2066}1-5, 8\u{2069}" : "טווחים ומספרים, עם פסיק ביניהם")
                .font(.app(.note))
                .foregroundStyle(wrong ? Color.caution : Color.text2)
        }
    }
}

/// The system's list of where files can go. `done` is told what was chosen there, and whether it was finished.
struct ShareFiles: UIViewControllerRepresentable {
    let urls: [URL]
    var done: ((UIActivity.ActivityType?, Bool) -> Void)?
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        if let done { controller.completionWithItemsHandler = { activity, completed, _, _ in done(activity, completed) } }
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
