import SwiftUI
import UniformTypeIdentifiers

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
    @AppStorage(Library.layoutKey) private var layout = Library.Layout.grid
    /// The notebook opened last, by its id.
    @AppStorage(Library.lastKey) private var lastOpened = ""
    @State private var renaming = Renaming()
    @State private var naming = SubjectNaming()
    @State private var creating = false
    @State private var settingsOpen = false
    @State private var pickingFile = false
    @State private var picked: PickedPDF?
    @State private var scanning = false
    @State private var export: ExportRequest?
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
                            Color.scrim.ignoresSafeArea().onTapGesture { sideBarOpen = false }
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
            .sheet(item: $export) { ExportSheet(request: $0).presented(with: store, thumbnails) }
            .sheet(isPresented: $settingsOpen) {
                SettingsSheet(tools: ToolState(defaults: Launch.toolDefaults)).presented(with: store, thumbnails)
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
        .onChange(of: path) {
            welcome = nil
            if let open = path.first { lastOpened = open.uuidString }
        }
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
        LibrarySideBar(rows: Library.sidebar(store.notebooks, subjects: store.subjects), shelf: shelf, inTrash: inTrash, naming: $naming,
                       show: { show($0) }, showTrash: { show(trash: true) }) {
            settingsOpen = true
            sideBarOpen = false
        }
    }

    private func show(_ shelf: Library.Shelf = .all, trash: Bool = false) {
        (chosenShelf, inTrash) = (shelf, trash)
        chosen = nil
        sideBarOpen = false
    }

    // MARK: Subjects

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

    /// A notebook that was just made: under the subject on screen, and open.
    private func land(_ notebook: UUID) {
        if let subject = Library.landing(on: shelf) { store.setSubject(subject, notebooks: [notebook]) }
        path = [notebook]
    }

    // MARK: The notebooks, or the trash

    private func pane(wide: Bool, width: CGFloat) -> some View {
        // Found and put in order once for each drawing of the screen, however many notebooks there are.
        let shown = notebooks
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s2) {
                if !wide { sideBarKey }
                Text(title)
                    .font(.appTitle(.title))
                    .foregroundStyle(Color.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: Space.s3)
                keys(shown, wordless: width < LibraryGrid.wordless)
            }
            .frame(minHeight: Size.control)
            .padding(.horizontal, Space.s9)
            .padding(.top, Space.s7)
            .padding(.bottom, inTrash ? Space.s4 : Space.s6)

            if inTrash {
                TrashView()
            } else if store.liveNotebooks.isEmpty {
                EmptyLibrary(create: createAtOnce) { pickingFile = true }
            } else if shown.isEmpty {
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
                ScrollView {
                    if let last {
                        LastNotebookRow(notebook: last) { path = [last.id] }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Space.s9)
                            .padding(.bottom, Space.s6)
                    }
                    items(shown, width: width - 2 * Space.s9)
                        .padding(.horizontal, Space.s9)
                        // The last row clears the bar of what can be done to the chosen ones.
                        .padding(.bottom, chosen == nil ? Space.s9 : Space.steps(30))
                }
                .overlay(alignment: .bottom) {
                    if chosen != nil { actions(shown).padding(.horizontal, Space.s4).padding(.bottom, Space.s6) }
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

    /// In a narrow window: opens the side bar over the notebooks, also for notebooks that are
    /// dragged to it on their way to a subject.
    private var sideBarKey: some View {
        Button { sideBarOpen = true } label: {
            Label("הצגת הסרגל", systemImage: "sidebar.leading")
                .labelStyle(.iconOnly)
                .font(.iconBar)
                .foregroundStyle(Color.text2)
                .modifier(TapTarget())
        }
        .onDrop(of: [NotebookDrag.type], isTargeted: Binding(get: { false }, set: { if $0 { sideBarOpen = true } })) { _ in false }
        .padding(.leading, -Space.s2)
        .accessibilityIdentifier("library.sideBar")
    }

    /// The notebooks, as pictures or as lines.
    @ViewBuilder private func items(_ shown: [Notebook], width: CGFloat) -> some View {
        let order = shown.map(\.id)
        switch layout {
        case .grid:
            let grid = LibraryGrid(width: width)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(LibraryGrid.card), spacing: grid.gap, alignment: .top), count: grid.columns),
                      alignment: .leading, spacing: Space.s6) {
                ForEach(shown) { notebook in
                    item(notebook, order: order) { NotebookCard(notebook: notebook, chosen: $0) }
                }
            }
        case .list:
            LazyVStack(spacing: 0) {
                ForEach(shown) { notebook in
                    item(notebook, order: order) {
                        NotebookLine(notebook: notebook, subject: Library.subject(of: notebook, in: store.subjects), chosen: $0, width: width)
                    }
                    Color.hair.frame(height: Size.hair)
                }
            }
        }
    }

    /// The notebook to go on with, over all of them: not over one subject, a search or a choice.
    private var last: Notebook? {
        shelf == .all && query.isEmpty && chosen == nil ? Library.last(store.notebooks, opened: UUID(uuidString: lastOpened)) : nil
    }

    private var title: String {
        if inTrash { return "סל מחזור" }
        if let chosen { return Words.chosenNotebooks(chosen.count) }
        return Library.sidebar(store.notebooks, subjects: store.subjects).first { $0.shelf == shelf }?.title ?? Library.everything
    }

    @ViewBuilder private func keys(_ shown: [Notebook], wordless: Bool) -> some View {
        if inTrash {
            if !store.trashItems.isEmpty {
                HoldToDelete(name: "ריקון הסל", rest: .danger, hintBelow: true) { store.emptyTrash() } label: { Text("ריקון הסל") }
                    .accessibilityIdentifier("trash.empty")
            }
        } else if let chosen {
            Button { self.chosen = chosen.isEmpty ? Set(shown.map(\.id)) : [] } label: {
                Text(chosen.isEmpty ? "בחירת הכול" : "ביטול הבחירה").lineLimit(1).modifier(LinkLook())
            }
            .accessibilityIdentifier("library.chooseAll")
            Button("סיום") { self.chosen = nil }
                .buttonStyle(KeyStyle(filled: true))
                .accessibilityIdentifier("library.done")
        } else {
            if !shown.isEmpty {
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

    /// What can be done to the chosen notebooks, over the notebooks as in the page manager. The
    /// keys lose their words where there is no room for them.
    private func actions(_ shown: [Notebook]) -> some View {
        let notebooks = shown.filter { chosen?.contains($0.id) ?? false }
        return ViewThatFits(in: .horizontal) {
            actions(on: notebooks, wordless: false)
            actions(on: notebooks, wordless: true)
        }
        .disabled(notebooks.isEmpty)
    }

    private func actions(on notebooks: [Notebook], wordless: Bool) -> some View {
        let ids = notebooks.map(\.id)
        let pin = Library.pinAction(for: notebooks)
        func label(_ action: Library.CardAction, tint: Color = .text) -> some View {
            ActionLabel(title: action.title, icon: action.icon, tint: tint, wordless: wordless)
        }
        return HStack(spacing: Space.s1) {
            Menu { MoveMenu(store: store, ids: ids, naming: $naming) { chosen = nil } } label: { label(.move) }
                .accessibilityIdentifier("library.moveChosen")
            Button {
                // Stops at the first that cannot be copied; the store says why.
                for id in ids { guard store.duplicateNotebook(id) != nil else { break } }
                chosen = nil
            } label: { label(.duplicate) }
                .accessibilityIdentifier("library.duplicateChosen")
            Button {
                for id in ids { store.setPinned(pin == .pin, notebook: id) }
                chosen = nil
            } label: { label(pin) }
                .accessibilityIdentifier("library.pinChosen")
            // The choice stays: what went out may go somewhere else as well.
            Button { export = ExportRequest(notebooks: ids) } label: { label(.export) }
                .accessibilityIdentifier("library.exportChosen")
            Button {
                store.trashNotebooks(ids)
                chosen = nil
            } label: { label(.trash, tint: .caution) }
                .accessibilityIdentifier("library.trashChosen")
        }
        .buttonStyle(PressStyle())
        .modifier(ActionBar())
    }

    /// A notebook in the library, drawn as `look` draws it: a tap opens it or chooses it, a long
    /// press offers what can be done, and it can be dragged to a subject.
    private func item(_ notebook: Notebook, order: [UUID], look: (_ chosen: Bool?) -> some View) -> some View {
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
            look(chosen == nil ? nil : isChosen)
        }
        .buttonStyle(PressStyle())
        .onDrag {
            NotebookDrag.provider(Library.dragged(notebook.id, chosen: chosen, order: order))
        } preview: {
            DragPicture(image: notebook.livePages.first.flatMap { thumbnails.shown(notebook: notebook.id, page: $0.id, width: PageThumbnail.width) },
                        count: Library.dragged(notebook.id, chosen: chosen, order: order).count)
        }
        .contextMenu {
            ForEach(Library.cardMenu(for: notebook), id: \.self) { action in
                switch action {
                case .move:
                    Menu {
                        MoveMenu(store: store, ids: [notebook.id], naming: $naming)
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
        case .export: export = ExportRequest(notebooks: [notebook.id])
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
            Button { layout = layout.other } label: {
                Image(systemName: layout.other.icon).font(.iconRow).foregroundStyle(Color.text2).modifier(TapTarget())
            }
            .accessibilityLabel(layout.other.title)
            .accessibilityIdentifier("library.layout")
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
