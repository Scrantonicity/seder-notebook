import PDFKit
import SwiftUI

/// What the student decides before files become pages: which notebook they go to, which of the
/// pages, where the writing room is, and whether a blank page follows each.
struct ImportSheet: View {
    /// Where the pages go.
    enum Target { case one, each, existing }

    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    /// How many files stay out, and a line for each reason; and each by itself, for the end.
    let unread: Int
    let reasons: [String]
    private let refused: [ImportNote]
    /// The subject new notebooks go in, and their folders.
    private let subject: UUID?
    /// What the key at the end of an import of many says.
    private let way: String
    /// Whether files are coming in one after the other, for whoever would close the sheet.
    @Binding private var isBusy: Bool
    /// Called once the pages are on their way, and in their place: with the notebook to open, if there is one to open.
    let onImport: (_ open: UUID?) -> Void

    @State private var files: [PickedFile]
    @State private var previews: [Margin: UIImage]
    @State private var target = Target.one
    @State private var title: String
    /// The notebook to add the pages to.
    @State private var joined: UUID?
    /// The notebook that was open, and the page of it that was on screen: they go in after it.
    private let open: (notebook: UUID, page: UUID?)?
    @State private var choosing = false
    /// Whether only some of the pages are wanted, and which, as typed.
    @State private var partly: Bool
    @State private var range = ""
    /// The choice is kept for the next import.
    @AppStorage("import.room") private var margin = Margin.none
    @State private var blankAfterEach = false
    /// What is seldom changed: which pages, the room beside them, and a blank page after each.
    @State private var showsMore: Bool
    @State private var working: Task<Void, Never>?
    /// The file that is coming in, from 1, when each is a notebook; and whether it is the last by the student's wish.
    @State private var at: Int
    @State private var stopping = false
    /// Whether the screen was kept on before they began to come in.
    @State private var wasAwake = false
    /// What came of that, once it is over.
    @State private var ended: ImportEnd?
    @State private var failure: String?
    /// Whether all the files are listed, when there are many.
    @State private var listsAll = false

    private static let names: [Margin: String] = [.none: "בלי", .right: "מימין", .left: "משמאל", .both: "משני הצדדים"]

    init(picked: PickedFiles, target: Target = .one, after page: UUID? = nil, under subject: UUID? = nil, partly: Bool = false, way: String = "למחברות שלי",
         isBusy: Binding<Bool> = .constant(false), onImport: @escaping (_ open: UUID?) -> Void) {
        (unread, reasons, refused) = (picked.unread, picked.reasons, picked.refused)
        (self.subject, self.way, self.onImport) = (subject, way, onImport)
        _isBusy = isBusy
        _ended = State(initialValue: Launch.importEnd)
        _at = State(initialValue: Launch.sample == "import-going" ? 2 : 0)
        _files = State(initialValue: picked.files)
        // A folder comes in as it is, a notebook for each file, and as one it has the folder's name.
        let folder = picked.files.count > 1 ? picked.files[0].folders.first : nil
        _title = State(initialValue: folder ?? picked.files.first?.name ?? "")
        _previews = State(initialValue: picked.files.first { !$0.isLocked }?.previews ?? [:])
        _joined = State(initialValue: picked.from)
        open = picked.from.map { ($0, page) }
        _target = State(initialValue: folder != nil && target == .one ? .each : target)
        _partly = State(initialValue: partly)
        _showsMore = State(initialValue: partly)
    }

    /// The pages wanted of the one file. Nil for all of them.
    private var places: [Int]? {
        files.count == 1 && partly ? PageRange.places(range, of: files[0].document.pageCount) : nil
    }

    private var isReady: Bool {
        // Of files that are each a notebook, one that stays locked is only left out.
        guard working == nil, target == .each ? files.contains(where: { !$0.isLocked }) : !files.isEmpty && !files.contains(where: \.isLocked) else { return false }
        if files.count == 1, partly, places == nil { return false }
        return target != .existing || joinedNotebook != nil
    }

    /// The one the student chose, or the one that was open; until then the last one worked in.
    private var joinedNotebook: Notebook? {
        let live = store.liveNotebooks.filter { !$0.isBoard } // a file is pages, and a board has none
        return live.first { $0.id == joined } ?? live.max { $0.modified < $1.modified }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let ended {
                SheetBar(title: ended.isStopped ? "הייבוא הופסק" : "הייבוא הסתיים") {
                    RoundKey("סגירה", "xmark") { dismiss() }
                } trailing: {}
                ScrollView {
                    ImportEndView(end: ended, way: way) {
                        dismiss()
                        onImport(nil)
                    }
                }
            } else {
                SheetBar(title: title(of: files.count)) {
                    RoundKey("ביטול", "xmark", action: stop)
                } trailing: {
                    HStack(spacing: Space.s3) {
                        if working != nil { ProgressView().accessibilityLabel("מכינים את העמודים") }
                        RoundKey("ייבוא", "checkmark", filled: true, action: start)
                            .disabled(!isReady)
                            .accessibilityIdentifier("import.start")
                    }
                }
                if at > 0 {
                    Text("האפליקציה צריכה להישאר פתוחה.")
                        .font(.app(.label))
                        .foregroundStyle(Color.text2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Space.s7)
                        .accessibilityIdentifier("import.stayOpen")
                }
                ScrollView { form.disabled(at > 0) }
            }
        }
        .frame(idealWidth: 620)
        .background(Color.box)
        .fittedSheet(vertical: false)
        .interactiveDismissDisabled(isRunning)
        .onChange(of: isRunning) {
            // An iPad that sleeps stops it.
            if isRunning { wasAwake = UIApplication.shared.isIdleTimerDisabled }
            UIApplication.shared.isIdleTimerDisabled = isRunning || wasAwake
        }
        .onChange(of: phase) {
            if phase == .background, isRunning, let working { beforeLeaving("import") { await working.value } }
        }
        .onDisappear {
            if isRunning { UIApplication.shared.isIdleTimerDisabled = wasAwake }
            working?.cancel()
            files.forEach { $0.release() }
            isBusy = false // only now: what came of the files was read
        }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("הבנתי", role: .cancel) {}
        }
    }

    /// Whether files are coming in one after the other.
    private var isRunning: Bool { at > 0 && ended == nil }

    private func title(of count: Int) -> String {
        if at > 0 { return stopping ? "עוצרים אחרי הקובץ הזה" : "קובץ \(at) מתוך \(count)" }
        return count == 1 ? "ייבוא קובץ" : "ייבוא \(count) קבצים"
    }

    /// Closes the sheet. While files come in one after the other, the one on its way comes in
    /// whole first, and then it is said how many did.
    private func stop() {
        guard at > 0 else { return dismiss() }
        stopping = true
        working?.cancel()
    }

    var form: some View {
        VStack(alignment: .leading, spacing: Space.s6) {
            VStack(alignment: .leading, spacing: Space.s2) {
                ForEach($files.prefix(listsAll || files.count <= 6 ? files.count : 5)) { file in
                    FileRow(file: file, remove: files.count > 1 ? { drop(file.wrappedValue) } : nil) {
                        if previews.isEmpty { previews = file.wrappedValue.previews }
                    }
                }
                if !listsAll, files.count > 6 {
                    Button { listsAll = true } label: { Text("עוד \(files.count - 5) קבצים").modifier(LinkLook()) }
                }
                if unread > 0 {
                    Text(unread == 1 ? "קובץ אחד לא נפתח ולא ייכנס." : "\(unread) קבצים לא נפתחו ולא ייכנסו.")
                        .font(.app(.note))
                        .foregroundStyle(Color.caution)
                    ForEach(reasons, id: \.self) { Text($0).font(.app(.note)).foregroundStyle(Color.text2) }
                }
            }
            VStack(alignment: .leading, spacing: Space.s4) {
                if targets.count > 1 { ChoiceRow(options: targets, choice: $target) }
                switch target {
                case .one: name
                case .existing: existing
                case .each:
                    if files.contains(where: { !$0.folders.isEmpty }) {
                        Text("כל תיקייה תהיה נושא, עם התיקיות שבתוכה.").font(.app(.note)).foregroundStyle(Color.text2)
                    }
                    if files.contains(where: \.isLocked) {
                        Text("קובץ שיישאר נעול לא ייכנס, והשאר ייכנסו.").font(.app(.note)).foregroundStyle(Color.text2)
                    }
                }
            }
            Button { withAnimation(Motion.calm) { showsMore.toggle() } } label: {
                HStack(spacing: Space.s3) {
                    VStack(alignment: .leading, spacing: Space.nudge) {
                        Text("עוד אפשרויות").font(.app(.body, .medium)).foregroundStyle(Color.text)
                        if !showsMore, !chosenMore.isEmpty { Text(chosenMore).font(.app(.note)).foregroundStyle(Color.text2) }
                    }
                    Spacer(minLength: Space.s2)
                    Image(icon: "chevron.down").font(.iconSmall).foregroundStyle(Color.text2).rotationEffect(.degrees(showsMore ? 180 : 0))
                }
                .frame(minHeight: Size.control)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityValue(showsMore ? "פתוח" : "סגור")
            .accessibilityIdentifier("import.more")
            if showsMore { more.transition(.opacity) }
        }
        .padding(.horizontal, Space.s7)
        .padding(.top, Space.s6)
        .padding(.bottom, Space.s6)
    }

    /// What of it is not as at first, under its closed row: the room beside the pages is kept from
    /// the last time.
    private var chosenMore: String {
        [partly ? "חלק מהעמודים" : nil, margin == .none ? nil : "מקום לכתוב \(Self.names[margin] ?? "")", blankAfterEach ? "דף ריק אחרי כל עמוד" : nil]
            .compactMap(\.self).joined(separator: ", ")
    }

    private var more: some View {
        VStack(alignment: .leading, spacing: Space.s6) {
            if files.count == 1, files[0].document.pageCount > 1 {
                VStack(alignment: .leading, spacing: Space.s2) {
                    FormLabel("אילו עמודים")
                    ChoiceRow(options: [(false, "כל \(files[0].document.pageCount) העמודים"), (true, "חלק מהעמודים")], choice: $partly)
                    if partly { RangeField(text: $range, count: files[0].document.pageCount) }
                }
            }
            if !previews.isEmpty {
                VStack(alignment: .leading, spacing: Space.s2) {
                    FormLabel("מקום לכתוב ליד כל עמוד · כך ייראה העמוד הראשון")
                    HStack(spacing: Space.s4) {
                        ForEach(Margin.choices, id: \.self) { card($0) }
                    }
                }
            }
            Toggle(isOn: $blankAfterEach) {
                VStack(alignment: .leading, spacing: Space.nudge) {
                    Text("דף ריק אחרי כל עמוד").font(.app(.body, .medium)).foregroundStyle(Color.text)
                    Text("אפשר גם אחר כך, רק אחרי עמודים מסוימים").font(.app(.note)).foregroundStyle(Color.text2)
                }
            }
            .tint(Color.keyFill)
            .frame(minHeight: Size.control)
        }
    }

    /// Only what can be chosen: a file by itself has nothing to be apart from, and in an empty
    /// library there is nothing to join.
    private var targets: [(Target, String)] {
        var targets: [(Target, String)] = files.count == 1 ? [(.one, "מחברת חדשה")] : [(.one, "מחברת אחת"), (.each, "מחברת לכל קובץ")]
        if joinedNotebook != nil { targets.append((.existing, "מחברת קיימת")) }
        return targets
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            FormLabel("שם המחברת")
            TextField("שם המחברת", text: $title)
                .font(.app(.body))
                .foregroundStyle(Color.text)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, Space.s4)
                .frame(minHeight: Size.field)
                .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
        }
    }

    /// The page the files go in after: the one on screen, in the notebook that was open.
    private var page: UUID? {
        guard let open, let notebook = joinedNotebook, notebook.id == open.notebook else { return nil }
        return notebook.livePages.first { $0.id == open.page ?? notebook.lastPage && !$0.isWaiting }?.id
    }

    /// The notebook the pages are added to, and the way to another.
    private var existing: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            FormLabel(page == nil ? "העמודים ייכנסו בסוף המחברת" : "העמודים ייכנסו אחרי הדף שהיה פתוח")
            Button { choosing = true } label: {
                HStack(spacing: Space.s3) {
                    Text(joinedNotebook?.title ?? "").font(.app(.body)).foregroundStyle(Color.text).multilineTextAlignment(.leading)
                    Spacer(minLength: Space.s2)
                    Image(icon: "chevron.up.chevron.down").font(.iconSmall).foregroundStyle(Color.text2)
                }
                .padding(.horizontal, Space.s4)
                .padding(.vertical, Space.s2)
                .frame(minHeight: Size.field)
                .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityHint("בחירת מחברת אחרת")
            .accessibilityIdentifier("import.notebook")
            .popover(isPresented: $choosing) {
                NotebookChooser { joined = $0 }.presented(with: store, thumbnails)
            }
        }
    }

    /// One place for the writing room, shown on the file's own first page.
    private func card(_ option: Margin) -> some View {
        let chosen = margin == option
        return Button { margin = option } label: {
            VStack(spacing: Space.s2) {
                Group {
                    if let preview = previews[option] {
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
            .background(Color.box, in: RoundedRectangle(cornerRadius: Radius.key))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.key).strokeBorder(chosen ? Color.text2 : Color.edge)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func drop(_ file: PickedFile) {
        file.release()
        files.removeAll { $0.id == file.id }
        if target == .each, files.count == 1 { target = .one }
        if let first = files.first { title = first.name }
        previews = files.first { !$0.isLocked }?.previews ?? [:]
    }

    private func start() {
        working = Task {
            if target == .each { await bringEach() } else { await bringOne() }
            working = nil
        }
    }

    /// Each file as a notebook. What came of it takes the place of the questions, here in the sheet.
    private func bringEach() async {
        (at, isBusy) = (1, true)
        let options = ImportOptions(title: "", margin: margin, blankAfterEach: blankAfterEach)
        let end = await store.importEach(files.map(\.coming), options: options, under: subject, out: refused, defaults: Launch.toolDefaults) { at = $0 }
        // Closed before anything happened: there is nothing to say.
        if end.isStopped, !end.hasNews(after: refused.count) { return dismiss() }
        withAnimation(Motion.calm) { ended = end }
        AccessibilityNotification.ScreenChanged().post()
    }

    private func bringOne() async {
        do {
            let open = try await bringIn()
            dismiss()
            onImport(open)
        } catch is CancellationError {
            // The sheet was closed. Nothing was made.
        } catch {
            failure = NotebookStore.isOutOfSpace(error) ? NotebookStore.noSpace : error.localizedDescription
        }
    }

    /// Brings the files into one notebook, new or not, and returns it.
    private func bringIn() async throws -> UUID {
        if target == .existing {
            guard let id = joinedNotebook?.id else { throw ImportError.unreadable }
            let options = ImportOptions(title: joinedNotebook?.title ?? "", margin: margin, blankAfterEach: blankAfterEach), page = page
            try await take(files) { url, name in
                let had = Set(store.notebook(id)?.pages.map(\.id) ?? [])
                try store.importPDF(at: url, name: name, joining: id, after: page, options: options)
                // It opens on the first page that came in.
                if let first = store.notebook(id)?.livePages.first(where: { !had.contains($0.id) }) { store.setLastPage(first.id, in: id) }
            }
            return id
        }
        let typed = title.trimmingCharacters(in: .whitespacesAndNewlines), alone = files.count == 1 ? files[0] : nil
        let options = ImportOptions(title: typed.isEmpty ? files[0].name : typed, margin: margin, blankAfterEach: blankAfterEach)
        // The whole of one file is known when its folder is brought again, also by pages made from it.
        let isMade = alone.map { places == nil && ($0.pdf != $0.url || $0.password != nil) } ?? false
        let original = isMade ? try await NotebookStore.sourceName(of: files[0].url) : nil
        return try await take(files) {
            try store.importPDF(at: $0, name: $1, options: options, under: subject, folders: alone?.folders ?? [], original: original).notebookID
        }
    }

    /// Hands `bring` one PDF with the wanted pages of `files` and its name as a source, and clears it away after.
    private func take<Made>(_ files: [PickedFile], _ bring: (URL, String) throws -> Made) async throws -> Made {
        let url = try await ImportPart.file(of: files.map { ImportPart(url: $0.pdf, password: $0.password, places: places) })
        defer { if !files.contains(where: { $0.pdf == url }) { try? FileManager.default.removeItem(at: url) } }
        let name = try await NotebookStore.sourceName(of: url)
        try Task.checkCancellation()
        return try bring(url, name)
    }
}

/// A file that came in: its name, what it is, and the field for its password when it asks for one.
private struct FileRow: View {
    @Binding var file: PickedFile
    let remove: (() -> Void)?
    let opened: () -> Void
    @State private var password = ""
    @State private var wrong = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            HStack(spacing: Space.s4) {
                Image(icon: file.isLocked ? "lock.doc" : file.isPicture ? "photo" : "doc.text")
                    .font(.iconLarge)
                    .foregroundStyle(Color.text2)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.nudge) {
                    // The end of a file's name tells it from its neighbours as often as the start does.
                    Text(file.name).font(.app(.body, .medium)).foregroundStyle(Color.text).lineLimit(2).truncationMode(.middle)
                    Text(file.details).font(.app(.note)).foregroundStyle(Color.text2).monospacedDigit()
                }
                Spacer(minLength: 0)
                if let remove {
                    Button(action: remove) {
                        Label("הסרת \(file.name)", icon: "xmark")
                            .labelStyle(.iconOnly)
                            .font(.iconSmall)
                            .foregroundStyle(Color.text2)
                            .modifier(TapTarget())
                    }
                    .padding(.trailing, -Space.s3)
                }
            }
            if file.isLocked {
                HStack(spacing: Space.s2) {
                    SecureField("הסיסמה של הקובץ", text: $password)
                        .font(.app(.body))
                        .foregroundStyle(Color.text)
                        .multilineTextAlignment(.leading)
                        .padding(.horizontal, Space.s4)
                        .frame(minHeight: Size.control)
                        .background(Color.box, in: RoundedRectangle(cornerRadius: Radius.small))
                        .submitLabel(.go)
                        .onSubmit(open)
                        .accessibilityIdentifier("import.password")
                    Button("פתיחה", action: open)
                        .buttonStyle(KeyStyle())
                        .disabled(password.isEmpty)
                }
                if wrong {
                    Text("הסיסמה לא מתאימה. אפשר לנסות שוב.").font(.app(.note)).foregroundStyle(Color.caution)
                }
            }
        }
        .padding(Space.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
    }

    private func open() {
        guard !password.isEmpty else { return }
        wrong = !file.unlock(password)
        password = ""
        if !wrong { opened() }
    }
}

/// The notebooks by name, to choose one.
struct NotebookChooser: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let choose: (UUID) -> Void
    @State private var query = ""

    var body: some View {
        let shown = Library.shown(store.notebooks.filter { !$0.isBoard }, on: .all, subjects: store.subjects, query: query, sort: .recent)
        VStack(alignment: .leading, spacing: Space.s2) {
            SearchField(query: $query)
            if shown.isEmpty {
                Text(Words.nothingHere(on: .all, query: query)).font(.app(.body)).foregroundStyle(Color.text2)
                    .padding(.vertical, Space.s3)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(shown) { notebook in
                            Button {
                                choose(notebook.id)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: Space.nudge) {
                                    Text(notebook.title).font(.app(.body)).foregroundStyle(Color.text).lineLimit(2).multilineTextAlignment(.leading)
                                    Text(Words.card(notebook, now: .now)).font(.app(.note)).foregroundStyle(Color.text2).monospacedDigit()
                                }
                                .padding(.vertical, Space.s2)
                                .frame(maxWidth: .infinity, minHeight: Size.field, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle())
                            Color.hair.frame(height: Size.hair)
                        }
                    }
                }
            }
        }
        .padding(Space.s4)
        .frame(idealWidth: LibraryGrid.search + 2 * Space.s4, idealHeight: Space.steps(110))
    }
}
