import SwiftUI
import UniformTypeIdentifiers
import VisionKit

/// The library: every notebook with its first page as its face, the trash, and whether
/// everything is saved. A notebook opens over all of it.
struct LibraryView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    /// The notebook that is open, if one is. It is set, never added to: a second tap on a card
    /// before the notebook is on screen must not open the notebook twice, since two canvases on
    /// one notebook write over each other's ink.
    @State private var path: [UUID] = []
    /// The shelf the student chose in the side bar. What is shown is `shelf`.
    @State private var chosenShelf = Library.Shelf.all
    @State private var inTrash = false
    /// In a window too narrow to keep the side bar open, whether it is drawn over the notebooks.
    @State private var sideBarOpen = false
    /// The notebooks chosen while choosing; nil when not choosing.
    @State private var chosen: Set<UUID>?
    /// What is typed in the field over the notebooks.
    @State private var query = ""
    @AppStorage(Library.sortKey) private var sort = Library.Sort.recent
    @State private var renaming = Renaming()
    @State private var naming = SubjectNaming()
    /// The subject the student asked to delete, while they are asked whether to.
    @State private var deleting: UUID?
    @State private var creating = false
    @State private var settingsOpen = false
    @State private var pickingFile = false
    @State private var picked: PickedPDF?
    @State private var scanning = false
    /// The notebook to try things out in, while the card that offers it at the first launch is up.
    @State private var welcome: UUID?

    /// The shelf on screen: the chosen one while the side bar still lists it, else everything.
    private var shelf: Library.Shelf {
        Library.standing(chosenShelf, notebooks: store.notebooks, subjects: store.subjects)
    }

    private var notebooks: [Notebook] {
        Library.shown(store.notebooks, on: shelf, subjects: store.subjects, query: query, sort: sort)
    }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { window in
                // The side bar stays open where it leaves room for four notebooks in a row.
                let wide = window.size.width >= 1000
                HStack(spacing: 0) {
                    if wide {
                        sideBar.frame(width: LibraryGrid.sideBar)
                        Color.hair.frame(width: Size.hair).ignoresSafeArea()
                    }
                    pane(wide: wide, width: window.size.width - (wide ? LibraryGrid.sideBar + Size.hair : 0))
                }
                .overlay(alignment: .leading) {
                    if !wide && sideBarOpen {
                        ZStack(alignment: .leading) {
                            Color.black.opacity(0.25).ignoresSafeArea().onTapGesture { sideBarOpen = false }
                            sideBar.frame(width: LibraryGrid.sideBar)
                        }
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { NotebookView(notebookID: $0) }
            .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.pdf]) { result in
                do {
                    picked = try PickedPDF(try result.get())
                } catch {
                    store.lastError = ImportError.unreadable.localizedDescription
                }
            }
            .sheet(item: $picked) { file in
                // The notebook opens on its first slide while the others arrive.
                ImportSheet(file: file) { land($0) }
                    .presented(with: store, thumbnails)
            }
            .fullScreenCover(isPresented: $scanning) {
                DocumentScanner { pages in
                    scanning = false
                    importScan(pages)
                }
                .ignoresSafeArea()
            }
            .sheet(isPresented: $creating) {
                NewNotebookSheet { land($0) }
                    .presented(with: store, thumbnails)
            }
            .sheet(isPresented: $settingsOpen) {
                SettingsSheet(tools: ToolState.held(defaults: Launch.toolDefaults)).presented(with: store, thumbnails)
            }
            .modifier(RenameAlert(renaming: $renaming))
            .alert(naming.subject == nil ? "נושא חדש" : "שם הנושא", isPresented: $naming.open) {
                TextField("שם", text: $naming.name)
                Button("שמירה") { saveSubject() }
                Button("ביטול", role: .cancel) {}
            }
            .alert("משהו השתבש", isPresented: Binding(get: { store.lastError != nil },
                                                    set: { if !$0 { store.lastError = nil } })) {
                Button("הבנתי", role: .cancel) {}
            } message: {
                Text(store.lastError ?? "")
            }
        }
        // Above the pen tools in a notebook, near the bottom edge in the library.
        .overlay(alignment: .bottom) { UndoToast().padding(.bottom, path.isEmpty ? Space.s6 : Space.steps(34)) }
        .animation(Motion.calm, value: store.lastTrashed)
        // The card is for the library: opening any notebook is an answer to it.
        .onChange(of: path) { welcome = nil }
        .task {
            if Launch.isOrdinary { welcome = SampleNotebook.firstLaunch(store) }
            Launch.importForTest(into: store)
            // The screenshot script: sample notebooks, and the screen it named. A screen that is
            // not one of the library's is in the lecture notebook.
            guard let screen = Launch.sample else { return }
            if screen == "start" {
                // The notebook the first launch made, on its first page.
                path = Array(store.liveNotebooks.filter(\.isSample).map(\.id).prefix(1))
                return
            }
            guard let lecture = Launch.seedSample(store) else { return }
            switch screen {
            case "library": break
            case "subjects":
                // One subject chosen: its notebooks, and the side bar with every subject.
                if let subject = Launch.seedSubjects(store) { chosenShelf = .subject(subject) }
            case "search":
                // A search in progress, among notebooks of which one is pinned.
                _ = Launch.seedSubjects(store)
                query = "הרצאה"
            case "chosen":
                // Two notebooks chosen, with what can be done to them.
                _ = Launch.seedSubjects(store)
                chosen = Set(notebooks.prefix(2).map(\.id))
            case "trash": inTrash = true
            case "new":
                try? await Task.sleep(for: .seconds(1)) // a sheet asked for before the window is up is not shown
                creating = true
            case "settings":
                try? await Task.sleep(for: .seconds(1))
                settingsOpen = true
            case "import":
                // As after choosing a deck of slides in the files.
                try? await Task.sleep(for: .seconds(1))
                picked = try? PickedPDF(Launch.slides())
            case "bookmarks":
                Launch.seedBookmarks(store, in: lecture)
                path = [lecture]
            default: path = [lecture]
            }
        }
    }

    // MARK: The side bar

    private var sideBar: some View {
        let rows = Library.sidebar(store.notebooks, subjects: store.subjects)
        return VStack(alignment: .leading, spacing: 0) {
            Text("מחברות")
                .font(.appTitle(.title))
                .foregroundStyle(Color.text)
                .padding(.horizontal, Space.s2)
                .padding(.top, Space.s4)
                .padding(.bottom, Space.s4)
            // A list, so that the subjects scroll when they are many, and are put in order by dragging.
            List {
                ForEach(rows.filter { $0.shelf == .all }) { shelfRow($0, .icon("square.grid.2x2")) }
                ForEach(store.subjects) { subject in
                    if let row = rows.first(where: { $0.shelf == .subject(subject.id) }) {
                        shelfRow(row, .dot(row.colour))
                            .contextMenu { subjectMenu(subject) }
                            .modifier(SubjectDeletion(subject: subject, asked: $deleting))
                    }
                }
                .onMove { store.moveSubject(fromOffsets: $0, toOffset: $1) }
                ForEach(rows.filter { $0.shelf == .noSubject }) { shelfRow($0, .icon("tray")) }
                Button {
                    naming = SubjectNaming(open: true)
                } label: {
                    sideBarLabel("נושא", .icon("plus"), quiet: true)
                }
                .buttonStyle(PressStyle())
                .modifier(SideBarRow())
                .accessibilityLabel("נושא חדש")
                .accessibilityIdentifier("sideBar.addSubject")
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, Size.control)
            Button {
                settingsOpen = true
                sideBarOpen = false
            } label: {
                sideBarLabel("עט ואצבע", .icon("hand.draw"))
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("sideBar.settings")
            Button {
                show(trash: true)
            } label: {
                sideBarLabel("סל מחזור", .icon("trash"), count: store.trashItems.isEmpty ? nil : store.trashItems.count, on: inTrash)
            }
            .buttonStyle(PressStyle())
            .accessibilityAddTraits(inTrash ? .isSelected : [])
            .accessibilityIdentifier("sideBar.trash")
            SaveLine()
                .padding(.horizontal, Space.s3)
                .padding(.top, Space.s4)
                .padding(.bottom, Space.s1)
        }
        .padding(.horizontal, Space.s4)
        .padding(.top, Space.s4)
        .padding(.bottom, Space.s4)
        .frame(maxHeight: .infinity)
        .background(Color.side.ignoresSafeArea())
    }

    /// What stands at the start of a side-bar row: a picture, or the dot of a subject's colour.
    private enum SideMark {
        case icon(String)
        case dot(String?)
    }

    /// A shelf of notebooks in the side bar: everything, a subject, or the notebooks under none.
    private func shelfRow(_ row: Library.Row, _ mark: SideMark) -> some View {
        let on = !inTrash && shelf == row.shelf
        return Button {
            show(row.shelf)
        } label: {
            sideBarLabel(row.title, mark, count: row.count, on: on)
        }
        .buttonStyle(PressStyle())
        .modifier(SideBarRow())
        .accessibilityLabel(row.label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(row.shelf == .all ? "sideBar.all" : row.shelf == .noSubject ? "sideBar.noSubject" : "sideBar.subject")
    }

    private func show(_ shelf: Library.Shelf = .all, trash: Bool = false) {
        (chosenShelf, inTrash) = (shelf, trash)
        chosen = nil
        sideBarOpen = false
    }

    /// `count` nil: no number. `quiet`: a row that offers to add, not a place to go.
    private func sideBarLabel(_ title: String, _ mark: SideMark, count: Int? = nil, on: Bool = false, quiet: Bool = false) -> some View {
        HStack(spacing: Space.s3) {
            Group {
                switch mark {
                case .icon(let name):
                    Image(systemName: name).font(quiet ? .iconSmall : .iconBar).foregroundStyle(quiet ? Color.text3 : Color.text2)
                case .dot(let colour):
                    Circle().fill(Color.subject(colour)).frame(width: Size.subjectDot, height: Size.subjectDot)
                }
            }
            .frame(width: Size.iconColumn)
            if quiet {
                Text(title).font(.app(.body)).foregroundStyle(Color.text3)
            } else {
                Text(title).marked(on).lineLimit(1)
            }
            Spacer()
            if let count {
                Text("\(count)").font(.app(.label)).foregroundStyle(Color.text3).monospacedDigit()
            }
        }
        .padding(.horizontal, Space.s3)
        .frame(minHeight: Size.control)
        .contentShape(Rectangle())
    }

    // MARK: Subjects

    /// What a long press on a subject offers.
    @ViewBuilder private func subjectMenu(_ subject: Subject) -> some View {
        Button("שינוי שם", systemImage: "pencil") { naming = SubjectNaming(open: true, subject: subject.id, name: subject.name) }
        Picker(selection: Binding(get: { subject.colour }, set: { store.setSubjectColour($0, subject: subject.id) })) {
            ForEach(Subject.palette, id: \.self) { colour in
                Label { Text(Words.colour(colour)) } icon: { ColourDot.image(colour) }.tag(String?.some(colour))
            }
        } label: {
            Label("צבע", systemImage: "paintpalette")
        }
        .pickerStyle(.menu)
        Button("מחיקה", systemImage: "trash", role: .destructive) { deleting = subject.id }
    }

    /// The name typed for a new subject or for one that has a name already. Notebooks that
    /// were on their way to a new subject go under it.
    private func saveSubject() {
        if let subject = naming.subject {
            store.renameSubject(subject, to: naming.name)
        } else {
            let made = store.createSubject(name: naming.name, colour: Library.nextColour(after: store.subjects))
            if !naming.moving.isEmpty {
                store.setSubject(made.id, notebooks: naming.moving)
                chosen = nil
            }
        }
    }

    /// Where notebooks can be moved: each subject and none, the place they are in now ticked,
    /// and a new subject. `done` is called once they were moved.
    @ViewBuilder private func moveMenu(_ ids: [UUID], done: @escaping () -> Void = {}) -> some View {
        ForEach(Library.targets(for: store.notebooks.filter { ids.contains($0.id) }, subjects: store.subjects)) { target in
            Toggle(isOn: Binding(get: { target.on }, set: { _ in
                store.setSubject(target.subject, notebooks: ids)
                done()
            })) {
                Label { Text(target.title) } icon: {
                    if target.subject == nil { Image(systemName: "tray") } else { ColourDot.image(target.colour) }
                }
            }
        }
        Button("נושא חדש", systemImage: "plus") { naming = SubjectNaming(open: true, moving: ids) }
    }

    /// A notebook that was just made: under the subject on screen, and open.
    private func land(_ notebook: UUID) {
        if let subject = Library.landing(on: shelf) { store.setSubject(subject, notebooks: [notebook]) }
        path = [notebook]
    }

    // MARK: The notebooks, or the trash

    private func pane(wide: Bool, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s2) {
                if !wide {
                    Button { sideBarOpen = true } label: {
                        Label("הצגת הסרגל", systemImage: "sidebar.leading")
                            .labelStyle(.iconOnly)
                            .font(.iconBar)
                            .foregroundStyle(Color.text2)
                            .modifier(TapTarget())
                    }
                    .padding(.leading, -Space.s2)
                    .accessibilityIdentifier("library.sideBar")
                }
                Text(title)
                    .font(.appTitle(.title))
                    .foregroundStyle(Color.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 12)
                // In half a screen the keys for what is chosen keep their pictures only.
                keys(wordless: width < LibraryGrid.wordless)
            }
            .frame(minHeight: Size.control)
            .padding(.horizontal, Space.s9)
            .padding(.top, Space.s7)
            .padding(.bottom, inTrash ? Space.s4 : Space.s6)

            if inTrash {
                TrashView()
            } else if store.liveNotebooks.isEmpty {
                EmptyLibrary(create: createAtOnce) { pickingFile = true }
            } else if notebooks.isEmpty {
                // An empty subject has nothing to find or to order; a search that found nothing keeps its field.
                if !query.isEmpty { finding }
                Text(Words.nothingHere(on: shelf, query: query))
                    .font(.app(.heading))
                    .foregroundStyle(Color.text2)
                    .padding(.horizontal, Space.s9)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .accessibilityIdentifier("library.nothingHere")
            } else {
                finding
                let grid = LibraryGrid(width: width - 2 * Space.s9)
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(LibraryGrid.card), spacing: grid.gap, alignment: .top), count: grid.columns),
                              alignment: .leading, spacing: Space.s6) {
                        ForEach(notebooks) { card($0) }
                    }
                    .padding(.horizontal, Space.s9)
                    .padding(.bottom, Space.s9)
                }
            }
            if !wide {
                SaveLine()
                    .padding(.horizontal, Space.s9)
                    .padding(.top, Space.s4)
                    .padding(.bottom, Space.s6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.systemBackground))
        .overlay {
            // Over the notebooks, and gone with the notebook it offers.
            if let welcome, !inTrash, shelf == .all, store.notebook(welcome)?.deletedAt == nil {
                // A little under the middle, clear of the notebook it offers.
                WelcomeCard(open: { path = [welcome] }, later: { self.welcome = nil })
                    .padding(.top, Space.steps(32))
                    .transition(.opacity)
            }
        }
        .animation(Motion.calm, value: welcome)
    }

    private var title: String {
        if inTrash { return "סל מחזור" }
        if let chosen { return Words.chosenNotebooks(chosen.count) }
        return Library.sidebar(store.notebooks, subjects: store.subjects).first { $0.shelf == shelf }?.title ?? Library.everything
    }

    @ViewBuilder private func keys(wordless: Bool) -> some View {
        if inTrash {
            if !store.trashItems.isEmpty {
                HoldToDelete(name: "ריקון הסל", rest: .danger, hintBelow: true) { store.emptyTrash() } label: { Text("ריקון הסל") }
                    .accessibilityIdentifier("trash.empty")
            }
        } else if let chosen {
            Menu {
                moveMenu(notebooks.map(\.id).filter(chosen.contains)) { self.chosen = nil }
            } label: {
                Label("העברה לנושא", systemImage: "folder").labelStyle(KeyLabel(wordless: wordless)).modifier(KeyLook())
            }
            .disabled(chosen.isEmpty)
            .opacity(chosen.isEmpty ? 0.4 : 1)
            .accessibilityIdentifier("library.moveChosen")
            Button(Library.CardAction.trash.title, systemImage: "trash") {
                store.trashNotebooks(notebooks.map(\.id).filter(chosen.contains))
                self.chosen = nil
            }
            .labelStyle(KeyLabel(wordless: wordless))
            .buttonStyle(KeyStyle(tint: .caution))
            .disabled(chosen.isEmpty)
            .accessibilityIdentifier("library.trashChosen")
            Button("סיום") { self.chosen = nil }
                .buttonStyle(KeyStyle(filled: true))
                .accessibilityIdentifier("library.done")
        } else {
            if !notebooks.isEmpty {
                Button("בחירה") { chosen = [] }
                    .buttonStyle(KeyStyle())
                    .accessibilityIdentifier("library.choose")
            }
            Menu {
                Button { pickingFile = true } label: {
                    Text("ייבוא PDF")
                    Text("מהקבצים באייפד")
                    Image(systemName: "arrow.down.doc")
                }
                // Where there is a camera to scan with.
                if DocumentScanner.isSupported {
                    Button { scanning = true } label: {
                        Text("סריקת מסמך")
                        Text("דף מודפס הופך לדף במחברת")
                        Image(systemName: "doc.viewfinder")
                    }
                }
                Button("מחברת ריקה", systemImage: "square.and.pencil") { creating = true }
            } label: {
                Label("חדש", systemImage: "plus").modifier(KeyLook(filled: true))
            }
            .accessibilityIdentifier("library.new")
        }
    }

    private func card(_ notebook: Notebook) -> some View {
        let isChosen = chosen?.contains(notebook.id) ?? false
        return Button {
            if chosen == nil {
                path = [notebook.id]
            } else if isChosen {
                chosen?.remove(notebook.id)
            } else {
                chosen?.insert(notebook.id)
            }
        } label: {
            NotebookCard(notebook: notebook, chosen: chosen == nil ? nil : isChosen)
        }
        .buttonStyle(PressStyle())
        .contextMenu {
            ForEach(Library.cardMenu(for: notebook), id: \.self) { action in
                switch action {
                case .move:
                    Menu {
                        moveMenu([notebook.id])
                    } label: {
                        Label(action.title, systemImage: action.icon)
                    }
                // No question first: it goes to the trash, and a line offers the way back.
                case .trash: Button(action.title, systemImage: action.icon, role: .destructive) { store.trashNotebook(notebook.id) }
                default: Button(action.title, systemImage: action.icon) { act(action, on: notebook) }
                }
            }
        }
        .accessibilityValue(notebook.isPinned ? "מוצמדת" : "")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("library.notebook")
    }

    private func act(_ action: Library.CardAction, on notebook: Notebook) {
        switch action {
        case .rename: renaming = Renaming(notebook)
        // When no copy could be made the store says why, and the library shows it.
        case .duplicate: store.duplicateNotebook(notebook.id)
        case .pin: store.setPinned(true, notebook: notebook.id)
        case .unpin: store.setPinned(false, notebook: notebook.id)
        case .move, .trash: break // a menu and a key of their own
        }
    }

    // MARK: Finding a notebook

    /// Over the notebooks: a field that finds by name among those on screen, and their order.
    private var finding: some View {
        HStack(spacing: Space.s3) {
            HStack(spacing: Space.s2) {
                Image(systemName: "magnifyingglass").font(.iconRow).foregroundStyle(Color.text3)
                // The words that say what the field is for are drawn here: the system's own
                // do not always start at the side the typing starts at.
                TextField("", text: $query)
                    .font(.app(.body))
                    .foregroundStyle(Color.text)
                    .multilineTextAlignment(.leading)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .background(alignment: .leading) {
                        if query.isEmpty { Text("חיפוש לפי שם").font(.app(.body)).foregroundStyle(Color.text3).accessibilityHidden(true) }
                    }
                    .accessibilityLabel("חיפוש לפי שם")
                    .accessibilityIdentifier("library.search")
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Label("ניקוי החיפוש", systemImage: "xmark.circle.fill")
                            .labelStyle(.iconOnly)
                            .font(.iconRow)
                            .foregroundStyle(Color.text3)
                            .modifier(TapTarget())
                    }
                    .accessibilityIdentifier("library.clearSearch")
                }
            }
            .padding(.leading, Space.s3)
            .padding(.trailing, query.isEmpty ? Space.s3 : 0)
            .frame(maxWidth: LibraryGrid.search, minHeight: Size.control)
            .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
            Spacer(minLength: 0)
            Menu {
                Picker("סדר", selection: $sort) {
                    ForEach(Library.Sort.allCases) { Text($0.title).tag($0) }
                }
            } label: {
                HStack(spacing: Space.s1) {
                    Image(systemName: "arrow.up.arrow.down").font(.iconSmall).foregroundStyle(Color.text3)
                    Text(sort.title).font(.app(.label, .medium)).foregroundStyle(Color.text2)
                }
                .modifier(TapTarget())
            }
            .accessibilityLabel("סדר: \(sort.title)")
            .accessibilityIdentifier("library.sort")
        }
        .padding(.horizontal, Space.s9)
        .padding(.bottom, Space.s5)
    }

    /// The pages a scan took become a notebook named for today, "סריקה 8.12", open on its
    /// first page. `pages` is empty when the student gave up, and nil when the scan failed.
    /// ponytail: the file is made on the main actor, a moment for each page; make it off the
    /// main actor, with a line that says so, if a scan of a whole lecture holds the screen.
    private func importScan(_ pages: [UIImage]?) {
        guard let pages else {
            store.lastError = "הסריקה לא הצליחה."
            return
        }
        guard !pages.isEmpty else { return }
        do {
            let file = try scanPDF(pages)
            defer { try? FileManager.default.removeItem(at: file) } // the notebook has its own copy
            let today = Calendar.current.dateComponents([.day, .month], from: .now)
            let options = ImportOptions(title: "סריקה \(today.day ?? 1).\(today.month ?? 1)", margin: .none, blankAfterEach: false)
            land(try store.importPDF(at: file, options: options).notebookID)
        } catch {
            store.lastError = error.localizedDescription
        }
    }

    /// One tap from the empty library: a white lined notebook named for today, open to write in.
    private func createAtOnce() {
        land(store.create(title: NewNotebookSheet.defaultTitle()).id)
    }
}

/// A key's picture and word, or in a narrow window its picture alone (the word stays for VoiceOver).
private struct KeyLabel: LabelStyle {
    let wordless: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.s2) {
            configuration.icon
            if !wordless { configuration.title }
        }
    }
}

/// A subject that is being named: a new one, or one that has a name already.
private struct SubjectNaming: Equatable {
    /// Whether the name is being asked for now.
    var open = false
    /// Nil: a new subject.
    var subject: UUID?
    var name = ""
    /// The notebooks to put under the new subject once it has its name.
    var moving: [UUID] = []
}

/// A row of the side bar's list, laid out by the side bar and not by the list.
private struct SideBarRow: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// Asks before a subject is deleted, and says that its notebooks stay.
private struct SubjectDeletion: ViewModifier {
    @Environment(NotebookStore.self) private var store
    let subject: Subject
    @Binding var asked: UUID?

    func body(content: Content) -> some View {
        let question = Words.subjectDeletion(subject, notebooks: store.notebooks)
        content
            .confirmationDialog(question.title, isPresented: Binding(get: { asked == subject.id }, set: { if !$0 { asked = nil } }),
                                titleVisibility: .visible) {
                Button("מחיקת הנושא", role: .destructive) { store.deleteSubject(subject.id) }
                Button("ביטול", role: .cancel) {}
            } message: {
                Text(question.message)
            }
    }
}

/// The dot of a subject's colour for a menu, which draws a picture in its own tint unless the
/// picture says otherwise.
private enum ColourDot {
    static func image(_ colour: String?) -> Image {
        Image(uiImage: (UIImage(systemName: "circle.fill") ?? UIImage()).withTintColor(.subject(colour), renderingMode: .alwaysOriginal))
    }
}

/// Whether everything is on disk, in words, as in a notebook's top bar.
private struct SaveLine: View {
    @Environment(NotebookStore.self) private var store

    private var failed: Bool {
        if case .failed = store.saveState { true } else { false }
    }

    var body: some View {
        HStack(spacing: Space.s2) {
            Circle().fill(failed ? SaveChip.warning : SaveChip.good).frame(width: Size.dot, height: Size.dot)
            Text(store.saveState.libraryLine(empty: store.liveNotebooks.isEmpty))
        }
        .font(.app(.note))
        .foregroundStyle(Color.text3)
        .monospacedDigit()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("library.saveLine")
    }
}

/// A notebook in the library: its first page as it really looks, its name, and its age and length.
private struct NotebookCard: View {
    let notebook: Notebook
    /// Nil when notebooks are not being chosen.
    let chosen: Bool?

    /// The first page, and the second with it when both are low, as the pages of slides are.
    private var face: [Page] {
        let pages = notebook.livePages.prefix(2)
        return pages.count == 2 && pages.allSatisfy({ $0.size.height < $0.size.width * 0.7 }) ? Array(pages) : Array(pages.prefix(1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s1) {
            // A tile of one shape for every notebook, whatever the shape of its pages.
            RoundedRectangle(cornerRadius: Radius.surface)
                .fill(Color.side)
                .frame(width: LibraryGrid.card, height: LibraryGrid.tile)
                .overlay {
                    VStack(spacing: Space.s2) {
                        ForEach(face) { page in
                            PageThumbnail(notebook: notebook.id, page: page)
                                .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                                .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Color(UIColor.pageEdge)) }
                        }
                    }
                    // An upright page keeps more of the tile around it than a slide does.
                    .padding(.horizontal, face.contains { $0.size.height < $0.size.width } ? Space.nudge : Space.s2)
                    .padding(.vertical, Space.s2)
                }
            .overlay(alignment: .topLeading) {
                if let chosen {
                    SelectionMark(on: chosen).padding(Space.s2)
                } else if notebook.isSample {
                    SampleTag().padding(Space.s2)
                }
            }
            .overlay(alignment: .topTrailing) {
                // Kept at the head of the library: a small pin says why it is there.
                if notebook.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.iconSmall)
                        .foregroundStyle(Color.text2)
                        .frame(width: Space.s6, height: Space.s6)
                        .background(Color(.systemBackground), in: Circle())
                        .overlay { Circle().strokeBorder(Color.edge) }
                        .padding(Space.s2)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                if chosen == true { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.keyFill, lineWidth: Size.ring) }
            }
            .padding(.bottom, Space.s2)
            Text(notebook.title)
                .font(.app(.label, .medium))
                .foregroundStyle(Color.text)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(Words.card(notebook, now: .now))
                .font(.app(.note))
                .foregroundStyle(Color.text3)
                .monospacedDigit()
        }
        .frame(width: LibraryGrid.card, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// The library before its first notebook: two doors, a new notebook and a file to bring in.
private struct EmptyLibrary: View {
    let create: () -> Void
    let pickFile: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s10) {
                Text("עוד אין כאן מחברות. כל מחברת תופיע כאן עם הדף הראשון שלה, כדי שיהיה קל לזהות אותה.")
                    .font(.app(.heading))
                    .lineSpacing(5)
                    .foregroundStyle(Color.text2)
                    .frame(maxWidth: 560, alignment: .leading)
                // Side by side where there is room for both.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320, maximum: 380), spacing: Space.s6)], alignment: .leading, spacing: Space.s4) { doors }
            }
            .padding(.horizontal, Space.s9)
            .padding(.bottom, Space.s9)
        }
    }

    @ViewBuilder private var doors: some View {
        door("מחברת חדשה", "דף שורות לבן. את הנייר אפשר להחליף בכל דף.", badge: "plus", action: create) {
            // The ruling drawn coarse, so that it reads at this size.
            Image(uiImage: PaperRenderer.sample(.lined, color: .white, width: 100))
                .border(Color(UIColor.pageEdge))
        }
        .accessibilityIdentifier("library.firstNotebook")
        door("ייבוא PDF", "מהקבצים באייפד. כל שקף הופך לדף שאפשר לכתוב עליו.", badge: "arrow.down.doc", action: pickFile) {
            // A slide with a heading, and room to write beside it.
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: Space.s2) {
                    Color(red: 0.06, green: 0.23, blue: 0.36).frame(height: Space.s4)
                    ForEach([62, 48, 54], id: \.self) { Color.ink.opacity(0.3).frame(width: $0, height: Space.nudge).padding(.horizontal, Space.s2) }
                    Spacer(minLength: 0)
                }
                .frame(width: 100)
                Image(uiImage: PaperRenderer.sample(.lined, color: .white, width: 96))
                    .resizable()
                    .frame(width: Space.steps(12))
            }
            .frame(height: Space.steps(14))
            .background(Color.white)
            .border(Color(UIColor.pageEdge))
        }
        .accessibilityIdentifier("library.firstImport")
    }

    private func door(_ title: String, _ text: String, badge: String, action: @escaping () -> Void,
                      @ViewBuilder picture: () -> some View) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s6) {
                picture()
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: badge)
                            .font(.iconRow)
                            // Quiet: the one dark key on this screen is the one that makes a notebook.
                            .foregroundStyle(Color.text2)
                            .frame(width: Space.s10, height: Space.s10)
                            .background(Color(.systemBackground), in: Circle())
                            .overlay { Circle().strokeBorder(Color.outline) }
                            .offset(x: -Space.s2, y: Space.s2)
                    }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text(title).font(.app(.heading, .medium)).foregroundStyle(Color.text)
                    Text(text).font(.app(.label)).lineSpacing(3).foregroundStyle(Color.text3).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(Space.s6)
            .frame(maxWidth: .infinity, minHeight: 184)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.key))
            .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color.edge) }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

/// The system's camera for paper pages: it finds the page's edges, straightens it, and hands
/// over a picture of each page.
private struct DocumentScanner: UIViewControllerRepresentable {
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
