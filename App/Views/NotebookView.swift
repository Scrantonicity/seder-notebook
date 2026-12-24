import SwiftUI

struct NotebookView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(\.dismiss) private var dismiss
    @Environment(SoundDesk.self) private var sound: SoundDesk?
    let notebookID: UUID
    private let place: NotebookPlace
    /// Told when only the page is left, and when the bars come back.
    private let onFocus: (Bool) -> Void
    private let newNotebook: () -> Void
    private let openNotebook: (UUID) -> Void
    /// The page the student is on, as the canvas reports it. Nil until it first does.
    @State private var currentPage: UUID?
    @State private var canvas = CanvasHandle()
    @State private var export: ExportRequest?
    @State private var stripOpen = false
    @State private var managing = false
    @State private var historyOpen = false
    @State private var printing = false
    @State private var paperOpen = false
    /// The pages as they were when the paper choice opened: what changed there is one step back.
    @State private var paperBefore: [Page] = []
    @State private var contentsOpen = false
    /// The way back after a jump through the page strip.
    @State private var jump = JumpBack()
    /// Only the page: the bar and the pen tools are put away until the student asks them back.
    @State private var focused = false
    @State private var renaming = Renaming()
    @State private var settingsOpen = false
    /// The writing tools as this notebook left them.
    @State private var tools: ToolState
    /// What stands open over the bar of tools.
    @State private var open = ToolBarOpen()
    /// How high the bar of tools is now, for the room the canvas keeps for it.
    @State private var barHeight = ToolBarLayout.height
    /// What of the recordings stands open.
    @State private var recordings = RecordingOpen()
    /// Where the student left the bar of tools.
    @AppStorage(ToolBarDock.key) private var dock = ToolBarDock.bottom
    /// Apple's tray of tools in the place of the app's bar.
    @AppStorage(InputSettings.systemTools) private var systemTools = false
    /// One page at a time, for a notebook with no choice of its own.
    @AppStorage(InputSettings.onePage) private var onePage = false

    /// Light pages are shown dark while the app is dark, for a notebook with no choice of its own.
    @AppStorage(InputSettings.pageNight) private var pageNight = false
    @Environment(\.colorScheme) private var look
    @AppStorage(InputSettings.pageCounter) private var countsPages = true
    /// What just happened, over the page for a few seconds.
    @State private var passing: String?

    /// How wide this notebook is on the screen: the whole window, or its side of it.
    @State private var width: CGFloat = 0

    /// The search in this notebook.
    @State private var find: FindSession

    /// `finding`: the words of the search in the library the notebook was opened from.
    /// `newNotebook`: makes a notebook and opens it instead of this one. `openNotebook`: opens one there is.
    init(notebookID: UUID, finding: String = "", place: NotebookPlace = NotebookPlace(), onFocus: @escaping (Bool) -> Void = { _ in },
         newNotebook: @escaping () -> Void = {}, openNotebook: @escaping (UUID) -> Void = { _ in }) {
        (self.notebookID, self.newNotebook, self.openNotebook) = (notebookID, newNotebook, openNotebook)
        (self.place, self.onFocus) = (place, onFocus)
        _currentPage = State(initialValue: place.page)
        _find = State(initialValue: FindSession(query: finding))
        _tools = State(initialValue: ToolState.held(defaults: Launch.toolDefaults, notebook: notebookID))
    }

    var body: some View {
        if let notebook = store.notebook(notebookID) {
            let pages = notebook.livePages
            let index = pages.firstIndex { $0.id == (currentPage ?? notebook.opens()) } ?? 0
            VStack(spacing: 0) {
                if !focused {
                    GeometryReader { row in
                        bar(PageBar(width: row.size.width - (sound == nil ? 0 : RecordingKeys.room)), notebook, pages: pages, index: index)
                    }
                    .frame(height: Size.control)
                    .padding(.top, Space.s2)
                    .padding(.bottom, Space.s3)
                }
                if let sound { RecordingRows(desk: sound, notebookID: notebook.id, open: $recordings) }
                // The strip is first: at the side where a right-to-left page starts.
                HStack(spacing: 0) {
                    if stripOpen {
                        PageStrip(notebookID: notebook.id, pages: pages, current: pages.isEmpty ? nil : pages[index].id,
                                  canvas: canvas, jump: $jump, find: find, openContents: { contentsOpen = true }) { managing = true }
                            .frame(width: PageLayout.stripWidth(in: width))
                        Color.hair.frame(width: Size.hair).ignoresSafeArea(edges: .bottom)
                    }
                    // The bar of tools floats over the page, and goes with the bars in focus.
                    let reading = notebook.readOnly == true, textOnly = notebook.textOnly == true
                    let barShown = !focused && !systemTools && !pages.isEmpty && !reading && !textOnly
                    // Another screen over the page puts Apple's tray away: it floats over every
                    // screen, and would lie on that screen's own keys.
                    let trayAway = managing || historyOpen || settingsOpen || export != nil || recordings.list
                    // While a text is typed, or the page is in another mode than the pen's, the
                    // bar of that stands in its place, and the page keeps the room it had.
                    let writing = canvas.objects.doing != .typing && canvas.objects.mode == .ink
                    ZStack {
                        NotebookCanvas(store: store, notebookID: notebook.id, tools: tools, pages: pages, handle: canvas, startAt: place.page,
                                       focused: focused || trayAway || reading || textOnly, onePage: notebook.onePage ?? onePage, night: isNight(notebook), reading: reading, bar: barShown ? dock : nil, barHeight: barHeight, onFocusTap: { focused.toggle() },
                                       onNight: { setNight(!isNight(notebook), notebook) },
                                       onPencilOptions: {
                                           // In focus there is no bar to open them from.
                                           guard barShown else { return false }
                                           open.showOptions(in: tools)
                                           return open.options != nil
                                       }) {
                            currentPage = $0
                            jump.pageChanged(to: $0)
                            place.onPage($0)
                        }
                        .id(notebook.id)
                        .ignoresSafeArea(edges: .bottom)
                        .overlay {
                            if pages.isEmpty {
                                ContentUnavailableView {
                                    Label("אין כאן דפים", systemImage: "doc")
                                } actions: {
                                    Button("דף חדש") { addPage(to: notebook, after: nil) }
                                        .buttonStyle(KeyStyle(filled: true))
                                        .accessibilityIdentifier("notebook.firstPage")
                                }
                            }
                        }
                        .overlay(alignment: .top) {
                            VStack(spacing: Space.s2) {
                                if find.isOpen && !focused { FindBar(find: find) { closeFind() } }
                                // Slides are added in the middle of the notebook only after the ink is written.
                                ImportBanner(notebookID: notebook.id) { canvas.view?.flush() }
                                    .animation(Motion.calm, value: store.imports[notebook.id]?.state)
                                if canvas.objects.arriving > 0 { arriving }
                                if !focused { ShowingKey(canvas: canvas) }
                                PassingWords(words: $passing)
                                wayBack(pages)
                            }
                            // Under the bar of tools, when it is docked over the page.
                            .padding(.top, Space.s1 + (barShown && dock == .top ? barHeight + ToolBarLayout.margin : 0))
                        }
                        // Beside it, when it stands upright at a side.
                        .padding(barShown ? dock.beside(barHeight) : EdgeInsets())
                        if textOnly {
                            TextOnly(notebook: notebook, page: currentPage) { page in
                                store.setTextOnly(false, in: notebook.id)
                                canvas.view?.scroll(to: page, animated: false)
                            }
                        }
                        if reading || textOnly, !focused {
                            NotWriting(title: textOnly ? "רק טקסט" : "קריאה בלבד", icon: textOnly ? "text.alignright" : "book") {
                                store.setTextOnly(false, in: notebook.id)
                                store.setReadOnly(false, in: notebook.id)
                            }
                            .padding(Space.s2)
                            .frame(maxHeight: .infinity, alignment: dock == .top ? .top : .bottom)
                        }
                        if !writing {
                            Group {
                                if canvas.objects.doing == .typing { TextBar(objects: canvas.objects) } else { ModeBar(objects: canvas.objects) }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .transition(.opacity)
                        } else if barShown {
                            GeometryReader { area in
                                let layout = ToolBarLayout(dock: dock, size: area.size, savedPens: tools.savedPens.count, tools: tools.shown().count, away: tools.away().count)
                                ToolBar(tools: tools, canvas: canvas, layout: layout,
                                        dock: $dock, open: $open, area: area.size) { settingsOpen = true }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: dock.alignment)
                                    .onChange(of: layout.height(strip: tools.tool.hasStrip), initial: true) { _, height in barHeight = height }
                            }
                            // A bar at the bottom stands on the writing window.
                            .padding(.bottom, canvas.writing.isOpen ? canvas.writing.height + Size.field : 0)
                            .transition(.opacity)
                        }
                        MeasurePanel(tools: tools, canvas: canvas, top: barShown && dock == .top ? barHeight + ToolBarLayout.margin : 0)
                        if writing, !focused, !canvas.writing.isOpen, !textOnly, pages.indices.contains(index) {
                            VStack(spacing: Space.s2) {
                                if !reading { EmptyPageRow(notebookID: notebook.id, page: pages[index], canvas: canvas) }
                                if countsPages {
                                    PageCounter(page: index + 1, count: max(notebook.pageCount, index + 1), last: pages.count) { number in
                                        guard pages.indices.contains(number - 1) else { return }
                                        let page = pages[number - 1].id
                                        // Far from here: with a way back, as from the strip.
                                        if abs(number - 1 - index) > 1 { jump.jump(from: currentPage, to: page) }
                                        canvas.view?.scroll(to: page, animated: true)
                                    }
                                }
                            }
                            .padding(.bottom, Space.s4 + foot(notebook))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                        }
                        if canvas.writing.isOpen {
                            WritingWindowView(writing: canvas.writing, rulerOn: canvas.rulerOn)
                                .frame(maxHeight: .infinity, alignment: .bottom)
                                .transition(.move(edge: .bottom))
                        }
                    }
                    if let sound, recordings.words {
                        Color.hair.frame(width: Size.hair).ignoresSafeArea(edges: .bottom)
                        TranscriptPanel(desk: sound, notebookID: notebook.id, canvas: canvas, page: currentPage) { recordings.words = false }
                            .frame(width: min(Size.transcript, width * 0.45))
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            // The strip's ground runs to the top of the screen, behind the bar.
            .background(alignment: .topLeading) {
                if stripOpen {
                    Color.side
                        .overlay(alignment: .trailing) { Color.hair.frame(width: Size.hair) }
                        .frame(width: PageLayout.stripWidth(in: width) + 1)
                        .ignoresSafeArea()
                }
            }
            // The screenshot script: the notebook as in a window half an iPad wide.
            .frame(maxWidth: ["tools-half", "tools-more", "things-half", "figures-half", "figures-lasso-half", "sound-half", "window-half", "words-half", "media-half", "media-stickers-half", "ruler-measure-half", "ruler-bar-left-half"].contains(Launch.sample) ? 590 : .infinity)
            // The ground the page lies on, under the bar too.
            .background(Color.desk.ignoresSafeArea())
            .overlay {
                if focused, canvas.objects.doing != .typing, canvas.objects.mode == .ink { focusTools(notebook) }
            }
            // A recording that runs is stopped from here too.
            .overlay(alignment: .top) {
                if focused, let sound, sound.recorder.isOn {
                    RecordingKeys(desk: sound, notebookID: notebook.id) { recordings.list = true }
                        .modifier(BarBox())
                        .fixedSize()
                        .padding(.top, Space.s6)
                }
            }
            // The screenshot script: what an audience sees, in a corner of the screen itself.
            .overlay(alignment: .bottomLeading) {
                if Launch.sample == "showing" { AudienceSample().frame(width: 480, height: 270).padding(.bottom, Size.transcript) }
            }
            .modifier(RecordingScreens(desk: sound, notebookID: notebook.id, canvas: canvas, focused: focused, open: $recordings))
            .modifier(Finding(find: find, notebook: notebook, page: pages.indices.contains(index) ? pages[index].id : nil, canvas: canvas))
            // The keys are for the side in use, and there may be two.
            .background {
                if place.isActive {
                    Color.clear.focusedSceneValue(\.notebookKeys, covered ? nil : KeyAnswer(notebook: notebookID, side: place.side) { answer($0) })
                }
            }
            .onChange(of: place.isActive) { _, active in
                if active, !covered { canvas.view?.comeForward() }
            }
            // Over the bar of tools, when it lies at the bottom.
            .overlay(alignment: .bottom) {
                if !managing, place.isActive {
                    UndoToast(before: { canvas.view?.flush() })
                        .padding(.bottom, Space.s4 + foot(notebook) + (countsPages && !focused ? Size.control + Space.s2 : 0))
                        .animation(Motion.calm, value: store.lastTrashed)
                }
            }
            // Only the page means only the page: what stood open beside it closes too.
            .onChange(of: focused) { _, on in
                if on { (stripOpen, recordings.words) = (false, false) }
                passing = on ? "רק הדף. " + (InputSettings.isOn(InputSettings.fourFingerFocus)
                    ? "הקשה בארבע אצבעות מחזירה את הסרגלים." : "הקשה על הכלי שבפינה מחזירה את הסרגלים.") : nil
                onFocus(on)
            }
            .task { await showSampleScreen(pages) }
            // The bar is the screen's own: the way home is its first key.
            .toolbar(.hidden, for: .navigationBar)
            .modifier(RenameAlert(renaming: $renaming))
            .modifier(PictureSources(objects: canvas.objects))
            .modifier(BlockSheets(objects: canvas.objects))
            .modifier(MediaSheets(canvas: canvas))
            // A hand on a text or a picture needs the page, which the writing window has.
            .onChange(of: canvas.objects.doing != .nothing || canvas.objects.mode != .ink) { _, busy in
                guard busy else { return }
                canvas.writing.close()
                // What is added is not typed text alone: the pages are back to put it on.
                if notebook.textOnly == true {
                    store.setTextOnly(false, in: notebook.id)
                    passing = "חזרה לדפים עצמם, כי מוסיפים עליהם."
                }
            }
            .onChange(of: notebook.readOnly == true || notebook.textOnly == true) { _, on in
                guard on else { return }
                canvas.writing.close()
                canvas.view?.things.letGo()
                canvas.objects.mode = .ink
            }
            .onChange(of: canvas.objects.asking) { _, asked in
                if asked == nil { canvas.view?.showTools() }
            }
            .onChange(of: renaming.notebook) { _, asked in
                if asked == nil { canvas.view?.showTools() }
            }
            // The pen tools belong to the canvas: back to it when what covered it is closed.
            .sheet(item: $export, onDismiss: { canvas.view?.showTools() }) { ExportSheet(request: $0).presented(with: store, thumbnails) }
            .sheet(isPresented: $settingsOpen, onDismiss: { canvas.view?.showTools() }) {
                SettingsSheet(tools: tools).presented(with: store, thumbnails)
            }
            .fullScreenCover(isPresented: $managing, onDismiss: { canvas.view?.showTools() }) {
                // The screenshot script shows it with two pages chosen.
                PageManager(notebookID: notebook.id, canvas: canvas,
                            chosen: Launch.sample == "manager" ? Set(pages.dropFirst().prefix(2).map(\.id)) : [])
                    .presented(with: store, thumbnails)
            }
            // The page after the last one is there before the student needs it.
            .onChange(of: Ending(last: pages.last, importing: store.imports[notebook.id]?.state), initial: true) { store.keepPageWaiting(in: notebook.id) }
            .onChange(of: paperOpen) { _, open in
                if open { paperBefore = notebook.pages } else { store.offerPaperBack(to: paperBefore, in: notebook.id) }
            }
            .fullScreenCover(isPresented: $historyOpen, onDismiss: { canvas.view?.showTools() }) {
                HistoryScreen(notebookID: notebook.id, open: openNotebook).presented(with: store, thumbnails)
            }
            .modifier(KeepsHistory(notebookID: notebook.id) { canvas.view?.flush() })
            .modifier(Prints(notebookID: notebook.id, asked: $printing) { canvas.view?.showTools() })
            .onChange(of: paperOpen || contentsOpen) { _, open in
                if !open { canvas.view?.showTools() }
            }
        } else {
            ContentUnavailableView("המחברת לא נמצאה", systemImage: "questionmark.folder")
        }
    }

    // MARK: The bar

    /// The way home and the notebook's name, the keys, and whether everything is saved: seven
    /// things at most, in three boxes 44 points high.
    private func bar(_ layout: PageBar, _ notebook: Notebook, pages: [Page], index: Int) -> some View {
        HStack(spacing: Space.s2) {
            HStack(spacing: 0) {
                BarKey("הספרייה", "house") { dismiss() }
                    .accessibilityIdentifier("notebook.home")
                if layout.title { title(notebook, pages: pages, index: index) }
            }
            .modifier(BarBox())
            .popover(isPresented: $contentsOpen) {
                ContentsList(notebookID: notebook.id, canvas: canvas) { page in
                    contentsOpen = false
                    jump.jump(from: currentPage, to: page)
                    canvas.view?.scroll(to: page, animated: true)
                }
                .presented(with: store, thumbnails)
            }
            Spacer(minLength: 0)
            if let sound {
                RecordingKeys(desk: sound, notebookID: notebook.id) { recordings.list = true }
                    .modifier(BarBox())
                    .fixedSize()
            }
            HStack(spacing: 0) {
                ForEach(layout.keys, id: \.self) { key in
                    BarKey(key.title, key.icon, on: key == .pages && stripOpen || key == .paper && paperOpen) { press(key, notebook, pages: pages, index: index) }
                        .disabled(pages.isEmpty && key.needsPage || notebook.readOnly == true && key.changes)
                        .accessibilityIdentifier("notebook.\(key.rawValue)")
                }
                InsertKey(objects: canvas.objects).disabled(pages.isEmpty || notebook.readOnly == true)
                if !layout.more.isEmpty {
                    Menu {
                        ForEach(layout.more, id: \.self) { key in
                            Button(key.title, systemImage: key.icon) { press(key, notebook, pages: pages, index: index) }
                                .disabled(pages.isEmpty && key.needsPage || notebook.readOnly == true && key.changes)
                        }
                    } label: {
                        Image(systemName: "ellipsis").modifier(BarKeyLook())
                    }
                    .accessibilityLabel("עוד")
                    .accessibilityIdentifier("notebook.more")
                }
            }
            .modifier(BarBox())
            .fixedSize()
            .popover(isPresented: $paperOpen) {
                if pages.indices.contains(index) {
                    PaperPopover(notebookID: notebook.id, pages: [pages[index].id], onNewPage: { size, sideways in
                        paperOpen = false
                        addPage(to: notebook, after: pages[index].id, size: (size, sideways))
                    }, onTemplate: { style in
                        paperOpen = false
                        addPage(to: notebook, after: pages[index].id, style: style)
                    }, before: { canvas.view?.flush() })
                        .presented(with: store, thumbnails)
                }
            }
            SaveChip(notebookID: notebook.id)
                .fixedSize()
        }
        .padding(.horizontal, Space.s4)
    }

    /// The notebook's name over the page the student is on. A tap offers a new name.
    private func title(_ notebook: Notebook, pages: [Page], index: Int) -> some View {
        let page = pages.indices.contains(index) ? pages[index] : nil
        return Menu {
            Button("מעבר למחברת אחרת", systemImage: "rectangle.on.rectangle", action: place.onList)
            Button("חיפוש במחברת", systemImage: "magnifyingglass") { openFind() }
            Button("תוכן וסימניות", systemImage: "list.bullet.indent") { contentsOpen = true }
            Button("שינוי שם", systemImage: "pencil") { renaming = Renaming(notebook) }
            // The page on screen is marked to find again, or loses its mark.
            if let page {
                let key = Words.bookmark(on: page.isBookmarked)
                Button(key.title, systemImage: key.icon) { store.setBookmark(!page.isBookmarked, page: page.id, in: notebook.id) }
            }
            ViewMenu(notebook: notebook, canvas: canvas, night: Binding(get: { isNight(notebook) }, set: { setNight($0, notebook) })) { focused = true }
            Button("היסטוריה", systemImage: "clock.arrow.circlepath") {
                canvas.view?.flush() // the version of now is read from disk
                historyOpen = true
            }
            Button("הדפסה", systemImage: "printer") { startPrinting() }
            Button("הגדרות", systemImage: "gearshape") { settingsOpen = true }
        } label: {
            VStack(alignment: .leading, spacing: Space.nudge) {
                HStack(spacing: Space.s1) {
                    Text(notebook.title)
                        .font(.app(.label, .medium))
                        .foregroundStyle(Color.text)
                        .lineLimit(1)
                    if notebook.isSample { SampleTag() }
                    Image(systemName: "chevron.down")
                        .font(.iconSmall)
                        .foregroundStyle(Color.text3)
                }
                // Quiet while the student writes; in full while the pages are open beside the page.
                HStack(spacing: Space.s1) {
                    Text(Words.pageCount(index + 1, of: pages.isEmpty ? 0 : max(notebook.pageCount, index + 1)))
                        .font(.app(.small))
                        .monospacedDigit()
                        .lineLimit(1)
                    // The page on screen is one the student marked.
                    if page?.isBookmarked == true {
                        Image(systemName: "bookmark.fill").font(.iconTiny).accessibilityLabel("עם סימנייה")
                    }
                }
                .foregroundStyle(Color.text3)
                .opacity(stripOpen ? 1 : 0.55)
            }
            .padding(.leading, Space.s2)
            .padding(.trailing, Space.s3)
            .frame(height: Size.control)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("notebook.title")
    }

    private func press(_ key: PageBar.Key, _ notebook: Notebook, pages: [Page], index: Int) {
        switch key {
        case .pages: stripOpen.toggle()
        case .addPage: addPage(to: notebook, after: pages.isEmpty ? nil : pages[index].id)
        case .paper: paperOpen = true
        case .share:
            canvas.view?.flush() // the export reads the ink from disk
            export = ExportRequest(notebooks: [notebook.id], page: pages.indices.contains(index) ? pages[index].id : nil)
        }
    }

    /// In focus, all that is left of the bars: the tool in hand, in a corner.
    private func focusTools(_ notebook: Notebook) -> some View {
        let reading = notebook.readOnly == true || notebook.textOnly == true
        let writes = !reading && (systemTools || tools.tool.inkType != nil)
        return FocusTools(name: reading ? "קריאה בלבד" : systemTools ? "עט" : tools.tool.name,
                          icon: reading ? "book" : systemTools ? "pencil.tip" : tools.tool.icon,
                          colour: writes ? canvas.view?.inkColor : nil,
                          isHand: reading || !systemTools && tools.tool == .hand) { focused = false }
    }

    /// How much of the page's bottom the bar of tools takes, or what stands in its place.
    private func foot(_ notebook: Notebook) -> CGFloat {
        guard !focused, dock == .bottom else { return 0 }
        if notebook.readOnly == true || notebook.textOnly == true { return Size.control + Space.s2 }
        return systemTools || notebook.livePages.isEmpty ? 0 : barHeight + ToolBarLayout.margin
    }

    private func isNight(_ notebook: Notebook) -> Bool { notebook.night ?? followedNight }
    private var followedNight: Bool { pageNight && look == .dark }

    /// The notebook keeps a choice of its own only while it differs from what the settings give it.
    private func setNight(_ on: Bool, _ notebook: Notebook) {
        store.setNight(on == followedNight ? nil : on, in: notebook.id)
    }

    private func addPage(to notebook: Notebook, after page: UUID?, size: (sheet: PaperSize, sideways: Bool)? = nil, style: PageStyle? = nil) {
        canvas.view?.flush() // the ink goes to disk in the layout it was drawn in
        if let added = store.addPage(to: notebook.id, after: page, size: size, style: style) {
            canvas.view?.scroll(to: added, animated: true)
        }
    }

    // MARK: The keyboard

    /// Something stands over the notebook, and the keys are its own.
    private var covered: Bool { managing || historyOpen || settingsOpen || paperOpen || contentsOpen || export != nil || recordings.list || renaming.notebook != nil }

    private func answer(_ key: KeyAsk) {
        guard let notebook = store.notebook(notebookID) else { return }
        let page = currentPage ?? notebook.livePages.first?.id
        switch key {
        case .settings: settingsOpen = true
        case .find: openFind()
        // With nothing looked for yet, the key opens the search.
        case .findNext: if find.isOpen { find.step(1) } else { openFind() }
        case .findPrevious: if find.isOpen { find.step(-1) } else { openFind() }
        case .newPage: if notebook.readOnly != true { addPage(to: notebook, after: page) }
        case .nextPage: canvas.view?.turn(1)
        case .previousPage: canvas.view?.turn(-1)
        case .firstPage: canvas.view?.jump(toEnd: false)
        case .lastPage: canvas.view?.jump(toEnd: true)
        case .manager: managing = true
        case .zoomIn: canvas.view?.zoom(up: true)
        case .zoomOut: canvas.view?.zoom(up: false)
        case .fit: canvas.view?.zoom(to: 1)
        case .focus: focused.toggle()
        case .share:
            if let page {
                canvas.view?.flush() // the export reads the ink from disk
                export = ExportRequest(notebooks: [notebookID], page: page)
            }
        case .print: startPrinting()
        case .library: dismiss()
        case .switcher: place.onList()
        case .tool, .lastTool, .eraser, .colour, .nextColour, .previousColour, .width: tools.answer(key)
        case .newNotebook: newNotebook()
        case .choosePage, .newWindow: break // the library's, and the menu's own
        }
    }

    private func startPrinting() {
        canvas.view?.flush() // the pages are read from disk
        printing = true
    }

    private func openFind() {
        focused = false // the bar of the search is one of the bars
        find.open()
    }

    private func closeFind() {
        find.close()
        canvas.view?.showTools() // the keyboard was the field's
    }

    /// The screenshot script names the screen it wants (`Launch.sample`).
    private func showSampleScreen(_ pages: [Page]) async {
        guard let screen = Launch.sample, screen != "notebook" else { return }
        try? await Task.sleep(for: .seconds(1)) // the canvas has its size by now
        switch screen {
        case "bookmarks": stripOpen = true // two pages wear a ribbon
        case "things-strip", "figures-strip", "forms": stripOpen = true
        case "figures-open": canvas.view?.things.setAllTapes(open: true)
        // The page that waits at the notebook's end, with the papers at its foot.
        case "empty-row": if let last = store.notebook(notebookID)?.livePages.last { canvas.view?.scroll(to: last.id, animated: false) }
        case _ where screen.hasPrefix("diary-"):
            if let page = pages.first(where: { $0.form == Launch.diaryPage(screen)?.form }) { canvas.view?.scroll(to: page.id, animated: false) }
        case "things-mode": canvas.objects.mode = .objects
        case "things-picture", "things-half", "things-note", "things-text", "things-crop",
             "figures-chosen", "figures-half", "figures-line", "figures-tape":
            guard let page = pages.first?.id, let things = canvas.view?.things,
                  let element = Launch.thing(screen, among: things.elements(on: page)) else { return }
            things.choose(element, on: page)
            if screen == "things-text" { things.perform(.edit) }
            if screen == "things-crop" { things.perform(.crop) }
        case _ where screen.hasPrefix("figures-lasso") || screen.hasPrefix("lasso-"):
            guard let view = canvas.view, let page = currentPage ?? pages.first?.id else { return }
            showChoice(screen, view, view.lasso.origin(of: page), page)
        case "strip":
            stripOpen = true
            // As after a tap on the first page in the strip: a way back to the page left.
            if let first = pages.first?.id {
                jump.jump(from: currentPage ?? store.notebook(notebookID)?.lastPage, to: first)
                canvas.view?.scroll(to: first, animated: false)
            }
        case "manager": managing = true
        case "history":
            await Launch.seedVersions(store, of: notebookID)
            historyOpen = true
        case "find", "find-none":
            find.query = screen == "find" ? "מחיר" : "אינטגרל"
            openFind()
            stripOpen = true
        case "contents": contentsOpen = true
        case "paper": paperOpen = true
        case "focus": focused = true
        case "showing": Showing.shared.begin(on: Launch.audience)
        case "night": store.setNight(true, in: notebookID)
        case "reading": store.setReadOnly(true, in: notebookID)
        case "words-only": store.setTextOnly(true, in: notebookID)
        case "tools-more": open.more = true
        case "window", "window-half", "window-right", "window-on":
            guard let view = canvas.view else { return }
            canvas.writing.open(on: view)
            if screen == "window-right" { canvas.writing.turn() }
            if screen == "window-on" { canvas.writing.newLine(); canvas.writing.advance() }
        // As after a squeeze of the pencil over the page.
        case "tools-palette": canvas.view?.pencilAsked(.palette, at: CGPoint(x: 420, y: 320))
        case _ where screen.hasPrefix("words"):
            let page = Launch.wordsPage(screen)
            guard let view = canvas.view, pages.indices.contains(page) else { return }
            if page > 0 { view.scroll(to: pages[page].id, animated: false) }
            if ["words-text", "words-half", "words-cell", "words-code", "words-graph"].contains(screen),
               let element = Launch.words(screen, among: view.things.elements(on: pages[page].id)) {
                view.things.choose(element, on: pages[page].id)
                view.things.perform(.edit)
            }
            if screen == "words-formula" { canvas.objects.ask(.formula("\\frac{a - P}{b} = \\sqrt{x}")) }
            if screen == "words-table" { canvas.objects.ask(.table) }
            if screen == "words-hand" { canvas.objects.ask(.handwriting) }
        case _ where screen.hasPrefix("media"):
            if let view = canvas.view, let page = pages.first?.id { Launch.showMedia(screen, view, canvas.objects, on: page) }
        case _ where screen.hasPrefix("ruler-"):
            Launch.showRuler(screen, on: pages.first?.id, canvas, tools, open: $open)
            if screen == "ruler-order" { settingsOpen = true }
        case _ where screen.hasPrefix("sound-"): recordings = await Launch.showSound(screen, sound, in: notebookID)
        default:
            // "tools-highlighter": that tool in hand, with its choices open.
            if screen.hasPrefix("tools-"), let kind = ToolKind(rawValue: String(screen.dropFirst(6))) {
                tools.tap(kind)
                open.options = tools.hand
            }
            // "hand-eraser": that tool in hand, and nothing open.
            if screen.hasPrefix("hand-"), let kind = ToolKind(rawValue: String(screen.dropFirst(5))) { tools.tap(kind) }
        }
    }

    /// Taking hold of what is on the page, as a picture of it needs: places are on the page, at `origin`.
    private func showChoice(_ screen: String, _ view: NotebookCanvasView, _ origin: CGPoint, _ page: UUID) {
        func on(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x + origin.x, y: y + origin.y) }
        func content(_ place: CGPoint) -> CGPoint { CGPoint(x: place.x * view.things.zoom, y: place.y * view.things.zoom) }
        func round(_ box: CGRect) -> [CGPoint] {
            stride(from: 0.2, to: 6.2, by: 0.1).map { CGPoint(x: box.midX + cos($0) * box.width / 2, y: box.midY + sin($0) * box.height / 2) }
        }
        switch screen {
        case "lasso-fill":
            tools.tap(.highlighter)
            _ = view.fill(at: on(700, 460))
        case "lasso-eraser":
            tools.tap(.eraser)
            tools.style.eraser = .part
            view.eraser.follow(content(on(600, 400)))
        case "figures-lasso-points":
            guard let figure = view.things.elements(on: page).first(where: { $0.shape?.form == .star }) else { return }
            view.things.choose(figure, on: page)
            view.things.perform(.points)
        case "figures-lasso-loop":
            tools.tap(.lasso)
            let way = round(CGRect(x: 60, y: 60, width: 420, height: 300)).map { content(on($0.x, $0.y)) }
            view.lasso.start([way[0]])
            view.lasso.go(on: way)
        default:
            tools.tap(.lasso)
            // Everything around the lower figures and the writing; on the lecture, two lines of ink.
            view.lasso.take(round(screen == "lasso-ink" ? CGRect(x: 380, y: 280, width: 370, height: 130) : CGRect(x: 40, y: 360, width: 700, height: 330)), on: page)
        }
    }

    /// Pictures that are read before they are on the page.
    private var arriving: some View {
        HStack(spacing: Space.s2) {
            ProgressView()
            Text("מוסיפים תמונות…").font(.app(.label)).foregroundStyle(Color.text)
        }
        .padding(.horizontal, Space.s4)
        .frame(height: Size.control)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.surface))
        .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
        .modifier(Lifted())
    }

    /// After a jump through the strip: one tap back to where the student was.
    @ViewBuilder private func wayBack(_ pages: [Page]) -> some View {
        if let origin = jump.origin, let index = pages.firstIndex(where: { $0.id == origin }) {
            Button {
                jump = JumpBack()
                canvas.view?.scroll(to: origin, animated: true)
            } label: {
                HStack(spacing: Space.s2) {
                    Image(systemName: "arrow.backward").font(.iconSmall).foregroundStyle(Color.text2)
                    Text("חזרה לעמוד \(index + 1)")
                }
                    .font(.app(.label, .medium))
                    .foregroundStyle(Color.text)
                    .monospacedDigit()
                    .padding(.horizontal, Space.s4)
                    .frame(height: Size.control)
                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.surface))
                    .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
                    .modifier(Lifted())
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("notebook.wayBack")
        }
    }
}

private extension PageBar.Key {
    var title: String {
        switch self {
        case .pages: "דפים"
        case .addPage: "עמוד חדש"
        case .paper: "נייר"
        case .share: "שיתוף"
        }
    }

    var icon: String {
        switch self {
        case .pages: "square.grid.2x2"
        case .addPage: "doc.badge.plus"
        case .paper: "doc.text"
        case .share: "square.and.arrow.up"
        }
    }

    /// Nothing to choose paper for or to share in a notebook with no page.
    var needsPage: Bool { self == .paper || self == .share }

    /// Not for a notebook that is only read.
    var changes: Bool { self == .paper || self == .addPage }
}

/// What says that the notebook may need another empty page at its end.
private struct Ending: Equatable {
    let last: Page?
    let importing: PDFImportJob.State?
}

/// A box of the bar, on the ground around the page.
struct BarBox: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(height: Size.control)
            .padding(.horizontal, Space.s1)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.surface))
            .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
    }
}

/// A key of the bar: a picture in a square of 44 points. The one that is on, as the pages key
/// is while the strip is open, stands on a step of the surface.
struct BarKeyLook: ViewModifier {
    var on = false

    func body(content: Content) -> some View {
        content
            .font(.iconBar)
            .foregroundStyle(on ? Color.text : Color.text2)
            .frame(width: Size.control, height: Size.control)
            // On: a step of the surface behind the picture.
            .background {
                if on { RoundedRectangle(cornerRadius: Radius.small).fill(Color.field).padding(Space.s1) }
            }
            .contentShape(Rectangle())
    }
}

struct BarKey: View {
    let title: String
    let icon: String
    var on = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: String, _ icon: String, on: Bool = false, action: @escaping () -> Void) {
        (self.title, self.icon, self.on, self.action) = (title, icon, on, action)
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .labelStyle(.iconOnly)
                .modifier(BarKeyLook(on: on))
                .opacity(isEnabled ? 1 : 0.35)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct ExportFile: Identifiable {
    let url: URL
    var id: URL { url }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
