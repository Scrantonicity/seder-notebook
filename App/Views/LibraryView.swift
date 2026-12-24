import SwiftUI
import UniformTypeIdentifiers

/// The library: every notebook with its first page as its face, the trash, and whether
/// something failed to save. A notebook opens over all of it.
struct LibraryView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(CopyDesk.self) private var copies: CopyDesk?
    @Environment(LessonDesk.self) private var lessons: LessonDesk?
    @Environment(SoundDesk.self) private var sound: SoundDesk?
    @Environment(Doorway.self) private var doorway: Doorway?
    /// What a window that was asked for opens on; nil in the first one.
    var start: WindowStart?
    /// The notebooks open in this window: one, or two beside each other, and their tabs.
    @State private var open = OpenNotebooks()
    /// The same, as the system keeps it with the window, to put back when the app starts again.
    @SceneStorage("open") private var kept: Data?
    @Environment(\.scenePhase) private var phase
    @Environment(\.supportsMultipleWindows) private var supportsWindows
    @Environment(\.openWindow) private var openWindow
    /// The shelf the student chose in the side bar. What is shown is `shelf`.
    @State private var chosenShelf = Library.Shelf.all
    @State private var inTrash = false
    /// In a window too narrow to keep the side bar open, whether it is drawn over the notebooks.
    @State private var sideBarOpen = false
    /// The notebooks chosen while choosing; nil when not choosing.
    @State private var chosen: Set<UUID>?
    /// What is typed in the field over the notebooks.
    @State private var query = ""
    /// The notebooks that have those words on their pages.
    @State private var found: Set<UUID> = []
    @AppStorage(Library.sortKey) private var sort = Library.Sort.recent
    @AppStorage(Library.layoutKey) private var layout = Library.Layout.grid
    /// Those opened last, by their ids (`Library.opening`).
    @AppStorage(Library.openedKey) private var openedLast = ""
    /// The notebook whose details are on screen.
    @State private var detailed: Notebook?
    @State private var renaming = Renaming()
    @State private var naming = SubjectNaming()
    @State private var creating = false
    /// The notebook a cover is chosen for.
    @State private var covering: Notebook?
    /// The templates are open, to start a notebook from one.
    @State private var fromTemplate = false
    @State private var newDiary = false
    @State private var settingsOpen = false
    @State private var storageOpen = false
    @State private var lessonsOpen = false
    @State private var pickingFile = false
    @State private var picked: PickedFiles?
    /// Files another app handed over, on their way to the import sheet.
    @State private var arrived: [URL] = []
    @State private var arriving: Task<Void, Never>?
    /// The notebook that was open when files came in, to go back to if they are not wanted.
    @State private var left: UUID?
    /// Whether files are being held over the notebooks.
    @State private var landing = false
    @State private var scanning = false
    /// The cards as places that a notebook opens from.
    @Namespace private var cards
    /// The notebook that was open last: it goes back into its card.
    @State private var entered = UUID()
    /// Read once. A change while a notebook is open would build its pages again.
    @State private var grows = !Motion.isStill
    @State private var export: ExportRequest?
    /// The subject whose name and look are being changed.
    @State private var editing: Subject?
    /// The subject on screen among those in another one that the student asked to delete.
    @State private var deleting: UUID?
    /// What waits for the password of something that is locked.
    @State private var asking: UnlockAsk?
    /// What will be locked once there is a password.
    @State private var locking: LockTarget?
    @State private var sweep = LibrarySweep()
    /// The notebook to try things out in, while the card that offers it at the first launch is up.
    @State private var welcome: UUID?

    /// The shelf on screen: the chosen one while the side bar still lists it, else everything.
    private var shelf: Library.Shelf {
        Library.standing(chosenShelf, notebooks: store.notebooks, subjects: store.subjects, opened: opened)
    }

    private var opened: [UUID] { Library.notebooks(inDrag: openedLast) }

    private var notebooks: [Notebook] {
        Library.shown(store.notebooks, on: shelf, subjects: store.subjects, query: query, content: found, sort: sort, opened: opened)
    }

    /// The notebook in use, if one is open. Setting it opens that one in the side in use, and
    /// setting it to nothing goes back to the library.
    private var path: [UUID] {
        get { open.here.map { [$0.notebook] } ?? [] }
        nonmutating set { if let id = newValue.first { open.open(id) } else { open.leave() } }
    }

    /// The one screen over the library: all the open notebooks are in it.
    private struct Notebooks: Hashable {}

    /// The notebooks as the search sees them.
    private var searched: [FindNotebook] {
        store.liveNotebooks.filter { !store.isLocked($0) }.map { FindNotebook($0, in: store.folder($0.id)) }
    }

    var body: some View {
        NavigationStack(path: Binding(get: { open.sides.isEmpty ? [] : [Notebooks()] }, set: { if $0.isEmpty { open.leave() } })) {
            GeometryReader { window in
                // The side bar stays open where it leaves room for three notebooks in a row.
                let wide = window.size.width >= 800
                HStack(spacing: 0) {
                    if wide {
                        sideBar.frame(width: LibraryGrid.sideBar)
                    }
                    pane(wide: wide, width: window.size.width - (wide ? LibraryGrid.sideBar : 0))
                }
                .overlay(alignment: .leading) {
                    ZStack(alignment: .leading) {
                        if !wide && sideBarOpen {
                            Color.scrim.ignoresSafeArea().onTapGesture { sideBarOpen = false }.transition(.opacity)
                            sideBar.frame(width: LibraryGrid.sideBar)
                                .onSubmit { sideBarOpen = false } // what was found is under it
                                .transition(Motion.isStill ? .opacity : .move(edge: .leading))
                        }
                    }
                    .animation(Motion.calm, value: sideBarOpen)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Notebooks.self) { _ in
                SplitNotebooks(open: $open, finding: query, newNotebook: createAtOnce)
                    .opened(from: path.first ?? entered, in: cards, grows: grows)
            }
            // The words are looked for in the pages too: typed text, and the text of PDFs.
            .task(id: query) {
                guard !query.isEmpty else { return found = [] }
                let notebooks = await Finder.shared.notebooks(with: query, in: searched)
                if !Task.isCancelled { found = notebooks }
            }
            // What was brought in is read while nobody waits for it, so that the first search is quick.
            .task(id: searched, priority: .utility) {
                for notebook in searched where !Task.isCancelled { await Finder.shared.prepare(notebook) }
                // What was written by hand too, last: it takes the longest, and not on a battery that is saved.
                for notebook in searched {
                    while !Task.isCancelled, await Finder.shared.readInk(in: notebook, may: { open.sides.isEmpty && !ProcessInfo.processInfo.isLowPowerModeEnabled }) {}
                }
            }
            .fileImporter(isPresented: $pickingFile, allowedContentTypes: PickedFile.types, allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { Task { show(await PickedFiles.open(urls, ours: false)) } }
            }
            .sheet(item: $picked, onDismiss: goBack) { files in
                ImportSheet(picked: files, target: Launch.sample == "import-into" ? .existing : .one,
                            partly: Launch.sample == "import-some") { land($0, open: $1) }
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
                NewNotebookSheet(title: freeTitle, style: firstPage) { land($0) }
                    .presented(with: store, thumbnails)
            }
            .sheet(item: $covering) { notebook in
                let cover = store.cover(of: notebook.id)
                CoverPicker(design: Cover(name: cover?.form), tint: cover?.tint) { store.setCover($0, in: notebook.id) }
                    .presented(with: store, thumbnails)
            }
            .sheet(isPresented: $fromTemplate) {
                TemplatePicker(adding: "צור", style: firstPage) { land(store.create(title: freeTitle, style: $0).id) }
                    .presented(with: store, thumbnails)
            }
            .sheet(isPresented: $newDiary) { DiarySheet { land($0) }.presented(with: store, thumbnails) }
            .sheet(item: $export) { ExportSheet(request: $0, changing: Launch.sample == "export").presented(with: store, thumbnails) }
            .sheet(isPresented: $settingsOpen) {
                SettingsSheet(tools: ToolState.held(defaults: Launch.toolDefaults)) { show(trash: true) }.presented(with: store, thumbnails)
            }
            .sheet(isPresented: $storageOpen) {
                VStack(spacing: 0) {
                    SheetBar(title: "מקום באייפד") {
                        RoundKey("סגירה", "xmark", raised: true) { storageOpen = false }
                    } trailing: { EmptyView() }
                    StorageScreen()
                }
                .background(Color.ground)
                .presented(with: store, thumbnails)
            }
            .sheet(isPresented: $lessonsOpen) {
                if let lessons {
                    VStack(spacing: 0) {
                        SheetBar(title: "שיעורי היום") {
                            RoundKey("סגירה", "xmark", raised: true) { lessonsOpen = false }
                        } trailing: { EmptyView() }
                        LessonSettings(desk: lessons)
                    }
                    .background(Color.ground)
                    .presented(with: store, thumbnails)
                }
            }
            .sheet(item: $detailed) { notebook in
                NotebookDetails(notebookID: notebook.id) { detailed = nil } export: {
                    detailed = nil
                    export = ExportRequest(notebooks: [notebook.id])
                }
                .presented(with: store, thumbnails)
            }
            .modifier(RenameAlert(renaming: $renaming))
            .modifier(AsksToUnlock(asked: $asking))
            .sheet(item: $locking) { lock in
                PasswordSheet { putLock(on: lock) }.presented(with: store, thumbnails)
            }
            .sheet(item: $editing) { subject in
                SubjectSheet(subject: subject, more: Launch.sample == "subject-sheet") { changed in
                    store.renameSubject(subject.id, to: changed.name)
                    store.setSubjectColour(changed.colour, shade: changed.shade, emoji: changed.emoji, subject: subject.id)
                }
                .presented(with: store, thumbnails)
            }
            .sheet(isPresented: $naming.open) {
                SubjectSheet(newAfter: store.subjects) { saveSubject($0) }.presented(with: store, thumbnails)
            }
            .alert("משהו השתבש", isPresented: Binding(get: { store.lastError != nil },
                                                    set: { if !$0 { store.lastError = nil } })) {
                Button("הבנתי", role: .cancel) {}
            } message: {
                Text(store.lastError ?? "")
            }
        }
        // A notebook has a line of its own, over its bar of tools.
        .overlay(alignment: .bottom) { if path.isEmpty { UndoToast().padding(.bottom, Space.s6) } }
        .animation(Motion.calm, value: store.lastTrashed)
        .onOpenURL { arrive($0) }
        .focusedSceneValue(\.libraryKeys, isCovered ? nil : KeyAnswer(notebook: nil) { key in
            switch key {
            case .newNotebook: createAtOnce()
            case .choosePage: creating = true
            case .settings: settingsOpen = true
            case .sort(let order): sort = order
            default: break
            }
        })
        .onContinueUserActivity(Doorway.open) { doorway?.asked = Doorway.notebook(in: $0) }
        // Shortcuts or Siri asked for a notebook, maybe before this screen was up.
        .onChange(of: DoorwayAsk(notebook: doorway?.asked, inFront: phase == .active), initial: true) {
            // Of several windows, the one in front answers.
            guard phase == .active, let asked = doorway?.asked else { return }
            doorway?.asked = nil
            guard store.liveNotebooks.contains(where: { $0.id == asked }), path != [asked] else { return }
            unlocked([asked]) { path = [asked] }
        }
        // Files that came while a page was being scanned wait for the scan.
        .onChange(of: scanning) { if !scanning, !arrived.isEmpty { showArrived() } }
        // The card is for the library: opening any notebook is an answer to it.
        .onChange(of: path) {
            welcome = nil
            if let open = path.first {
                entered = open
                openedLast = Library.dragText(Library.opening(open, after: opened))
            } else {
                Task { await copies?.run() }
            }
        }
        .onChange(of: open) { kept = open.kept }
        .task {
            putBack()
            if Launch.isOrdinary, start == nil { welcome = SampleNotebook.firstLaunch(store) }
            Launch.importForTest(into: store)
            // The screenshot script: sample notebooks, and the screen it named. A screen that is
            // not one of the library's is in the lecture notebook.
            guard let screen = Launch.sample else { return }
            if screen == "start" {
                // The notebook the first launch made, on its first page.
                path = Array(store.liveNotebooks.filter(\.isSample).map(\.id).prefix(1))
                return
            }
            if screen == "none" { return } // a library that nothing was made in
            guard let lecture = Launch.seedSample(store) else { return }
            try? store.locks.remove() // what the picture of the lock left
            switch screen {
            case "library", "board-library", "copying": break
            case "list": _ = Launch.seedSubjects(store)
            case "many": Launch.seedMany(store)
            case "subjects":
                // One subject chosen: its notebooks, and the side bar with every subject.
                if let subject = Launch.seedSubjects(store) { chosenShelf = .subject(subject) }
            case "search":
                // A search in progress, among notebooks of which one is pinned.
                _ = Launch.seedSubjects(store)
                query = "הרצאה"
            case "search-subject":
                // By the name of the subject, which is in no name of a notebook.
                _ = Launch.seedSubjects(store)
                query = "סטטיסטיקה"
            case "chosen":
                // Two notebooks chosen, with what can be done to them.
                _ = Launch.seedSubjects(store)
                chosen = Set(notebooks.prefix(2).map(\.id))
            case "trash": inTrash = true
            case "new":
                try? await Task.sleep(for: .seconds(1)) // a sheet asked for before the window is up is not shown
                creating = true
            case "locked":
                Launch.seedLock(store, on: lecture)
                path = [lecture]
            case "lessons", "low-room": _ = Launch.seedSubjects(store)
            case "inner": if let subject = Launch.seedInnerSubjects(store) { chosenShelf = .subject(subject) }
            case "new-subject":
                _ = Launch.seedSubjects(store)
                try? await Task.sleep(for: .seconds(1)) // a sheet asked for before the window is up is not shown
                naming = SubjectNaming(open: true)
            case "subject-sheet":
                _ = Launch.seedInnerSubjects(store)
                try? await Task.sleep(for: .seconds(1))
                editing = store.subjects.first { $0.parent != nil }
            case "storage":
                try? await Task.sleep(for: .seconds(1))
                storageOpen = true
            case "details":
                _ = Launch.seedSubjects(store)
                try? await Task.sleep(for: .seconds(1))
                detailed = store.notebook(lecture)
            case "lesson-new", "lessons-link":
                try? await Task.sleep(for: .seconds(1))
                lessonsOpen = true
            case "settings", "order", "copies", "lessons-settings", "settings-writing":
                try? await Task.sleep(for: .seconds(1))
                settingsOpen = true
            case "import", "import-several", "import-locked", "import-some", "import-into", "import-files":
                // As after choosing a deck of slides, or more, in the files.
                try? await Task.sleep(for: .seconds(1))
                picked = await PickedFiles.open(Launch.files(for: screen), ours: false)
            case "export":
                try? await Task.sleep(for: .seconds(1))
                export = ExportRequest(notebooks: [lecture])
            case "bookmarks":
                Launch.seedBookmarks(store, in: lecture)
                path = [lecture]
            case "templates", "cover", "diary":
                try? await Task.sleep(for: .seconds(1))
                (fromTemplate, newDiary, covering) = (screen == "templates", screen == "diary", screen == "cover" ? store.notebook(lecture) : nil)
            case "covers": Launch.seedCovers(store)
            case "forms": path = [Launch.seedForms(store)]
            case _ where Launch.diaryPage(screen) != nil: path = [Launch.seedDiary(store)]
            case "find", "find-none", "find-kinds", "find-heard", "contents", "one-page": path = [Launch.seedDeck(store) ?? lecture]
            default: if let made = Launch.openNotebooks(screen, store, lecture: lecture) { open = made } else { path = [lecture] }
            }
        }
    }

    /// A window that comes back shows what it showed, and a new one what it was asked for. Not
    /// for a picture of a screen, which starts from the same place each time.
    private func putBack() {
        guard Launch.sample == nil, open.sides.isEmpty else { return }
        if let kept, Launch.isOrdinary || Launch.putsWindowsBack {
            var was = OpenNotebooks(kept: kept)
            was.keep(only: Set(store.liveNotebooks.map(\.id)))
            open = was
        } else if let notebook = start?.notebook, store.liveNotebooks.contains(where: { $0.id == notebook }) {
            open.open(notebook, at: start?.page)
        }
    }

    private struct DoorwayAsk: Equatable {
        let notebook: UUID?
        let inFront: Bool
    }

    /// Something stands over the library, and the keys are its own.
    private var isCovered: Bool {
        !path.isEmpty || creating || fromTemplate || newDiary || covering != nil || settingsOpen || storageOpen || pickingFile || scanning || naming.open
            || picked != nil || export != nil || renaming.notebook != nil || asking != nil || locking != nil || editing != nil || detailed != nil
    }

    // MARK: Locks

    /// Does `act`, after the password when any of these is locked and was not opened.
    private func unlocked(_ notebooks: [UUID], subjects: [UUID] = [], _ act: @escaping () -> Void) {
        let locks = store.closed(notebooks: notebooks, subjects: subjects)
        guard !locks.isEmpty else { return act() }
        asking = UnlockAsk(title: subjects.isEmpty ? "המחברת נעולה" : "הנושא נעול", locks: locks, then: act)
    }

    /// Locks it, or first asks for a password when there is none yet.
    private func lock(_ target: LockTarget) {
        if store.locks.hasPassword { putLock(on: target) } else { locking = target }
    }

    private func putLock(on target: LockTarget) {
        do {
            switch target {
            case .notebook(let id): try store.locks.lock(notebooks: [id])
            case .subject(let id): try store.locks.lock(subjects: [id])
            }
        } catch { store.lastError = "הנעילה לא נשמרה: \(error.localizedDescription)" }
    }

    private func removeLock(_ id: UUID) {
        do { try store.locks.unlock(id) } catch { store.lastError = "השינוי לא נשמר: \(error.localizedDescription)" }
    }

    // MARK: The side bar

    private var sideBar: some View {
        LibrarySideBar(rows: Library.sidebar(store.notebooks, subjects: store.subjects), quick: Library.quickRows(store.notebooks, opened: opened),
                       shelf: shelf, inTrash: inTrash, query: $query, naming: $naming, acts: subjectActs,
                       show: { open($0) }) {
            settingsOpen = true
            sideBarOpen = false
        }
    }

    private var subjectActs: SubjectActs {
        SubjectActs(edit: { subject in
            sideBarOpen = false
            unlocked([], subjects: [subject.id]) { editing = subject }
        }, add: { naming = SubjectNaming(open: true, parent: $0) }, unlocked: { unlocked($0, subjects: $1, $2) }, lock: { lock($0) }, removeLock: { removeLock($0) })
    }

    /// A shelf the student chose. That of a locked subject opens with the password.
    private func open(_ shelf: Library.Shelf) {
        if let subject = Library.landing(on: shelf) { unlocked([], subjects: [subject]) { show(shelf) } } else { show(shelf) }
    }

    private func show(_ shelf: Library.Shelf = .all, trash: Bool = false) {
        (chosenShelf, inTrash) = (shelf, trash)
        chosen = nil
        sideBarOpen = false
    }

    // MARK: Subjects

    /// A new subject. Notebooks that were on their way to it go under it.
    private func saveSubject(_ new: Subject) {
        let made = store.createSubject(name: new.name, colour: new.colour, in: naming.parent)
        if new.shade != nil { store.setSubjectColour(new.colour, shade: new.shade, emoji: nil, subject: made.id) }
        let moving = naming.moving
        guard !moving.isEmpty else { return }
        unlocked(moving) {
            store.setSubject(made.id, notebooks: moving)
            chosen = nil
        }
    }

    /// Notebooks that were just made: under the subject on screen, and with one of them open.
    /// When there is none to open, they are what the library shows.
    private func land(_ made: [UUID], open: UUID?) {
        if let subject = Library.landing(on: shelf), !made.isEmpty { store.setSubject(subject, notebooks: made) }
        left = nil
        if let open {
            path = [open]
        } else {
            (query, inTrash, chosen) = ("", false, nil)
        }
    }

    private func land(_ made: UUID) { land([made], open: made) }

    // MARK: Files that come in

    /// Shows what can be done with the files, or says that none of them can be read.
    private func show(_ files: PickedFiles) {
        if files.hasNotebooks {
            left = nil // the notebook that came is the one that opens
            Task {
                let made = await files.bring(into: store)
                if !made.isEmpty { land(made.map(\.id), open: files.files.isEmpty && made.count == 1 ? made[0].id : nil) }
                for one in made { store.goInside(one.folders, notebook: one.id) }
            }
        }
        if files.files.isEmpty {
            if files.unread > 0 { store.lastError = files.refusal ?? (files.unread == 1 ? "הקובץ לא נפתח. אפשר לייבא PDF, תמונה או קובץ Word, PowerPoint ו-Excel." : "הקבצים לא נפתחו. אפשר לייבא PDF, תמונות וקובצי Word, PowerPoint ו-Excel.") }
        } else {
            picked = files
        }
    }

    /// A file from another app. It comes as a copy made for this one, and several come one by one.
    private func arrive(_ url: URL) {
        guard !SoundImport.reads(url) else { return } // `RecordingArrival` asks where it goes
        arrived.append(url)
        if !scanning { showArrived() }
    }

    private func showArrived() {
        // The open notebook is closed as its own key closes it, which writes its ink to disk.
        if let open = path.first { (left, path) = (open, []) }
        (creating, fromTemplate, settingsOpen, pickingFile, export, picked) = (false, false, false, false, nil, nil)
        (newDiary, covering) = (false, nil)
        arriving?.cancel()
        arriving = Task {
            // For the files still to come, and for what was open to be gone.
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            let files = await PickedFiles.open(arrived, ours: true, from: left)
            // Another came meanwhile: they are opened again with it.
            guard !Task.isCancelled else { return }
            (arrived, arriving) = ([], nil)
            show(files)
            goBack()
        }
    }

    /// Back to the notebook that was open, when the files that came did not lead to another.
    private func goBack() {
        if picked == nil, arriving == nil, let left {
            if path.isEmpty, store.liveNotebooks.contains(where: { $0.id == left }) { open.back(to: left) }
            self.left = nil
        }
    }

    // MARK: The notebooks, or the trash

    /// On both sides of everything in the pane.
    static let margin = Space.s6

    private func pane(wide: Bool, width: CGFloat) -> some View {
        // Found and put in order once for each drawing of the screen, however many notebooks there are.
        let shown = notebooks
        return VStack(alignment: .leading, spacing: 0) {
            // Level with the first row of the side bar.
            HStack(spacing: Space.s2) {
                if !wide { sideBarKey }
                Spacer(minLength: Space.s3)
                keys(shown)
            }
            .frame(minHeight: Size.control)
            .padding(.horizontal, Self.margin)
            .padding(.top, Space.s1)
            HStack(spacing: 0) {
                if !inTrash, chosen == nil, let outer { wayOut(to: outer).padding(.leading, -Space.s3) }
                Text(title)
                    .font(.appTitle(.title))
                    .foregroundStyle(Color.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
            }
            .frame(minHeight: Size.control)
            .padding(.horizontal, Self.margin)
            .padding(.top, Space.s4)
            .padding(.bottom, inTrash ? Space.s2 : Space.s4)

            // The field is in the side bar. Where that is closed, what is looked for stays in sight.
            if !wide, !inTrash, !sideBarOpen, !query.isEmpty {
                SearchField(query: $query).padding(.horizontal, Self.margin).padding(.bottom, Space.s4)
            }
            if !inTrash, !isChoosing { LowRoomLine { storageOpen = true } }
            if inTrash {
                TrashView()
            } else if store.liveNotebooks.isEmpty {
                lessonsRow
                EmptyLibrary(create: createAtOnce)
            } else if shown.isEmpty {
                innerSubjects
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text(Words.nothingHere(on: shelf, query: query))
                        .font(.app(.heading))
                        .foregroundStyle(Color.text2)
                        .accessibilityIdentifier("library.nothingHere")
                    if !query.isEmpty { Text(Words.handwritingFound).font(.app(.note)).foregroundStyle(Color.text2) }
                    // The way on: the same words in all the notebooks, or all the notebooks again.
                    if !query.isEmpty {
                        Button { if shelf == .all { query = "" } else { show(.all) } } label: {
                            Text(shelf == .all ? "כל המחברות" : "חיפוש בכל המחברות").modifier(LinkLook())
                        }
                        .accessibilityIdentifier("library.searchAll")
                    }
                }
                .padding(.horizontal, Self.margin)
                .frame(maxHeight: .infinity, alignment: .top)
            } else {
                items(shown, width: width - 2 * Self.margin)
                // A new notebook grows into its place and the others make room. What the keyboard
                // finds is there at once.
                .animation(query.isEmpty ? Motion.move : nil, value: shown.map(\.id))
                // The last row clears the bar of what can be done to the chosen ones.
                .contentMargins(.bottom, chosen == nil ? Space.s9 : Space.steps(30), for: .scrollContent)
                // Another shelf is another list: its cards are there, and do not travel from this one.
                .id(shelf)
                .overlay(alignment: .bottom) {
                    ZStack {
                        if chosen != nil {
                            actions(shown)
                                .padding(.horizontal, Space.s4)
                                .padding(.bottom, Space.s6)
                                .transition(Motion.isStill ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .animation(Motion.move, value: chosen == nil)
                }
            }
            if !wide {
                SaveLine()
                    .padding(.horizontal, Self.margin)
                    .padding(.top, Space.s4)
                    .padding(.bottom, Space.s6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.systemBackground))
        .overlay {
            if landing { Color.landing.overlay { Rectangle().strokeBorder(Color.text2, lineWidth: Size.ring) }.allowsHitTesting(false) }
        }
        .onDrop(of: PickedFile.types, isTargeted: $landing) { providers in
            Task {
                let urls = await PickedFiles.dropped(providers)
                if !urls.isEmpty { show(await PickedFiles.open(urls, ours: true)) }
            }
            return true
        }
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

    /// Notebooks are being chosen, and what else stands over them is put away.
    private var isChoosing: Bool { chosen != nil && !sweep.isOn }

    /// Today's lessons, over all the notebooks.
    @ViewBuilder private var lessonsRow: some View {
        if let lessons, shelf == .all, query.isEmpty, !isChoosing {
            LessonsRow(desk: lessons, style: firstPage, isRecording: sound?.recorder.isOn ?? true) { path = [$0] } record: { record(in: $0) }
        }
    }

    /// The subject that the one on screen is in.
    private var outer: Subject? {
        guard let subject = Library.landing(on: shelf) else { return nil }
        return store.chain(to: subject).dropLast().last
    }

    private func wayOut(to subject: Subject) -> some View {
        Button { open(.subject(subject.id)) } label: {
            Image(systemName: "chevron.backward").font(.iconBar).foregroundStyle(Color.text2).modifier(TapTarget())
        }
        .accessibilityLabel("חזרה אל \(subject.name)")
        .accessibilityIdentifier("library.outerSubject")
    }

    /// The subjects in the one on screen, over its notebooks.
    @ViewBuilder private var innerSubjects: some View {
        if let id = Library.landing(on: shelf), query.isEmpty, !isChoosing {
            let inner = store.subjects.filter { $0.parent == id }
            if !inner.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: LibraryGrid.leastInWide), spacing: Space.s3)], alignment: .leading, spacing: Space.s3) {
                    ForEach(inner) { subject in
                        SubjectTile(subject: subject, acts: subjectActs, deleting: $deleting) { open(.subject(subject.id)) }
                    }
                }
                .padding(.horizontal, Self.margin)
                .padding(.bottom, Space.s6)
            }
        }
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

    /// The notebooks, as pictures or as lines, under what stands over them.
    @ViewBuilder private func items(_ shown: [Notebook], width: CGFloat) -> some View {
        let order = shown.map(\.id)
        switch layout {
        case .grid:
            let grid = LibraryGrid(width: width)
            let here = Library.landing(on: shelf)
            ScrollView {
                lessonsRow
                innerSubjects
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: LibraryGrid.gap, alignment: .top), count: grid.columns),
                          alignment: .leading, spacing: Space.s5) {
                    ForEach(shown) { notebook in
                        let subject = Library.subject(of: notebook, in: store.subjects)
                        item(notebook, order: order) {
                            NotebookCard(notebook: notebook, subject: subject?.id == here ? nil : subject, width: grid.card, chosen: $0)
                        }
                        .transition(Motion.grown)
                    }
                }
                .padding(.horizontal, Self.margin)
            }
        case .list:
            // The system's own list, for the swipe that puts a notebook in the trash.
            List {
                Group {
                    lessonsRow
                    innerSubjects
                }
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                ForEach(shown) { notebook in
                    VStack(spacing: 0) {
                        item(notebook, order: order) {
                            NotebookLine(notebook: notebook, subject: Library.subject(of: notebook, in: store.subjects), chosen: $0, width: width)
                        }
                        Color.hair.frame(height: Size.hair)
                    }
                    // Not a "destructive" key: the row would go before the password of a locked one.
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if chosen == nil {
                            Button { trash(notebook) } label: { Label(Library.CardAction.trash.title, systemImage: Library.CardAction.trash.icon) }
                                .tint(.danger)
                        }
                    }
                }
                .listRowInsets(EdgeInsets(top: 0, leading: Self.margin, bottom: 0, trailing: Self.margin))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 0)
        }
    }

    /// No question first: it goes to the trash, and a line offers the way back.
    private func trash(_ notebook: Notebook) {
        unlocked([notebook.id]) { store.trashNotebook(notebook.id) }
    }

    private var title: String {
        if inTrash { return "סל מחזור" }
        if let chosen { return Words.chosenNotebooks(chosen.count) }
        let rows = Library.sidebar(store.notebooks, subjects: store.subjects) + Library.quickRows(store.notebooks, opened: opened)
        return rows.first { $0.shelf == shelf }?.title ?? Library.everything
    }

    @ViewBuilder private func keys(_ shown: [Notebook]) -> some View {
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
            if let copies { CopyRing(desk: copies) }
            more(shown)
            // A tap makes a notebook and opens it. The choices are under a long press.
            // An empty library has the same key in its middle, and only there.
            if !store.liveNotebooks.isEmpty {
                Menu { otherKinds } label: {
                    HStack(spacing: Space.s1) {
                        Image(systemName: "plus").font(.iconSmall.weight(.semibold))
                        Text("חדשה").font(.app(.label, .medium)).lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, Space.s4)
                    .frame(minHeight: Size.capsule)
                    .background(Color.keyFill, in: Capsule())
                    .frame(minHeight: Size.control)
                    .contentShape(Rectangle())
                } primaryAction: {
                    createAtOnce()
                }
                .menuStyle(.button)
                .buttonStyle(PressStyle(isKey: true))
                .accessibilityLabel("מחברת חדשה")
                .accessibilityHint("נפתחת מיד. לחיצה ארוכה מציעה גם בחירת נייר")
                .accessibilityAction(named: Text(Self.choosingPaper)) { creating = true }
                .accessibilityIdentifier("library.new")
            }
        }
    }

    /// What is done here once in a while: the order and the look of the notebooks, choosing some of
    /// them, and the other ways to begin one.
    private func more(_ shown: [Notebook]) -> some View {
        Menu {
            Section {
                if !shown.isEmpty {
                    Button("בחירת מחברות", systemImage: "checkmark.circle") { chosen = [] }.accessibilityIdentifier("library.choose")
                }
                Menu {
                    Picker("סדר", selection: $sort) {
                        ForEach(Library.Sort.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    Text("סדר")
                    Text(sort.title)
                    Image(systemName: "arrow.up.arrow.down")
                }
                .accessibilityIdentifier("library.sort")
                Button(layout.other.title, systemImage: layout.other.icon) { layout = layout.other }.accessibilityIdentifier("library.layout")
            }
            Section { bringingIn }
            Section {
                if let sound {
                    Button(Self.recording, systemImage: "mic") { recordAtOnce() }
                        .disabled(sound.recorder.isOn)
                        .accessibilityIdentifier("library.record")
                }
                otherKinds
            }
            if lessons != nil {
                Section {
                    Button("שיעורי היום", systemImage: "clock") { lessonsOpen = true }.accessibilityIdentifier("library.lessons")
                }
            }
        } label: {
            GlyphView(glyph: .more)
                .frame(width: Size.control, height: Size.control)
                .background { Circle().fill(Color.box).modifier(Lifted()) }
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(PressStyle(isKey: true))
        .menuOrder(.fixed)
        .accessibilityLabel("עוד")
        .accessibilityIdentifier("library.more")
    }

    /// A notebook that is not the usual one.
    @ViewBuilder private var otherKinds: some View {
        Button(Self.choosingPaper, systemImage: "square.and.pencil") { creating = true }
        Button("מחברת מתבנית", systemImage: "square.grid.2x2") { fromTemplate = true }
        Button("יומן חדש", systemImage: "calendar") { newDiary = true }
        Button(Words.newBoard, systemImage: Words.boardIcon) { land(store.createBoard(title: freeTitle).id) }
    }

    private static let choosingPaper = "מחברת עם בחירת נייר"
    private static let recording = "הקלטה במחברת חדשה"

    /// The ways a file or a printed page becomes a notebook.
    @ViewBuilder private var bringingIn: some View {
        Button { pickingFile = true } label: {
            Text("ייבוא קובץ")
            Text("PDF או תמונה, מהקבצים באייפד")
            Image(systemName: "arrow.down.doc")
        }
        .accessibilityIdentifier("library.import")
        // Where there is a camera to scan with.
        if DocumentScanner.isSupported {
            Button { scanning = true } label: {
                Text("סריקת מסמך")
                Text("דף מודפס הופך לדף במחברת")
                Image(systemName: "doc.viewfinder")
            }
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
            Menu { MoveMenu(store: store, ids: ids, naming: $naming, unlocked: { unlocked($0, $1) }) { chosen = nil } } label: { label(.move) }
                .accessibilityIdentifier("library.moveChosen")
            Button {
                // Stops at the first that cannot be copied; the store says why.
                unlocked(ids) {
                    for id in ids { guard store.duplicateNotebook(id) != nil else { break } }
                    chosen = nil
                }
            } label: { label(.duplicate) }
                .accessibilityIdentifier("library.duplicateChosen")
            Button {
                for id in ids { store.setPinned(pin == .pin, notebook: id) }
                chosen = nil
            } label: { label(pin) }
                .accessibilityIdentifier("library.pinChosen")
            // The choice stays: what went out may go somewhere else as well.
            Button { unlocked(ids) { export = ExportRequest(notebooks: ids) } } label: { label(.export) }
                .accessibilityIdentifier("library.exportChosen")
            Button {
                unlocked(ids) {
                    store.trashNotebooks(ids)
                    chosen = nil
                }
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
            if sweep.isOn {
                return // two fingers that were drawn over it, and no tap
            } else if chosen == nil {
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
        .background { LibrarySweep.Mark(notebook: notebook.id, order: order, sweep: sweep, chosen: $chosen) }
        // Under the menu and the drag, so that the card alone grows into the screen.
        .opens(notebook.id, in: cards)
        .contentShape([.dragPreview, .contextMenuPreview],
                      RoundedRectangle(cornerRadius: layout == .grid ? Radius.surface : Radius.row, style: .continuous))
        // The menu inside and the drag around it, as on every row that has both: the other way
        // round, the menu keeps the press to itself and nothing can be dragged.
        .contextMenu {
            if supportsWindows {
                Button("פתיחה בחלון חדש", systemImage: "macwindow.badge.plus") { openWindow(value: WindowStart(notebook: notebook.id)) }
            }
            ForEach(Library.cardMenu(for: notebook, locked: store.locks.isOn(notebook.id)), id: \.self) { action in
                switch action {
                case .move:
                    Menu {
                        MoveMenu(store: store, ids: [notebook.id], naming: $naming, unlocked: { unlocked($0, $1) })
                    } label: {
                        Label(action.title, systemImage: action.icon)
                    }
                case .trash: Button(action.title, systemImage: action.icon, role: .destructive) { trash(notebook) }
                default: Button(action.title, systemImage: action.icon) { act(action, on: notebook) }
                }
            }
        }
        .onDrag {
            NotebookDrag.provider(Library.dragged(notebook.id, chosen: chosen, order: order))
        } preview: {
            DragPicture(image: notebook.livePages.first.flatMap { thumbnails.shown(notebook: notebook.id, page: $0.id, width: PageThumbnail.width) },
                        count: Library.dragged(notebook.id, chosen: chosen, order: order).count)
        }
        .accessibilityValue([notebook.isPinned ? "במועדפות" : nil, store.hasLock(notebook) ? "נעולה" : nil].compactMap(\.self).joined(separator: ", "))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("library.notebook")
    }

    private func act(_ action: Library.CardAction, on notebook: Notebook) {
        switch action {
        case .rename: renaming = Renaming(notebook)
        // When no copy could be made the store says why, and the library shows it.
        case .duplicate: unlocked([notebook.id]) { store.duplicateNotebook(notebook.id) }
        case .pin: store.setPinned(true, notebook: notebook.id)
        case .unpin: store.setPinned(false, notebook: notebook.id)
        case .cover: unlocked([notebook.id]) { covering = notebook }
        case .export: unlocked([notebook.id]) { export = ExportRequest(notebooks: [notebook.id]) }
        case .lock: lock(.notebook(notebook.id))
        case .unlock: unlocked([notebook.id]) { removeLock(notebook.id) }
        case .details: unlocked([notebook.id]) { detailed = notebook }
        case .move, .trash: break // a menu and a key of their own
        }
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

    /// One tap: a notebook named for today, with the paper used last, open to write in.
    private func createAtOnce() {
        land(store.createForToday().id)
    }

    /// The same, with a recording that starts as it opens. While one is on in another notebook
    /// the key does nothing: it would end it.
    private func recordAtOnce() {
        guard let sound, !sound.recorder.isOn else { return }
        let made = store.createForToday().id
        land(made)
        Task { await sound.record(in: made) }
    }

    /// The same for a lesson's notebook. A locked one asks for the password first.
    private func record(in notebook: UUID) {
        guard let sound, !sound.recorder.isOn else { return }
        unlocked([notebook]) {
            path = [notebook]
            Task { await sound.record(in: notebook) }
        }
    }

    /// The page chosen in the settings for a new notebook, or that of the notebook made last.
    private var firstPage: PageStyle {
        let shelf = store.templates
        // A template chosen for every new notebook may have been deleted since.
        if let page = NewNotebook.saved().page, !(page.form?.hasPrefix(Page.own) ?? false) || shelf.template(page.template) != nil { return page }
        return Library.lastPaper(store.notebooks, shelf: shelf)
    }

    /// Today's name, with a number when a notebook has it already.
    private var freeTitle: String { Library.freeTitle(NewNotebook.saved().title(), among: store.liveNotebooks.map(\.title)) }
}
