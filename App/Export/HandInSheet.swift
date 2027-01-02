import SwiftUI
import UIKit

/// The file of an assignment: every page as it goes out, under a name that is ready to change, and
/// after it went out, what is left to do on the course's site. How the file is made is not asked, and
/// what was chosen for another file the last time changes nothing here.
struct HandInSheet: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    /// What the file is called until the student says otherwise.
    let usual: String

    @State private var made: HandInFile?
    @State private var failure: String?
    @State private var tries = 0
    /// What the student typed. Nil: the name that is ready.
    @State private var typed: String?
    @State private var sharing: Sharing?
    /// The name of the file that went out of this sheet.
    @State private var went: String?
    @State private var warns = false
    @FocusState private var naming: Bool

    /// What the file is made from; when it changes the file is made again.
    private struct Work: Hashable {
        let pages: [HandIn.Stamp]
        let arriving: Bool
        let tries: Int
    }

    private struct Sharing: Identifiable {
        let id = UUID()
        let url: URL
        let name: String
    }

    init(id: UUID, usual: String) {
        (self.id, self.usual) = (id, usual)
        // The screenshot script: as after the system's list sent it.
        _went = State(initialValue: Launch.assigning == "-after" ? usual + ".pdf" : nil)
    }

    private var notebook: Notebook? { store.notebook(id) }
    private var arriving: Bool { store.isArriving(id) }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: went == nil ? "להגשה" : "הקובץ יצא") {
                RoundKey("סגירה", "xmark") { dismiss() }
            } trailing: { EmptyView() }
            if let notebook, let handIn = notebook.handIn {
                if let went, let out = handIn.out { after(went, out) } else { before(notebook, handIn) }
            }
        }
        .frame(idealWidth: Size.handIn)
        .background(Color.box)
        .fittedSheet()
        .task(id: Work(pages: notebook?.stamps ?? [], arriving: arriving, tries: tries)) { await make() }
        .sheet(item: $sharing) { file in
            ShareFiles(urls: [file.url]) { activity, completed in
                sharing = nil
                guard HandInFile.isOut(activity, completed), let made, let handIn = notebook?.handIn else { return }
                store.wentOut(id, pages: made.stamps, name: HandIn.kept(file.name, version: handIn.version(made.stamps), usual: usual))
                went = file.url.lastPathComponent
            }
        }
        .alert("יש שינויים שלא יצאו בקובץ", isPresented: $warns) {
            Button("לסמן בכל זאת") { mark(anyway: true) }
            Button("ביטול", role: .cancel) {}
        } message: {
            if let out = notebook?.handIn?.out { Text("הקובץ שיצא \(Words.moment(out.at, now: store.now(), joint: " ב־")) לא כולל אותם.") }
        }
    }

    // MARK: Before it goes out

    private func before(_ notebook: Notebook, _ handIn: HandIn) -> some View {
        let version = handIn.version(notebook.stamps), ready = HandIn.title(handIn.name ?? usual, version: version)
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s5) {
                    if handIn.out != nil { lastFile(notebook) }
                    if arriving {
                        line("עמודים עוד מגיעים למחברת. אפשר להוציא את הקובץ אחרי שכולם כאן.")
                    } else if let made {
                        if made.pages.isEmpty { line("המחברת עוד ריקה, ואין מה להוציא.") } else {
                            pictures(notebook, made)
                            facts(made)
                            name(ready, replaces: version > 1)
                        }
                    } else if let failure {
                        line(failure)
                        Button("ניסיון נוסף") { tries += 1 }.buttonStyle(KeyStyle())
                    } else {
                        HStack(spacing: Space.s3) {
                            ProgressView()
                            line("מכינים את הקובץ…")
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Space.s7)
                .padding(.vertical, Space.s4)
            }
            .scrollBounceBehavior(.basedOnSize)
            Button("שיתוף הקובץ") { share(typed ?? ready) }
                .buttonStyle(KeyStyle(filled: true, wide: true))
                .disabled(made?.url == nil || arriving)
                .accessibilityIdentifier("handin.share")
                .padding(.horizontal, Space.s7)
                .padding(.vertical, Space.s4)
        }
    }

    private func line(_ text: String) -> some View {
        Text(text).font(.app(.body)).foregroundStyle(Color.text).fixedSize(horizontal: false, vertical: true)
    }

    /// Where the file that went out before stands, with the student's own mark on it.
    private func lastFile(_ notebook: Notebook) -> some View {
        let state = notebook.handInState ?? .fresh
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s4) { lastWords(state); Spacer(minLength: Space.s2); lastKey(state.isMarked) }
            VStack(alignment: .leading, spacing: Space.s3) { lastWords(state); lastKey(state.isMarked) }
        }
    }

    private func lastWords(_ state: HandIn.State) -> some View {
        Text(Words.handIn(state, now: store.now()) ?? "").font(.app(.body, .medium)).monospacedDigit()
            .foregroundStyle(state.isBehind ? Color.caution : Color.text)
            .accessibilityIdentifier("handin.state")
    }

    private func lastKey(_ isMarked: Bool) -> some View {
        Button(isMarked ? Words.takesMarkBack : Words.marks) { if isMarked { store.markHandedIn(false, in: id) } else { mark() } }
            .buttonStyle(KeyStyle())
            .accessibilityIdentifier("handin.mark")
    }

    /// Every page that goes out, under its number in the notebook.
    private func pictures(_ notebook: Notebook, _ made: HandInFile) -> some View {
        let places = Array(notebook.livePages.enumerated()).filter { made.pages.contains($0.element.id) }
        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: Space.s3) {
                ForEach(places, id: \.element.id) { place, page in
                    VStack(spacing: Space.s1) {
                        PageThumbnail(notebook: id, page: page)
                            .overlay { Rectangle().strokeBorder(Color.edge, lineWidth: Size.hair) }
                            .frame(width: Size.handInPage.width, height: Size.handInPage.height)
                        Text(String(place + 1)).font(.app(.note)).foregroundStyle(Color.text2)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("עמוד \(place + 1)")
                }
            }
            .padding(.horizontal, Space.s7)
        }
        .frame(minHeight: Size.handInPage.height)
        .padding(.horizontal, -Space.s7) // they go on under the sheet's edge
    }

    private func facts(_ made: HandInFile) -> some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            Text("\(Words.pages(made.pages.count)), \(Words.weight(made.weight))").font(.app(.body, .medium)).foregroundStyle(Color.text).monospacedDigit()
                .accessibilityIdentifier("handin.size")
            ForEach([Words.leftOut(made.left, atEnd: made.leftAtEnd), made.taped ? "סרטי הכיסוי פתוחים בקובץ, ומה שמתחתם נראה." : nil].compactMap(\.self), id: \.self) {
                Text($0).font(.app(.note)).foregroundStyle(Color.text2)
            }
            ForEach(made.troubles, id: \.self) { Text($0).font(.app(.note)).foregroundStyle(Color.caution) }
            if case .finished(let skipped) = store.imports[id]?.state, skipped > 0, let job = store.imports[id] {
                Text(job.summary).font(.app(.note)).foregroundStyle(Color.caution)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func name(_ ready: String, replaces: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            FormLabel("שם הקובץ")
            TextField("שם הקובץ", text: Binding(get: { typed ?? ready }, set: { typed = $0 }))
                .font(.app(.body))
                .foregroundStyle(Color.text)
                .autocorrectionDisabled()
                .focused($naming)
                .submitLabel(.done)
                .padding(.horizontal, Space.s4)
                .frame(minHeight: Size.field)
                .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
                .accessibilityIdentifier("handin.name")
            Text("יש קורסים שמבקשים מספר זהות בשם. אפשר להוסיף כאן.").font(.app(.note)).foregroundStyle(Color.text2)
            if replaces {
                Text("אם קובץ קודם כבר ב־Moodle, מחליפים אותו בקובץ הזה.").font(.app(.note, .medium)).foregroundStyle(Color.text)
                    .accessibilityIdentifier("handin.replaces")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func make() async {
        guard went == nil else { return }
        (made, failure) = (nil, nil)
        guard !arriving, let notebook else { return }
        do { made = try await HandInFile.make(of: notebook, store: store) } catch is CancellationError {
            // The pages changed, or the sheet is closed.
        } catch {
            failure = NotebookStore.isOutOfSpace(error) ? NotebookStore.noSpace : "הקובץ לא נוצר. אפשר לנסות שוב."
        }
    }

    private func share(_ name: String) {
        naming = false
        guard let made else { return }
        do { sharing = Sharing(url: try made.named(name), name: name) } catch {
            (self.made, failure) = (nil, NotebookStore.isOutOfSpace(error) ? NotebookStore.noSpace : "הקובץ לא נוצר. אפשר לנסות שוב.")
        }
    }

    // MARK: After

    private func after(_ name: String, _ out: HandIn.Out) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s5) {
                VStack(alignment: .leading, spacing: Space.s1) {
                    line("עכשיו מעלים אותו ב־Moodle ושומרים.")
                    line("אם יש שם כפתור הגשה, לוחצים גם עליו.")
                }
                HStack(spacing: Space.s4) {
                    SignTile(icon: "doc.text")
                    VStack(alignment: .leading, spacing: Space.nudge) {
                        Text(name).font(.app(.body, .medium)).foregroundStyle(Color.text)
                        Text("\(Words.pages(made?.pages.count ?? out.pages.count)), יצא \(Words.moment(out.at, now: store.now(), joint: " ב־"))")
                            .font(.app(.note)).foregroundStyle(Color.text2).monospacedDigit()
                    }
                }
                .accessibilityElement(children: .combine)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.s3) { afterKeys }
                    VStack(spacing: Space.s3) { afterKeys }
                }
                Text("האייפד לא בודק מול Moodle. הסימון הוא רק כדי לזכור.").font(.app(.note)).foregroundStyle(Color.text2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.s7)
            .padding(.vertical, Space.s4)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder private var afterKeys: some View {
        Button(Words.marks) { mark() }.buttonStyle(KeyStyle(filled: true, wide: true)).accessibilityIdentifier("handin.mark")
        Button("עוד לא") { dismiss() }.buttonStyle(KeyStyle(wide: true)).accessibilityIdentifier("handin.notYet")
    }

    /// The student's own word. What did not go out is said first.
    private func mark(anyway: Bool = false) {
        if !anyway, notebook?.handInState?.isBehind == true { return warns = true }
        store.markHandedIn(true, in: id)
        dismiss()
    }
}

/// In the bar of an assignment's notebook: the way to its file.
struct HandInKey: View {
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            Text("להגשה").font(.app(.label, .medium)).foregroundStyle(.white).lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .padding(.horizontal, Space.s4)
                .frame(maxWidth: Size.handInKey)
                .frame(height: Size.capsule)
                .background(Color.keyFill, in: Capsule())
                .modifier(TapTarget())
        }
        .buttonStyle(PressStyle(isKey: true))
        .accessibilityShowsLargeContentViewer { Text("להגשה") }
        .accessibilityHint("הכנת הקובץ של המטלה")
        .accessibilityIdentifier("notebook.handin")
    }
}

/// Under the bar: what went out is not what the page shows now.
struct HandInChip: View {
    @Environment(NotebookStore.self) private var store
    let state: HandIn.State
    let act: () -> Void

    var body: some View {
        Button(action: act) {
            Text(Words.handIn(state, now: store.now()) ?? "").font(.app(.label, .medium)).foregroundStyle(Color.caution).monospacedDigit()
                .padding(.horizontal, Space.s4)
                .frame(minHeight: Size.control)
                .modifier(FloatBox(corner: Size.control / 2))
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("notebook.handin.changed")
    }
}

/// The file of an assignment as it was made, with what is said of it before it goes out.
struct HandInFile {
    /// Nil when there is nothing to hand in.
    var url: URL?
    /// The pages as they were when it was made: what the notebook is held against later.
    let stamps: [HandIn.Stamp]
    let pages: [UUID]
    /// The empty pages that are not in it, and whether all of them stand at the end.
    let left: Int
    let leftAtEnd: Bool
    var weight = 0
    var taped = false
    var troubles: [String] = []

    /// A plain PDF, always made the same way: full size, the paper's lines, every strip of tape open.
    static let options = ExportOptions(tapes: .open)

    static func make(of notebook: Notebook, store: NotebookStore) async throws -> HandInFile {
        let pages = store.pagesToHandIn(of: notebook), live = notebook.livePages.map(\.id)
        var file = HandInFile(stamps: notebook.stamps, pages: pages, left: live.count - pages.count, leftAtEnd: Array(live.prefix(pages.count)) == pages)
        guard !pages.isEmpty else { return file }
        let made = try await ExportJob([notebook], pages: pages, options: options, store: store).files()
        file.url = made.urls.first
        file.weight = (try? file.url?.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        file.taped = made.taped
        file.troubles = (made.unread.isEmpty ? [] : [Words.unread(made.unread, ofOne: true)]) + (made.bare.isEmpty ? [] : [Words.bare(made.bare)])
        return file
    }

    /// The same file under the name the student gave it. The one before may still be on its way, so it stays.
    func named(_ name: String) throws -> URL {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        let named = url.deletingLastPathComponent().appending(path: "\(ExportJob.fileName(name)).pdf")
        if !FileManager.default.fileExists(atPath: named.path(percentEncoded: false)) { try FileManager.default.copyItem(at: url, to: named) }
        return named
    }

    /// Whether the system's list sent the file on its way. A copy and a print stay with the student.
    static func isOut(_ activity: UIActivity.ActivityType?, _ completed: Bool) -> Bool {
        completed && activity != .copyToPasteboard && activity != .print
    }
}

extension NotebookStore {
    /// Pages are still coming into the notebook, or stopped coming in the middle.
    func isArriving(_ id: UUID) -> Bool {
        if case .running = imports[id]?.state { return true }
        return importWaits(in: id)
    }
}
