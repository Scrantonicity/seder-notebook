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
    @State private var section = Section.all
    /// In a window too narrow to keep the side bar open, whether it is drawn over the notebooks.
    @State private var sideBarOpen = false
    /// The notebooks chosen while choosing; nil when not choosing.
    @State private var chosen: Set<UUID>?
    @State private var renaming = Renaming()
    @State private var creating = false
    @State private var settingsOpen = false
    @State private var pickingFile = false
    @State private var picked: PickedPDF?
    @State private var scanning = false
    /// The notebook to try things out in, while the card that offers it at the first launch is up.
    @State private var welcome: UUID?

    enum Section: String { case all, trash }

    private var notebooks: [Notebook] {
        store.liveNotebooks.sorted { $0.modified > $1.modified }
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
                ImportSheet(file: file) { path = [$0] }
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
                NewNotebookSheet { path = [$0] }
                    .presented(with: store, thumbnails)
            }
            .sheet(isPresented: $settingsOpen) {
                SettingsSheet().presented(with: store, thumbnails)
            }
            .modifier(RenameAlert(renaming: $renaming))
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
            case "trash": section = .trash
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
            default: path = [lecture]
            }
        }
    }

    // MARK: The side bar

    private var sideBar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("מחברות")
                .font(.appTitle(.title))
                .foregroundStyle(Color.text)
                .padding(.horizontal, Space.s2)
                .padding(.top, Space.s4)
                .padding(.bottom, Space.s4)
            sideBarRow(.all, "הכול", icon: "square.grid.2x2", count: store.liveNotebooks.count)
            Spacer()
            Button {
                settingsOpen = true
                sideBarOpen = false
            } label: {
                sideBarLabel("עט ואצבע", icon: "hand.draw")
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("sideBar.settings")
            sideBarRow(.trash, "סל מחזור", icon: "trash", count: store.trashItems.count)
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

    private func sideBarRow(_ row: Section, _ title: String, icon: String, count: Int) -> some View {
        Button {
            section = row
            chosen = nil
            sideBarOpen = false
        } label: {
            sideBarLabel(title, icon: icon, count: count, on: section == row)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(section == row ? .isSelected : [])
        .accessibilityIdentifier("sideBar.\(row.rawValue)")
    }

    private func sideBarLabel(_ title: String, icon: String, count: Int = 0, on: Bool = false) -> some View {
        HStack(spacing: Space.s3) {
            Image(systemName: icon)
                .font(.iconBar)
                .foregroundStyle(Color.text2)
                .frame(width: Size.iconColumn)
            Text(title).marked(on)
            Spacer()
            if count > 0 {
                Text("\(count)").font(.app(.label)).foregroundStyle(Color.text3).monospacedDigit()
            }
        }
        .padding(.horizontal, Space.s3)
        .frame(minHeight: Size.control)
        .contentShape(Rectangle())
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
                keys
            }
            .frame(minHeight: Size.control)
            .padding(.horizontal, Space.s9)
            .padding(.top, Space.s7)
            .padding(.bottom, section == .trash ? Space.s4 : Space.s6)

            if section == .trash {
                TrashView()
            } else if notebooks.isEmpty {
                EmptyLibrary(create: createAtOnce) { pickingFile = true }
            } else {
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
            if let welcome, section == .all, store.notebook(welcome)?.deletedAt == nil {
                // A little under the middle, clear of the notebook it offers.
                WelcomeCard(open: { path = [welcome] }, later: { self.welcome = nil })
                    .padding(.top, Space.steps(32))
                    .transition(.opacity)
            }
        }
        .animation(Motion.calm, value: welcome)
    }

    private var title: String {
        if section == .trash { return "סל מחזור" }
        return chosen.map { Words.chosenNotebooks($0.count) } ?? "הכול"
    }

    @ViewBuilder private var keys: some View {
        if section == .trash {
            if !store.trashItems.isEmpty {
                HoldToDelete(name: "ריקון הסל", rest: .danger, hintBelow: true) { store.emptyTrash() } label: { Text("ריקון הסל") }
                    .accessibilityIdentifier("trash.empty")
            }
        } else if let chosen {
            Button("העבר לסל", systemImage: "trash") {
                store.trashNotebooks(notebooks.map(\.id).filter(chosen.contains))
                self.chosen = nil
            }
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
                    Text("ייבוא PDF או מצגת")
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
            Button("שינוי שם", systemImage: "pencil") { renaming = Renaming(notebook) }
            // No question first: it goes to the trash, and a line offers the way back.
            Button("העבר לסל", systemImage: "trash", role: .destructive) { store.trashNotebook(notebook.id) }
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("library.notebook")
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
            path = [try store.importPDF(at: file, options: options).notebookID]
        } catch {
            store.lastError = error.localizedDescription
        }
    }

    /// One tap from the empty library: a white lined notebook named for today, open to write in.
    private func createAtOnce() {
        path = [store.create(title: NewNotebookSheet.defaultTitle()).id]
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
        door("ייבוא PDF או מצגת", "מהקבצים באייפד. כל שקף הופך לדף שאפשר לכתוב עליו.", badge: "arrow.down.doc", action: pickFile) {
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
