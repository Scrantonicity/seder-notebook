import SwiftUI
import UniformTypeIdentifiers

/// The library: a dark frame with the rail of places on it, and on the frame the sheet of the place
/// that was chosen. The first screen, all the notebooks, a subject, a search, or the trash. A
/// notebook opens over all of it.
struct LibraryView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(CopyDesk.self) private var copies: CopyDesk?
    @Environment(LessonDesk.self) private var lessons: LessonDesk?
    @Environment(SederDesk.self) private var seder: SederDesk?
    @Environment(SoundDesk.self) private var sound: SoundDesk?
    @Environment(Doorway.self) private var doorway: Doorway?
    /// What a window that was asked for opens on; nil in the first one.
    var start: WindowStart?
    /// The notebooks open in this window: one, or two beside each other, and their tabs.
    @State private var open = OpenNotebooks()
    /// The same, as the system keeps it with the window, to put back when the app starts again.
    @SceneStorage("open") private var kept: Data?
    /// The same, for when the system forgets the window: an app that is swiped away.
    @AppStorage("library.window") private var keptLast: Data?
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var across
    @Environment(\.supportsMultipleWindows) private var supportsWindows
    @Environment(\.openWindow) private var openWindow
    /// The first screen is shown, and not a shelf of notebooks.
    @State private var atHome: Bool
    /// The shelf the student chose. What is shown is `shelf`.
    @State private var chosenShelf = Library.Shelf.all
    @State private var inTrash = false
    /// The field that finds is open.
    @State private var searching = false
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
    @State private var movingIn = false
    /// Files are asked for as soon as the sheet that led to them is gone: two cannot stand at once.
    @State private var picksNext = false
    @State private var pickingFile = false
    @State private var picked: PickedFiles?
    /// Whether they are coming in one after the other, or what came of them is being read.
    @State private var bringing = false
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
    /// The subject on screen, when the student asked to delete it.
    @State private var deleting: UUID?
    /// What is dragged over the subjects inside the one on screen.
    @State private var drag = SubjectDragging()
    /// What waits for the password of something that is locked.
    @State private var asking: UnlockAsk?
    /// What will be locked once there is a password.
    @State private var locking: LockTarget?
    @State private var sweep = LibrarySweep()
    /// The first opening, while it stands over everything here.
    @State private var opening: OpeningShow?
    /// The settings asked for the opening, and close first.
    @State private var opensAgain = false

    private enum OpeningShow { case first, again }

    /// It opens at home; a test of the long list opens on all the notebooks.
    init(start: WindowStart? = nil, atHome: Bool = true, isNew: Bool = false) {
        self.start = start
        _opening = State(initialValue: isNew ? .first : nil)
        _atHome = State(initialValue: atHome)
    }

    /// The shelf on screen: the chosen one while there still is one, else everything.
    private var shelf: Library.Shelf {
        Library.standing(chosenShelf, notebooks: store.notebooks, subjects: store.subjects, opened: opened)
    }

    private var opened: [UUID] { Library.notebooks(inDrag: openedLast) }

    private var place: LibraryPlace {
        if inTrash { return .trash }
        if searching || !query.isEmpty { return .search }
        if atHome { return .home }
        return Library.landing(on: shelf).map(LibraryPlace.subject) ?? .notebooks
    }

    /// The subject whose screen this is, also while something is looked for in it.
    private var subject: Subject? { inTrash || atHome ? nil : Library.landing(on: shelf).flatMap { id in store.subjects.first { $0.id == id } } }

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
                let wide = window.size.width >= LibraryGrid.rail
                let across = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                across {
                    if wide { rail(isFlat: false) }
                    pane(width: window.size.width - (wide ? Size.rail + Size.frameEdge : 0))
                        .clipShape(UnevenRoundedRectangle(cornerRadii: RectangleCornerRadii(
                            topLeading: wide ? Radius.sheet : 0, bottomLeading: Radius.sheet, bottomTrailing: Radius.sheet, topTrailing: wide ? Radius.sheet : 0
                        ), style: .continuous))
                        .padding(.trailing, wide ? Size.frameEdge : 0)
                        .padding(.bottom, wide ? Size.frameEdge : 0)
                        .ignoresSafeArea(.container, edges: wide ? .bottom : [])
                    if !wide { rail(isFlat: true) }
                }
            }
            .frame(maxWidth: Launch.windowWidth)
            // The frame wears the dark of the course that is entered.
            .background {
                (subject.map { Color($0.tones.ink) } ?? Color.frame)
                    .ignoresSafeArea()
                    .animation(Motion.tide, value: subject?.id)
            }
            .background { LightStatusBar(isOn: open.sides.isEmpty && opening == nil) }
            .environment(\.keyTone, subject.map { Color($0.tones.key) } ?? .keyFill)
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
                guard case .success(let urls) = result else { return }
                Task {
                    let files = await PickedFiles.open(urls, ours: false)
                    // For the picker to be gone: a message asked for before that may not be shown.
                    if files.refusal != nil { try? await Task.sleep(for: .milliseconds(700)) }
                    show(files)
                }
            }
            .sheet(item: $picked, onDismiss: goBack) { files in
                ImportSheet(picked: files, target: Launch.sample == "import-into" || isForLesson(files) ? .existing : .one,
                            under: Library.landing(on: shelf), partly: Launch.sample == "import-some", isBusy: $bringing) { land([], open: $0) }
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
            .sheet(isPresented: $settingsOpen, onDismiss: pickNext) {
                SettingsSheet(tools: ToolState.held(defaults: Launch.toolDefaults), openTrash: { show(trash: true) }, bringFiles: { picksNext = true }, showOpening: { opensAgain = true })
                    .presented(with: store, thumbnails)
            }
            .sheet(isPresented: $movingIn, onDismiss: pickNext) {
                VStack(spacing: 0) {
                    SheetBar(title: MoveInScreen.title) {
                        RoundKey("סגירה", "xmark", raised: true) { movingIn = false }
                    } trailing: { EmptyView() }
                    MoveInScreen {
                        picksNext = true
                        movingIn = false
                    }
                }
                .background(Color.ground)
                .presented(with: store, thumbnails)
            }
            .sheet(isPresented: $storageOpen) {
                StorageSheet().presented(with: store, thumbnails)
            }
            .sheet(isPresented: $lessonsOpen) {
                if let lessons {
                    VStack(spacing: 0) {
                        SheetBar(title: LessonSettings.title) {
                            RoundKey("סגירה", "xmark", raised: true) { lessonsOpen = false }
                        } trailing: { EmptyView() }
                        LessonSettings(desk: lessons)
                    }
                    .background(Color.ground)
                    // As high as the settings: the exams under the lessons are in sight.
                    .frame(idealWidth: Space.steps(145), idealHeight: Space.steps(215))
                    .fittedSheet()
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
                SubjectSheet(subject: subject, more: Launch.sample == "subject-sheet", isNarrow: across == .compact) { changed in
                    store.renameSubject(subject.id, to: changed.name)
                    store.setSubjectColour(changed.colour, shade: changed.shade, emoji: changed.emoji, subject: subject.id)
                }
                .presented(with: store, thumbnails)
            }
            .sheet(isPresented: $naming.open) {
                SubjectSheet(newAfter: store.subjects, isNarrow: across == .compact) { saveSubject($0) }.presented(with: store, thumbnails)
            }
            .alert("משהו השתבש", isPresented: Binding(get: { store.lastError != nil },
                                                    set: { if !$0 { store.lastError = nil; goBack() } })) {
                Button("הבנתי", role: .cancel) {}
            } message: {
                Text(store.lastError ?? "")
            }
        }
        .accessibilityHidden(opening != nil)
        .overlay {
            if let opening {
                OpeningView(desk: seder, isAgain: opening == .again) { close($0) }.frame(maxWidth: Launch.openingWidth).transition(.opacity)
            }
        }
        .animation(Motion.calm, value: opening)
        // A notebook has a line of its own, over its bar of tools.
        .modifier(SubjectAsk(subject: subject, asked: $deleting))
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
        .environment(\.bringing, $bringing)
        .onChange(of: isTaken) { if !isTaken, !arrived.isEmpty { showArrived() } }
        .onChange(of: path) {
            if let open = path.first {
                opening = nil // the reminder of a lesson, or another app, led here
                entered = open
                openedLast = Library.dragText(Library.opening(open, after: opened))
            } else {
                Task { await copies?.run() }
                sayCut()
            }
        }
        .onChange(of: open) { (kept, keptLast) = (open.kept, open.kept) }
        .modifier(OnlyLiveTabs(open: $open))
        .task {
            putBack()
            sayCut()
            Launch.importForTest(into: store)
            // The screenshot script: sample notebooks, and the screen it named. A screen that is
            // not one of the library's is in the lecture notebook.
            guard let screen = Launch.sample else { return }
            if screen.hasPrefix("none") || Launch.isOpening { return } // a library that nothing was made in
            guard let lecture = Launch.seedSample(store) else { return }
            try? store.locks.remove() // what the picture of the lock left
            switch screen {
            case "library": _ = Launch.seedSubjects(store)
            case "board-library", "copying": atHome = false
            case "list":
                _ = Launch.seedSubjects(store)
                atHome = false
            case "many":
                Launch.seedMany(store)
                atHome = false
            case "home", "home-half": Launch.seedMany(store)
            case "subjects":
                // One subject chosen: its notebooks, and the rail with every subject.
                if let subject = Launch.seedSubjects(store) { (atHome, chosenShelf) = (false, .subject(subject)) }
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
                atHome = false
                chosen = Set(notebooks.prefix(2).map(\.id))
            case "trash": inTrash = true
            case "new":
                try? await Task.sleep(for: .seconds(1)) // a sheet asked for before the window is up is not shown
                creating = true
            case "locked":
                Launch.seedLock(store, on: lecture)
                path = [lecture]
            case "lessons", "low-room", "backup", "backup-behind", "backup-cloud", "crashed", "calendar-offered", "dates": _ = Launch.seedSubjects(store)
            case "inner": if let subject = Launch.seedInnerSubjects(store) { (atHome, chosenShelf) = (false, .subject(subject)) }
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
            case "lesson-new", "lessons-link", "syllabus":
                try? await Task.sleep(for: .seconds(1))
                lessonsOpen = true
            case "platform-home", "platform-half", "platform-quiet", "platform-evening", "platform-ask", "platform-ask-half": break // the first screen
            case "platform-ask-failed":
                // Coming to the front forgets what failed before, and a slow machine comes there late.
                for _ in 0..<10 {
                    try? await Task.sleep(for: .seconds(1))
                    if let seder, let file = seder.waiting.first.flatMap(seder.file(of:)) { seder.failed[file] = .offline }
                }
            case "platform-ask-page":
                // As after a tap on the row.
                if let seder, let ask = seder.waiting.first, let page = await seder.open(ask) { show(page) }
            case _ where screen.hasPrefix("platform-assign"):
                if let seder, let assignment = await Launch.assign(seder, store) { path = [assignment] }
            case _ where screen.hasPrefix("platform-hand"):
                if let seder, let ask = seder.waiting.first, let page = await seder.open(ask) {
                    Launch.hand(seder, ask, page, store)
                    show(page)
                }
            case "platform-course", "platform-files", "platform-bare": (atHome, chosenShelf) = (false, Launch.platformSubject(store).map(Library.Shelf.subject) ?? chosenShelf)
            case "settings", "order", "copies", "copies-cloud", "lessons-settings", "settings-writing", "settings-typing", "move-in", "report", "about", "course-site", "platform-off", "platform-on", "platform-again":
                try? await Task.sleep(for: .seconds(1))
                settingsOpen = true
            case "import-refused-sent":
                path = [lecture]
                try? await Task.sleep(for: .seconds(2)) // the lecture is open by now
                Launch.files(for: screen).forEach { arrive($0) }
            case "import", "import-several", "import-locked", "import-some", "import-into", "import-files", "import-refused", "import-folder", "import-going", "import-end", "import-end-one":
                // As after choosing a deck of slides, or more, in the files.
                try? await Task.sleep(for: .seconds(1))
                show(await PickedFiles.open(Launch.files(for: screen), ours: false))
            case "import-cut": break // it was said as the library opened
            case "export":
                try? await Task.sleep(for: .seconds(1))
                export = ExportRequest(notebooks: [lecture])
            case "bookmarks":
                Launch.seedBookmarks(store, in: lecture)
                path = [lecture]
            case "templates", "cover", "diary":
                try? await Task.sleep(for: .seconds(1))
                (fromTemplate, newDiary, covering) = (screen == "templates", screen == "diary", screen == "cover" ? store.notebook(lecture) : nil)
            case "covers":
                Launch.seedCovers(store)
                atHome = false
            case "forms": path = [Launch.seedForms(store)]
            case "pressure": path = [Launch.seedPressure(store)]
            case "fresh": path = [store.create(title: "הרצאה 5").id] // nothing is in it yet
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
        let isOnly = UIApplication.shared.connectedScenes.filter { $0.session.role == .windowApplication }.count == 1
        if let kept = kept ?? (isOnly && start == nil ? keptLast : nil), Launch.isOrdinary || Launch.putsWindowsBack {
            var was = OpenNotebooks(kept: kept)
            was.keep(only: Set(store.liveNotebooks.map(\.id)), rowShown: UserDefaults.standard.bool(forKey: InputSettings.tabs))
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
        !path.isEmpty || opening != nil || creating || fromTemplate || newDiary || covering != nil || settingsOpen || movingIn || storageOpen || pickingFile || scanning || naming.open
            || picked != nil || export != nil || renaming.notebook != nil || asking != nil || locking != nil || editing != nil || detailed != nil
    }

    /// Opens a notebook that may have waited for its file, unless the student went elsewhere meanwhile.
    private func arrive(_ notebook: UUID, at asked: LibraryPlace) {
        if path.isEmpty, place == asked, !isCovered { path = [notebook] }
    }

    /// The opening leads to a page, or to the first screen.
    private func close(_ end: OpeningEnd) {
        show()
        switch end {
        case .library: opening = nil
        case .notebook(let id):
            unlocked([id]) { path = [id] }
            opening = nil
        }
    }

    // MARK: Locks

    /// Does `act`, after the password when any of these is locked and was not opened.
    private func unlocked(_ notebooks: [UUID], subjects: [UUID] = [], _ act: @escaping () -> Void) {
        let locks = store.closed(notebooks: notebooks, subjects: subjects)
        guard !locks.isEmpty else { return act() }
        asking = UnlockAsk(title: subjects.isEmpty ? "המחברת נעולה" : "הנושא נעול", locks: locks, then: act)
    }

    /// The file of an assignment, from its card.
    private func handIn(_ notebook: Notebook) {
        unlocked([notebook.id]) { export = ExportRequest(notebooks: [notebook.id], handIn: store.handInName(of: notebook, seder)) }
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

    // MARK: The rail

    private func rail(isFlat: Bool) -> some View {
        LibraryRail(place: place, isFlat: isFlat, naming: $naming, acts: subjectActs, go: { go($0) }) { settingsOpen = true }
    }

    /// A place the student chose on the rail, on the first screen or in a subject.
    private func go(_ place: LibraryPlace) {
        switch place {
        case .home: show()
        case .notebooks: show(home: false)
        case .subject(let id): open(.subject(id))
        case .search:
            // In the subject that is on screen, or in everything.
            (inTrash, chosen) = (false, nil)
            searching = true
        case .trash: show(trash: true)
        }
    }

    private var subjectActs: SubjectActs {
        SubjectActs(edit: { subject in
            unlocked([], subjects: [subject.id]) { editing = subject }
        }, add: { naming = SubjectNaming(open: true, parent: $0) }, unlocked: { unlocked($0, subjects: $1, $2) }, lock: { lock($0) }, removeLock: { removeLock($0) })
    }

    /// A shelf the student chose. That of a locked subject opens with the password.
    private func open(_ shelf: Library.Shelf) {
        if let subject = Library.landing(on: shelf) { unlocked([], subjects: [subject]) { show(shelf, home: false) } } else { show(shelf, home: false) }
    }

    private func show(_ shelf: Library.Shelf = .all, home: Bool = true, trash: Bool = false) {
        (chosenShelf, atHome, inTrash) = (shelf, home, trash)
        (chosen, query, searching) = (nil, "", false)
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
            (query, searching, inTrash, chosen) = ("", false, false, nil)
            if Library.landing(on: shelf) == nil { atHome = false }
        }
    }

    private func land(_ made: UUID) { land([made], open: made) }

    // MARK: Files that come in

    private func pickNext() {
        if opensAgain { (opensAgain, opening) = (false, .again) }
        guard picksNext else { return }
        (picksNext, pickingFile) = (false, true)
        UserDefaults.standard.set(true, forKey: MoveInScreen.told)
    }

    /// Shows what can be done with the files, or says why none of them came in.
    private func show(_ files: PickedFiles) {
        if files.hasNotebooks {
            left = nil // the notebook that came is the one that opens
            Task {
                let made = await files.bring(into: store, under: Library.landing(on: shelf))
                if !made.isEmpty {
                    let alone = files.files.isEmpty && made.count == 1 ? made[0].id : nil
                    // One that opened at once would cover the message.
                    land([], open: store.lastError == nil ? alone : nil)
                    if path.isEmpty { left = alone }
                    goBack()
                }
            }
        }
        if files.files.isEmpty {
            if let refusal = files.refusal { store.lastError = refusal }
        } else {
            picked = files
        }
    }

    /// A file from another app. It comes as a copy made for this one, and several come one by one.
    private func arrive(_ url: URL) {
        if SederDesk.ask(in: url) != nil {
            // Only a question that waits here, and never over something that is open on the screen.
            Task { if let seder, let ask = await seder.ask(at: url), !isCovered, let page = await seder.open(ask) { show(page) } }
            return
        }
        guard !SoundImport.reads(url) else { return } // `RecordingArrival` asks where it goes
        arrived.append(url)
        if !isTaken { showArrived() }
    }

    /// Files that came while a page is scanned, or while others come into the open notebook one after
    /// the other, wait for that: showing them closes both.
    private var isTaken: Bool { scanning || bringing && !path.isEmpty }

    /// An import that the app was closed in the middle of is said once, and here: over an open
    /// notebook the message is not seen.
    private func sayCut() {
        guard path.isEmpty, store.lastError == nil, let cut = CutImport.take(from: Launch.toolDefaults) else { return }
        store.lastError = cut
    }

    private func showArrived() {
        // The open notebook is closed as its own key closes it, which writes its ink to disk.
        if let open = path.first { (left, path) = (open, []) }
        (creating, fromTemplate, settingsOpen, pickingFile, export) = (false, false, false, false, nil)
        if !bringing { picked = nil }
        (newDiary, covering, movingIn, picksNext, opening) = (false, nil, false, false, nil)
        guard arriving == nil else { return } // the ones on their way take this one along
        arriving = Task {
            var files: PickedFiles?
            // Another may come while these are opened. Each is opened once: a copy that was refused is gone.
            while !arrived.isEmpty {
                // Files that are coming in one after the other are not cut short: what came of them is read first.
                while picked != nil { try? await Task.sleep(for: .milliseconds(300)) }
                // For the files still to come, and for what was open to be gone.
                try? await Task.sleep(for: .milliseconds(700))
                let urls = arrived
                arrived = []
                files = await PickedFiles.open(urls, ours: true, from: left, after: files)
            }
            arriving = nil
            if let files { show(files) }
            goBack()
        }
    }

    /// Files that came while a notebook was written in, in the last two hours, are first offered to
    /// it: slides that are sent in the middle of a lesson. Any others start a notebook.
    private func isForLesson(_ files: PickedFiles) -> Bool {
        files.from.flatMap { id in store.liveNotebooks.first { $0.id == id } }.map { !$0.isBoard && $0.modified > .now - 2 * 3600 } ?? false
    }

    /// Back to the notebook that was open, when the files that came did not lead to another, and
    /// once the message about them, which it would cover, was read.
    private func goBack() {
        if picked == nil, arriving == nil, store.lastError == nil, let left {
            if path.isEmpty, store.liveNotebooks.contains(where: { $0.id == left }) { open.back(to: left) }
            self.left = nil
        }
    }

    // MARK: The notebooks, or the trash

    /// On both sides of everything in the pane.
    static let margin = Space.s8

    private func pane(width: CGFloat) -> some View {
        // Found and put in order once for each drawing of the screen, however many notebooks there are.
        let shown = place == .home ? [] : notebooks
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s2) {
                head
                Spacer(minLength: Space.s3)
                keys(shown)
            }
            .frame(minHeight: Size.bar)
            .padding(.horizontal, Self.margin)
            if !inTrash {
                LowRoomLine { storageOpen = true }
                BackupLine()
                CrashLine()
                if place == .home {
                    SignUpOffer(desk: seder) {
                        MoveInOffer { movingIn = true } instead: {
                            if let lessons { CalendarOffer(desk: lessons) { lessonsOpen = true } }
                        }
                    }
                }
            }
            // What was there goes at once, and what comes rises a little into its place.
            ZStack(alignment: .top) {
                content(shown, width: width)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .id(standing)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: Motion.isStill ? 0 : Motion.rise)), removal: .identity))
            }
            .animation(Motion.calm, value: standing)
            SaveLine()
                .padding(.horizontal, Self.margin)
                .padding(.vertical, Space.s3)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.ground)
        .overlay {
            if landing {
                Color.landing.overlay { RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous).strokeBorder(Color.text2, lineWidth: Size.ring) }
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: PickedFile.types, isTargeted: $landing) { providers in
            Task { show(await PickedFiles.dropped(providers)) }
            return true
        }
    }

    /// What the content of the sheet is of. While something is typed to be found the list stays, and
    /// only what is in it changes.
    private var standing: AnyHashable { place == .search ? AnyHashable("search") : place == .notebooks ? AnyHashable(shelf) : AnyHashable(place) }

    /// The start of the sheet's bar: where this is, or the field that finds.
    @ViewBuilder private var head: some View {
        if let chosen {
            name(Words.chosenNotebooks(chosen.count))
        } else {
            switch place {
            case .home: EmptyView()
            case .trash: name("סל מחזור")
            case .notebooks: name("מחברות")
            case .search:
                SearchField(query: $query, hint: subject.map { "חיפוש ב\($0.name)" } ?? "חיפוש בכל המחברות", typesAtOnce: searching)
                Button("ביטול") { (query, searching) = ("", false) }
                    .buttonStyle(KeyStyle())
                    .accessibilityIdentifier("library.endSearch")
            case .subject:
                if let subject {
                    let outer = store.chain(to: subject.id).dropLast().last
                    Button { if let outer { open(.subject(outer.id)) } else { go(.home) } } label: {
                        KeyWords(title: outer?.name ?? "בית", icon: "chevron.backward").modifier(KeyLook())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("חזרה אל \(outer?.name ?? "הבית")")
                    .accessibilityIdentifier("library.back")
                }
            }
        }
    }

    private func name(_ text: String) -> some View {
        Text(text)
            .font(.appTitle(.title))
            .foregroundStyle(Color.text)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .contentTransition(Motion.isStill ? .identity : .numericText())
            .animation(Motion.calm, value: chosen?.count)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func content(_ shown: [Notebook], width: CGFloat) -> some View {
        if inTrash {
            TrashView()
        } else if place == .home {
            home(width: width)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                if place == .notebooks { tabs.padding(.bottom, Space.s5) }
                if place != .search { askRow }
                if shown.isEmpty {
                    ScrollView {
                        over
                        nothing.padding(.horizontal, Self.margin).frame(maxWidth: .infinity, alignment: .leading)
                        under
                    }
                    .scrollBounceBehavior(.basedOnSize)
                } else {
                    items(shown, width: width - 2 * Self.margin)
                        // A new notebook grows into its place and the others make room. What the keyboard
                        // finds is there at once.
                        .animation(query.isEmpty ? Motion.move : nil, value: shown.map(\.id))
                        // The last row clears the bar of what can be done to the chosen ones.
                        .contentMargins(.bottom, chosen == nil ? Space.s9 : Space.steps(30), for: .scrollContent)
                }
            }
            .overlay(alignment: .bottom) {
                ZStack {
                    if chosen != nil, !shown.isEmpty {
                        actions(shown)
                            .padding(.horizontal, Space.s4)
                            .padding(.bottom, Space.s6)
                            .transition(Motion.isStill ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(Motion.move, value: chosen == nil)
            }
        }
    }

    /// The parts of all the notebooks: everything, and each of the others while it has any.
    private var tabs: some View {
        let rows = Library.sidebar(store.notebooks, subjects: store.subjects)
        return ShelfTabs(rows: Array(rows.prefix(1)) + Library.quickRows(store.notebooks, opened: opened) + rows.filter { $0.shelf == .noSubject },
                         shelf: shelf) { open($0) }
    }

    private var nothing: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(Words.nothingHere(on: shelf, query: query))
                .font(.app(.heading))
                .foregroundStyle(Color.text2)
                .accessibilityIdentifier("library.nothingHere")
            // The way on: the same words in all the notebooks.
            if !query.isEmpty {
                Text(Words.handwritingFound).font(.app(.note)).foregroundStyle(Color.text2)
                if shelf != .all {
                    Button { (chosenShelf, atHome) = (.all, true) } label: { Text("חיפוש בכל המחברות").modifier(LinkLook()) }
                        .buttonStyle(PressStyle())
                        .accessibilityIdentifier("library.searchAll")
                }
            }
        }
    }

    @ViewBuilder private var askRow: some View {
        if let seder { AskRow(desk: seder) { show($0) } }
    }

    private func show(_ page: NotebookLink) {
        unlocked([page.notebook]) { open.open(page.notebook, at: page.page) }
    }

    // MARK: The first screen

    private func home(width: CGFloat) -> some View {
        // An empty library brings files by its card, and its first notebook is made here.
        let isEmpty = store.liveNotebooks.isEmpty
        let begin = [
            QuickWay(id: "home.board", title: Words.newBoard, icon: Words.boardIcon) { land(store.createBoard(title: freeTitle).id) },
            QuickWay(id: "home.record", title: "הקלטה", icon: "mic", isOff: sound?.recorder.isOn ?? true) { recordAtOnce() },
        ]
        let quick: [QuickWay] = isEmpty ? [QuickWay(id: "library.new", title: "מחברת חדשה", icon: "plus", act: createAtOnce)] + begin
            : begin + [QuickWay(id: "home.import", title: "ייבוא קובץ", icon: "arrow.down.doc") { pickingFile = true }]
        return LibraryHome(width: width, quick: quick, naming: $naming, acts: subjectActs, open: { go($0) }, bring: { pickingFile = true }) {
            if let seder { SederAgain(desk: seder) }
            askRow
            if let lessons {
                LessonsRow(desk: lessons, style: firstPage, isRecording: sound?.recorder.isOn ?? true) { arrive($0, at: .home) } record: { record(in: $0) }
                    unlocked: { notebook, act in unlocked([notebook], act) }
                ComingDates(desk: lessons, open: { arrive($0, at: .home) }, go: { go($0) }, handIn: handIn)
            }
        } latest: {
            let latest = Library.latest(store.notebooks, opened: opened, count: 8), order = latest.map(\.id)
            // Three and a bit of the fourth, so that it is seen to go on.
            let card = min(LibraryGrid.latest, (width - Self.margin - 3 * LibraryGrid.gap) / (width < 600 ? 2.3 : 3.3))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: LibraryGrid.gap) {
                    ForEach(latest) { notebook in
                        item(notebook, order: order, sweeps: false) {
                            NotebookCard(notebook: notebook, subject: Library.subject(of: notebook, in: store.subjects), width: card, chosen: $0)
                        }
                        .transition(Motion.grown)
                    }
                }
                .padding(.horizontal, Self.margin)
                // Room for the shadows.
                .padding(.top, Space.s1)
                .padding(.bottom, Space.s7)
                .animation(Motion.move, value: order)
            }
            .padding(.bottom, -Space.s7)
        }
    }

    /// What stands over the notebooks and rolls with them: the subject they are in, and the subjects in it.
    @ViewBuilder private var over: some View {
        if let subject, place != .search {
            let inner = store.subjects.filter { $0.parent == subject.id }
            HStack(alignment: .center, spacing: Space.s6) {
                CourseFolder(subject: subject).frame(width: Size.folder)
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text(subject.name)
                        .font(.appTitle(.title))
                        .foregroundStyle(Color.text)
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                        .accessibilityAddTraits(.isHeader)
                    Text(Words.notebooks(Library.notebooks(store.notebooks, on: shelf, subjects: store.subjects).count))
                        .font(.app(.label))
                        .foregroundStyle(Color.text2)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .contextMenu { SubjectMenu(store: store, subject: subject, acts: subjectActs, deleting: $deleting) }
            .padding(.horizontal, Self.margin)
            .padding(.top, Space.s2)
            .padding(.bottom, Space.s8)
            ahead(of: subject)
            if !inner.isEmpty {
                FolderGrid {
                    ForEach(inner) { one in
                        FolderKey(subject: one, among: inner, acts: subjectActs, drag: $drag, name: "library.innerSubject") { open(.subject(one.id)) }
                    }
                }
                .padding(.horizontal, Self.margin)
                .padding(.bottom, Space.s8)
            }
        }
    }

    /// Under the notebooks of a subject that is a course: the files the platform has of it.
    @ViewBuilder private var under: some View {
        if let seder, let subject, place != .search, let course = seder.course(of: subject.id) {
            CourseFiles(desk: seder, course: course.id) { arrive($0, at: .subject(subject.id)) }
                .id(course.id)
                .padding(.horizontal, Self.margin)
                .padding(.vertical, Space.steps(9))
        }
    }

    /// What is due and the exams of a subject that is a course, over its notebooks.
    @ViewBuilder private func ahead(of subject: Subject) -> some View {
        if let lessons, let course = seder?.course(of: subject.id) {
            ComingDates(desk: lessons, course: course.id, open: { arrive($0, at: .subject(subject.id)) }, go: { go($0) }, handIn: handIn)
        }
    }

    /// The notebooks, as pictures or as lines, under what stands over them.
    @ViewBuilder private func items(_ shown: [Notebook], width: CGFloat) -> some View {
        let order = shown.map(\.id)
        switch layout {
        case .grid:
            let grid = LibraryGrid(width: width)
            let here = Library.landing(on: shelf)
            ScrollView {
                over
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
                under
            }
        case .list:
            // The system's own list, for the swipe that puts a notebook in the trash.
            List {
                over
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
                            Button { trash(notebook) } label: { Label(Library.CardAction.trash.title, icon: Library.CardAction.trash.icon) }
                                .tint(.danger)
                        }
                    }
                }
                .listRowInsets(EdgeInsets(top: 0, leading: Self.margin, bottom: 0, trailing: Self.margin))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                under
                    .listRowInsets(EdgeInsets())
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
            // An empty library has the same key among the quick ways of its first screen, and only there.
            if !(place == .home && store.liveNotebooks.isEmpty) {
                Menu { otherKinds } label: {
                    KeyWords(title: "מחברת", icon: "plus").labelStyle(.titleAndIcon).modifier(KeyLook(filled: true))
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
                if !store.liveNotebooks.isEmpty {
                    Button("בחירת מחברות", icon: "checkmark.circle") {
                        if place == .home { show(home: false) }
                        chosen = []
                    }
                    .accessibilityIdentifier("library.choose")
                }
                Menu {
                    Picker("סדר", selection: $sort) {
                        ForEach(Library.Sort.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    Text("סדר")
                    Text(sort.title)
                    Image(icon: "arrow.up.arrow.down")
                }
                .accessibilityIdentifier("library.sort")
                Button(layout.other.title, icon: layout.other.icon) { layout = layout.other }.accessibilityIdentifier("library.layout")
            }
            if let subject {
                Section { Menu("הנושא \(subject.name)", icon: "folder") { SubjectMenu(store: store, subject: subject, acts: subjectActs, deleting: $deleting) } }
            }
            Section { bringingIn }
            Section {
                if let sound {
                    Button(Self.recording, icon: "mic") { recordAtOnce() }
                        .disabled(sound.recorder.isOn)
                        .accessibilityIdentifier("library.record")
                }
                otherKinds
            }
            if lessons != nil {
                Section {
                    Button(LessonSettings.title, icon: "calendar") { lessonsOpen = true }.accessibilityIdentifier("library.lessons")
                }
            }
            if !inTrash {
                Section {
                    Button("סל מחזור", icon: "trash") { show(trash: true) }.accessibilityIdentifier("library.trash")
                }
            }
        } label: {
            GlyphView(glyph: .more)
                .frame(width: Size.control, height: Size.control)
                .background { RoundedRectangle(cornerRadius: Radius.key, style: .continuous).fill(Color.box).modifier(Lifted()) }
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(PressStyle(isKey: true))
        .menuOrder(.fixed)
        .accessibilityLabel("עוד")
        .accessibilityIdentifier("library.more")
    }

    /// A notebook that is not the usual one.
    @ViewBuilder private var otherKinds: some View {
        Button(Self.choosingPaper, icon: "square.and.pencil") { creating = true }
        Button("מחברת מתבנית", icon: "square.grid.2x2") { fromTemplate = true }
        Button("יומן חדש", icon: "calendar") { newDiary = true }
        Button(Words.newBoard, icon: Words.boardIcon) { land(store.createBoard(title: freeTitle).id) }
    }

    private static let choosingPaper = "מחברת עם בחירת נייר"
    private static let recording = "הקלטה במחברת חדשה"

    /// The ways a file or a printed page becomes a notebook.
    @ViewBuilder private var bringingIn: some View {
        Button { pickingFile = true } label: {
            Text("ייבוא קובץ")
            Text("PDF, תמונה, Office או תיקייה שלמה")
            Image(icon: "arrow.down.doc")
        }
        .accessibilityIdentifier("library.import")
        Button(MoveInScreen.title, icon: "square.and.arrow.down") { movingIn = true }.accessibilityIdentifier("library.moveIn")
        // Where there is a camera to scan with.
        if DocumentScanner.isSupported {
            Button { scanning = true } label: {
                Text("סריקת מסמך")
                Text("דף מודפס הופך לדף במחברת")
                Image(icon: "doc.viewfinder")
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
    private func item(_ notebook: Notebook, order: [UUID], sweeps: Bool = true, look: (_ chosen: Bool?) -> some View) -> some View {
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
        .background { if sweeps { LibrarySweep.Mark(notebook: notebook.id, order: order, sweep: sweep, chosen: $chosen) } }
        // Under the menu and the drag, so that the card alone grows into the screen.
        .opens(notebook.id, in: cards)
        .contentShape([.dragPreview, .contextMenuPreview],
                      RoundedRectangle(cornerRadius: layout == .grid ? Radius.surface : Radius.row, style: .continuous))
        // The menu inside and the drag around it, as on every row that has both: the other way
        // round, the menu keeps the press to itself and nothing can be dragged.
        .contextMenu {
            if supportsWindows {
                Button("פתיחה בחלון חדש", icon: "macwindow.badge.plus") { openWindow(value: WindowStart(notebook: notebook.id)) }
            }
            ForEach(Library.cardMenu(for: notebook, locked: store.locks.isOn(notebook.id)), id: \.self) { action in
                switch action {
                case .move:
                    Menu {
                        MoveMenu(store: store, ids: [notebook.id], naming: $naming, unlocked: { unlocked($0, $1) })
                    } label: {
                        Label(action.title, icon: action.icon)
                    }
                case .trash: Button(action.title, icon: action.icon, role: .destructive) { trash(notebook) }
                default: Button(action.title, icon: action.icon) { act(action, on: notebook) }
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

/// A notebook that goes to the trash loses its tab, wherever it was deleted from: this stands over the
/// library and the open notebooks alike. By itself, so that a change of a notebook does not draw the library again.
private struct OnlyLiveTabs: ViewModifier {
    @Environment(NotebookStore.self) private var store
    @Binding var open: OpenNotebooks
    @AppStorage(InputSettings.tabs) private var showsTabs = false

    func body(content: Content) -> some View {
        content.onChange(of: store.liveNotebooks.map(\.id)) { _, live in open.keep(only: Set(live), rowShown: showsTabs) }
    }
}
