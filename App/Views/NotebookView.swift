import SwiftUI

struct NotebookView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(\.dismiss) private var dismiss
    @Environment(SoundDesk.self) private var sound: SoundDesk?
    @Environment(SederDesk.self) private var seder: SederDesk?
    let notebookID: UUID
    private let place: NotebookPlace
    /// Told when only the page is left, and when the bars come back.
    private let onFocus: (Bool) -> Void
    private let newNotebook: () -> Void
    private let openNotebook: (UUID, UUID?) -> Void
    /// The page the student is on, as the canvas reports it: a moment after it opened, and at each change.
    @State private var currentPage: UUID?
    @State private var canvas = CanvasHandle()
    @State private var export: ExportRequest?
    @State private var stripOpen = false
    /// Pages from a file, a scan or a template were asked for.
    @State private var bringing: BringPages.Source?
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
    @State private var timerOpen = false
    @State private var studyRoom = StudyCardRoom()
    /// The writing tools as this notebook left them.
    @State private var tools: ToolState
    /// What stands open in the box of tools.
    @State private var open = ToolBarOpen()
    /// What of the recordings stands open.
    @State private var recordings = RecordingOpen()
    /// Where the student left the box of tools.
    @AppStorage(ToolBarDock.key) private var kept = ToolBarDock.top
    /// Apple's tray of tools in the place of the app's bar.
    @AppStorage(InputSettings.systemTools) private var systemTools = false
    /// One page at a time, for a notebook with no choice of its own.
    @AppStorage(InputSettings.onePage) private var onePage = false

    /// Light pages are shown dark while the app is dark, for a notebook with no choice of its own.
    @AppStorage(InputSettings.pageNight) private var pageNight = true
    @Environment(\.colorScheme) private var look
    /// The thing to try on the first page after the opening that the student is at; 0 for none.
    @AppStorage(Tries.key, store: Launch.toolDefaults) private var trying = 0
    @AppStorage(InputSettings.pageCounter) private var countsPages = true
    /// What just happened, over the page for a few seconds.
    @State private var passing: String?

    /// How wide this notebook is on the screen: the whole window, or its side of it.
    @State private var width: CGFloat = 0

    /// The search in this notebook.
    @State private var find: FindSession

    /// `finding`: the words of the search in the library the notebook was opened from.
    /// `newNotebook`: makes a notebook and opens it instead of this one. `openNotebook`: opens one
    /// there is, at one of its pages or where it was left.
    init(notebookID: UUID, finding: String = "", place: NotebookPlace = NotebookPlace(), onFocus: @escaping (Bool) -> Void = { _ in },
         newNotebook: @escaping () -> Void = {}, openNotebook: @escaping (UUID, UUID?) -> Void = { _, _ in }) {
        (self.notebookID, self.newNotebook, self.openNotebook) = (notebookID, newNotebook, openNotebook)
        (self.place, self.onFocus) = (place, onFocus)
        _currentPage = State(initialValue: place.page)
        _find = State(initialValue: FindSession(query: finding))
        _tools = State(initialValue: ToolState.held(defaults: Launch.toolDefaults, notebook: notebookID))
    }

    var body: some View {
        if let notebook = store.notebook(notebookID) {
            let pages = notebook.livePages
            let index = notebook.place(of: currentPage, among: pages)
            let page = pages.indices.contains(index) ? pages[index] : nil
            VStack(spacing: 0) {
                // The strip is first: at the side where a right-to-left page starts.
                HStack(spacing: 0) {
                    if stripOpen {
                        HStack(spacing: 0) {
                            PageStrip(notebookID: notebook.id, pages: notebook.ownPages, current: page?.id,
                                      canvas: canvas, jump: $jump, find: find, openContents: { contentsOpen = true }) { managing = true }
                                .frame(width: PageLayout.stripWidth(in: width))
                            Color.hair.frame(width: Size.hair).ignoresSafeArea(edges: .bottom)
                        }
                        .background(Color.side.ignoresSafeArea())
                        .transition(.move(edge: .leading).lettingGo)
                    }
                    GeometryReader { area in
                        pageArea(notebook, pages: pages, index: index, page: page, area: area.size)
                    }
                    // The strip slides in over the page, which takes its new width at once: it is not
                    // drawn again at every width on the way.
                    .transaction(value: stripOpen) { $0.animation = nil }
                    .zIndex(-1)
                    if let sound, recordings.words, !notebook.isBoard, !focused {
                        Color.hair.frame(width: Size.hair).ignoresSafeArea(edges: .bottom)
                        TranscriptPanel(desk: sound, notebookID: notebook.id, canvas: canvas, page: currentPage) { recordings.words = false }
                            .frame(width: min(Size.transcript, width * 0.45))
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            // The screenshot script: the notebook as in a window half an iPad wide.
            .frame(maxWidth: ["board-half", "tools-half", "tools-more", "things-half", "figures-half", "figures-lasso-half", "sound-half", "window-half", "words-half", "media-half", "media-stickers-half", "ruler-measure-half", "ruler-bar-left-half", "typed-half", "beside-half", "platform-assign-solve-half"].contains(Launch.sample) ? 590 : .infinity)
            // What shows between two pages, and past the last.
            .background(Color.desk.ignoresSafeArea())
            .overlay {
                if focused, canvas.objects.doing != .typing, canvas.objects.mode == .ink { focusTools(notebook) }
            }
            // The screenshot script: what an audience sees, in a corner of the screen itself.
            .overlay(alignment: .bottomLeading) {
                if Launch.sample == "showing" { AudienceSample().frame(width: 480, height: 270).padding(.bottom, Size.transcript) }
            }
            .modifier(RecordingScreens(desk: sound, notebookID: notebook.id, canvas: canvas, open: $recordings))
            .modifier(OnBoard(notebook: notebook, tools: tools, canvas: canvas, covered: covered))
            .modifier(Finding(find: find, notebook: notebook, page: pages.indices.contains(index) ? pages[index].id : nil, canvas: canvas,
                              heard: sound?.recorder.isOn == false) { recording, second in
                // Its words are what was looked for, so they open too, for this time only.
                recordings.words = true
                sound?.shelf.open(notebookID)
                await sound?.play(recording, in: notebookID, at: second, playing: false)
            })
            // The keys are for the side in use, and there may be two.
            .background {
                if place.isActive {
                    Color.clear.focusedSceneValue(\.notebookKeys, covered ? nil : KeyAnswer(notebook: notebookID, side: place.side) { answer($0) })
                        // A recording began or ended, by whatever key: felt once, where the hand is.
                        .felt(.success, sound?.recorder.isOn) { $0 != nil && $1 != nil }
                    // The key that records is a menu too, and a menu takes no shortcut of its own.
                    if let sound, !covered {
                        Button("") { Task { await sound.record(in: notebookID) } }.keyboardShortcut("r").opacity(0).accessibilityHidden(true)
                    }
                }
            }
            .onChange(of: place.isActive) { _, active in
                if active, !covered { canvas.view?.comeForward() }
            }
            // Over the box of tools, when it lies at the bottom.
            .overlay(alignment: .bottom) {
                if !managing, place.isActive {
                    UndoToast(before: { canvas.view?.flush() })
                        .padding(.bottom, Space.s4 + foot(notebook))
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
            // The name of a locked notebook is told to no one.
            .userActivity(Doorway.open, isActive: place.isActive && !store.hasLock(notebook)) { Doorway.tell(notebook, in: $0) }
            // The bar is the screen's own: the way home is its first key.
            .toolbar(.hidden, for: .navigationBar)
            .modifier(RenameAlert(renaming: $renaming))
            .modifier(PictureSources(objects: canvas.objects))
            .modifier(BringPages(notebookID: notebook.id, page: page, canvas: canvas, asked: $bringing))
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
            .onChange(of: canvas.objects.mode) { _, mode in if mode == .text { tell(.text) } }
            .onChange(of: tools.returns) { tell(.return) }
            .onChange(of: tools.scribbles) { tell(.scribble) }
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
            .sheet(isPresented: $timerOpen, onDismiss: { canvas.view?.showTools() }) {
                StudySheet(isNarrow: width < 600).presented(with: store, thumbnails)
            }
            .fullScreenCover(isPresented: $managing, onDismiss: { canvas.view?.showTools() }) {
                // The screenshot script shows it with two pages chosen.
                PageManager(notebookID: notebook.id, canvas: canvas,
                            chosen: Launch.sample == "manager" ? Set(pages.dropFirst().prefix(2).map(\.id)) : [])
                    .presented(with: store, thumbnails)
            }
            .onChange(of: paperOpen) { _, open in
                if open { paperBefore = notebook.pages } else { store.offerPaperBack(to: paperBefore, in: notebook.id) }
            }
            .fullScreenCover(isPresented: $historyOpen, onDismiss: { canvas.view?.showTools() }) {
                HistoryScreen(notebookID: notebook.id) { openNotebook($0, nil) }.presented(with: store, thumbnails)
            }
            .modifier(KeepsHistory(notebookID: notebook.id) { canvas.view?.flush() })
            .modifier(Prints(notebookID: notebook.id, asked: $printing) { canvas.view?.showTools() })
            .onChange(of: paperOpen || contentsOpen) { _, open in
                if !open { canvas.view?.showTools() }
            }
        } else {
            ContentUnavailableView("המחברת לא נמצאה", icon: "questionmark.folder")
        }
    }

    /// The answer is a choice in the settings like any other, and is not asked for again.
    private func whatWrites(_ finger: Bool) {
        UserDefaults.standard.set(finger, forKey: InputSettings.fingerDraws)
        canvas.asksWhatWrites = false
        canvas.view?.showTools()
        if finger { passing = "עכשיו גם האצבע כותבת. גוללים בשתי אצבעות." }
    }

    private func tell(_ tip: Tip) { if let words = tip.first() { passing = words } }

    /// Goes where letters on the page lead: to a page here, with a way back, or to another notebook.
    private func follow(_ link: NotebookLink) {
        if let trouble = link.trouble(among: store.liveNotebooks) { return canvas.objects.trouble = trouble }
        guard link.notebook == notebookID else { return openNotebook(link.notebook, link.page) }
        guard let page = link.page ?? store.notebook(notebookID)?.livePages.first?.id else { return }
        jump.jump(from: currentPage, to: page)
        canvas.view?.scroll(to: page, animated: true)
    }

    // MARK: The page and what floats over it

    /// The page runs from edge to edge, and everything else floats over it: the way back and a capsule
    /// of keys at its top corners, the box of tools between them or at the side it was dragged to, and
    /// under them what has something to say.
    private func pageArea(_ notebook: Notebook, pages: [Page], index: Int, page: Page?, area: CGSize) -> some View {
        let dock = kept.standing(in: area.width)
        let reading = notebook.readOnly == true, textOnly = notebook.textOnly == true
        let toolsShown = !focused && !systemTools && !pages.isEmpty && !reading && !textOnly
        // While a text is typed its own bar lies over the keyboard, in the place of a box at the bottom.
        let typing = canvas.objects.doing == .typing
        let boxShown = toolsShown && !(typing && dock == .bottom)
        // Another screen over the page puts Apple's tray away: it floats over every
        // screen, and would lie on that screen's own keys.
        let trayAway = managing || historyOpen || settingsOpen || timerOpen || export != nil || recordings.list
        let fresh = toolsShown && !typing && canvas.objects.mode == .ink && !canvas.writing.isOpen
            && FreshPage.isFresh(notebook, wrote: canvas.canUndo, in: store)
        return ZStack {
            NotebookCanvas(store: store, notebookID: notebook.id, tools: tools, pages: pages, handle: canvas, startAt: place.page, sight: place.sight,
                           focused: focused || trayAway || reading || textOnly, onePage: !notebook.isBoard && (notebook.onePage ?? onePage), night: isNight(notebook), reading: reading,
                           bar: toolsShown ? dock : nil, bars: !focused, searchHeight: find.isOpen && !focused ? find.height : 0, name: isNamed(notebook) ? notebook.title : nil, onName: { renaming = Renaming(notebook) }, onFocusTap: { focused.toggle() },
                           onNight: { setNight(!isNight(notebook), notebook) },
                           onPencilOptions: {
                               // In focus there is no box to open them in.
                               guard boxShown else { return false }
                               open.showOptions(in: tools)
                               return open.options != nil
                           }, onSight: place.onSight) {
                // The window keeps the page the student went to. The one it opened on is not: a diary
                // opens on today, also when the window comes back to it tomorrow.
                if currentPage != nil { place.onPage($0) }
                currentPage = $0
                jump.pageChanged(to: $0)
            }
            .id(notebook.id)
            .onAppear { canvas.objects.goTo = { follow($0) } }
            .onDisappear { canvas.objects.goTo = { _ in } } // it holds this screen
            .ignoresSafeArea()
            // Beside a box that stands upright at a side.
            .padding(toolsShown ? dock.beside : EdgeInsets())
            .overlay {
                if pages.isEmpty {
                    ContentUnavailableView {
                        Label("אין כאן דפים", icon: "doc")
                    } actions: {
                        Button("דף חדש") { addPage(to: notebook, after: nil) }
                            .buttonStyle(KeyStyle(filled: true))
                            .accessibilityIdentifier("notebook.firstPage")
                    }
                }
            }
            if textOnly {
                TextOnly(notebook: notebook, page: currentPage) { page in
                    store.setTextOnly(false, in: notebook.id)
                    canvas.view?.scroll(to: page, animated: false)
                }
                .padding(.top, focused ? 0 : ToolBarLayout.top)
            }
            // Under everything else that lies over the page: the tools are never covered by it.
            StudyCard(place: studyPlace(notebook, dock: boxShown ? dock : nil, typing: typing, fresh: fresh, tries: toolsShown && trying > (fresh ? 1 : 0)),
                      room: studyRoom, isHere: place.isActive)
            if boxShown, dock != .top {
                toolBox(notebook, dock: dock, area: area)
                    .padding(ToolBarLayout.margin)
                    .padding(.top, dock.isSide ? ToolBarLayout.top - ToolBarLayout.margin : 0)
                    // One at the bottom stands on the writing window.
                    .padding(.bottom, canvas.writing.isOpen ? canvas.writing.height + Size.field : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: dock.alignment)
                    .transition(.opacity.lettingGo)
            }
            VStack(spacing: Space.s2) {
                if !focused {
                    topRow(notebook, pages: pages, index: index, page: page, dock: dock, area: area, boxShown: boxShown, writes: !reading && !textOnly)
                        .zIndex(1) // the choices of a tool open over what is said under it
                }
                notices(notebook, pages: pages, page: page, toolsLeft: boxShown && dock == .left)
            }
            .padding(.top, ToolBarLayout.margin)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { studyRoom.above = $0 }
            .frame(maxHeight: .infinity, alignment: .top)
            if typing {
                TextBar(objects: canvas.objects)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.move(edge: .bottom).combined(with: .opacity).lettingGo)
            } else if canvas.objects.mode == .objects {
                ModeBar(objects: canvas.objects)
                    .padding(.bottom, boxShown && dock == .bottom ? ToolBarLayout.top : 0)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity.lettingGo)
            }
            MeasurePanel(tools: tools, canvas: canvas, top: focused ? 0 : ToolBarLayout.top)
            if trying > (fresh ? 1 : 0), toolsShown, !typing, canvas.objects.mode == .ink, !canvas.writing.isOpen, place.isActive {
                TriesBox(canvas: canvas, tools: tools, things: pages.reduce(0) { $0 + ($1.elementsRevision ?? 0) },
                         top: ToolBarLayout.top + Space.s2, bottom: Space.s4 + foot(notebook), at: $trying)
                    .transition(Motion.opens(from: .bottom).lettingGo)
            } else if fresh, let page {
                FreshPage(notebookID: notebook.id, page: page) { bringing = $0 }
                    .padding(.bottom, Space.s4 + foot(notebook))
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(Motion.opens(from: .bottom).lettingGo)
            } else if countsPages, !notebook.isBoard, !typing, !focused, !canvas.writing.isOpen, !textOnly, page != nil {
                PageCounter(page: index + 1, count: max(notebook.pageCount, index + 1), last: pages.count,
                            size: PageCounter.size(canvas.zoom, fit: canvas.view?.fit ?? 0), toWidth: { canvas.view?.zoom(to: 1) }) { number in
                    guard pages.indices.contains(number - 1) else { return }
                    let page = pages[number - 1].id
                    // Far from here: with a way back, as from the strip.
                    if abs(number - 1 - index) > 1 { jump.jump(from: currentPage, to: page) }
                    canvas.view?.scroll(to: page, animated: true)
                }
                .padding(.bottom, Space.s4 + foot(notebook))
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            if canvas.writing.isOpen {
                WritingWindowView(writing: canvas.writing, rulerOn: canvas.rulerOn)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(.move(edge: .bottom).lettingGo)
            }
        }
        .animation(Motion.calm, value: typing)
        .animation(Motion.calm, value: fresh)
    }

    /// The notebook's name stands at the head of its first page, and scrolls with it.
    private func isNamed(_ notebook: Notebook) -> Bool {
        !focused && !notebook.isBoard && !(notebook.onePage ?? onePage) && notebook.textOnly != true && !notebook.livePages.isEmpty
    }

    /// The way back in a circle, the box of tools, and the capsule with the rest.
    private func topRow(_ notebook: Notebook, pages: [Page], index: Int, page: Page?, dock: ToolBarDock, area: CGSize, boxShown: Bool, writes: Bool) -> some View {
        // Where the key to a second notebook has no room it is in the menu.
        let boxAtTop = boxShown && dock == .top
        var left = area // of the top, when an assignment's own key stands there
        if notebook.handIn != nil { left.width -= Size.handInKey }
        let beside = OpenNotebooks.keyFits(in: left, box: boxAtTop ? (tools.shown().count, adding(to: notebook).count) : nil) ? place.beside : nil
        let room = beside == nil ? left : OpenNotebooks.beside(theKeyIn: left)
        return HStack(alignment: .top, spacing: ToolBarLayout.edge) {
            HStack(spacing: 0) {
                Button { dismiss() } label: {
                    Image(icon: "chevron.backward").font(.iconBar).foregroundStyle(Color.icon)
                        .frame(width: ToolBarLayout.height, height: ToolBarLayout.height)
                        .contentShape(Circle())
                }
                .buttonStyle(PressStyle(isKey: true))
                .accessibilityLabel("הספרייה")
                .accessibilityIdentifier("notebook.home")
                if let beside {
                    BarKey(NotebookPlace.Beside.title, beside.icon, action: beside.ask)
                        .accessibilityHint("בחירת המחברת השנייה")
                        .accessibilityIdentifier("notebook.beside")
                }
                // On a board, and with one page at a time, there is no head of the first page for the name:
                // it stands here where there is room, and a tap gives the notebook another.
                if !isNamed(notebook), ToolBarLayout.named(in: room.width, beside: boxAtTop ? boxLayout(notebook, dock: dock, area: room).length : 0) {
                    Button { renaming = Renaming(notebook) } label: {
                        Text(notebook.title)
                            .font(.app(.label, .medium))
                            .foregroundStyle(Color.text)
                            .lineLimit(1)
                            .padding(.trailing, Space.s4)
                            .frame(height: ToolBarLayout.height)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityHint("שינוי שם")
                    .accessibilityIdentifier("notebook.name")
                }
            }
            .modifier(FloatBox(corner: ToolBarLayout.height / 2))
            if boxAtTop {
                toolBox(notebook, dock: dock, area: area, room: room)
            } else if !writes {
                NotWriting(title: notebook.textOnly == true ? "רק טקסט" : "קריאה בלבד", icon: notebook.textOnly == true ? "text.alignright" : "book") {
                    store.setTextOnly(false, in: notebook.id)
                    store.setReadOnly(false, in: notebook.id)
                }
            }
            Spacer(minLength: 0)
            capsule(notebook, pages: pages, index: index, page: page, whole: area.width >= ToolBarLayout.narrow, beside: beside == nil ? place.beside : nil)
        }
        .padding(.horizontal, ToolBarLayout.edge)
    }

    /// `room`: what of the area the keys beside the box leave it, when it is less.
    private func toolBox(_ notebook: Notebook, dock: ToolBarDock, area: CGSize, room: CGSize? = nil) -> some View {
        let adding = adding(to: notebook)
        return ToolBar(tools: tools, canvas: canvas, layout: boxLayout(notebook, dock: dock, area: room ?? area),
                       dock: Binding(get: { dock }, set: { kept = $0 }), open: $open, area: area, notebookID: notebook.id, adding: adding, sound: sound) { recordings.list = true }
    }

    private func boxLayout(_ notebook: Notebook, dock: ToolBarDock, area: CGSize) -> ToolBarLayout {
        ToolBarLayout(dock: dock, size: area, tools: tools.shown().count, adding: adding(to: notebook).count)
    }

    /// The keys that put something on the page. What plays is there when there is something to play.
    private func adding(to notebook: Notebook) -> [BarItem] {
        guard let sound else { return [.text, .insert] }
        let plays = sound.player.notebook == notebook.id || PlayKey.last(of: notebook.id, on: sound) != nil
        return [.text, .insert, .record] + (plays ? [.play] : [])
    }

    /// Undo and redo, everything that is asked for less behind one key, and the pages. `beside`: the
    /// way to a second notebook, when it has no key of its own.
    private func capsule(_ notebook: Notebook, pages: [Page], index: Int, page: Page?, whole: Bool, beside: NotebookPlace.Beside?) -> some View {
        HStack(spacing: 0) {
            if notebook.handIn != nil { HandInKey { handIn(notebook) } }
            GlyphKey(ToolWords.undo, .undo) {
                canvas.view?.undo()
                if trying == 0 { tell(.undo) } // the box on the page tells it
            }
                .disabled(!canvas.canUndo)
                .accessibilityIdentifier("tools.undo")
            if whole {
                GlyphKey(ToolWords.redo, .redo) { canvas.view?.redo() }
                    .disabled(!canvas.canRedo)
                    .accessibilityIdentifier("tools.redo")
            }
            Menu { more(notebook, pages: pages, index: index, page: page, whole: whole, beside: beside) } label: {
                GlyphView(glyph: .more).modifier(BarPlace())
            }
            .menuOrder(.fixed)
            .menuStyle(.button)
            .buttonStyle(PressStyle(isKey: true))
            .accessibilityLabel(ToolWords.more)
            .accessibilityIdentifier("notebook.more")
            // What it opens points at it. One view has one popover.
            .background { Color.clear.popover(isPresented: $contentsOpen) { contents(notebook) } }
            .background { Color.clear.popover(isPresented: $paperOpen) { if let page { paper(notebook, page: page) } } }
            if whole, !notebook.isBoard {
                GlyphKey("דפים", .pages, on: stripOpen) { toggleStrip() }
                    .accessibilityIdentifier("notebook.pages")
            }
        }
        .padding(.horizontal, ToolBarLayout.padding)
        .modifier(FloatBox(corner: ToolBarLayout.height / 2))
        .fixedSize()
    }

    private func contents(_ notebook: Notebook) -> some View {
        ContentsList(notebookID: notebook.id, canvas: canvas) { page in
            contentsOpen = false
            jump.jump(from: currentPage, to: page)
            canvas.view?.scroll(to: page, animated: true)
        }
        .presented(with: store, thumbnails)
    }

    private func paper(_ notebook: Notebook, page: Page) -> some View {
        PaperPopover(notebookID: notebook.id, pages: [page.id], onNewPage: { size, sideways in
            paperOpen = false
            addPage(to: notebook, after: page.id, size: (size, sideways))
        }, onTemplate: { style in
            paperOpen = false
            addPage(to: notebook, after: page.id, style: style)
        }, before: { canvas.view?.flush() })
            .presented(with: store, thumbnails)
    }

    /// What is asked for less, under the notebook's own name: its name, sending and finding, the page on
    /// screen, how the notebook is shown, and behind "עוד" what is needed once in a while.
    @ViewBuilder private func more(_ notebook: Notebook, pages: [Page], index: Int, page: Page?, whole: Bool, beside: NotebookPlace.Beside?) -> some View {
        let reads = notebook.readOnly == true
        Section(notebook.title) {
            if !whole {
                Button(ToolWords.redo, icon: "arrow.uturn.forward") { canvas.view?.redo() }.disabled(!canvas.canRedo)
                if !notebook.isBoard { Button("דפים", icon: "square.on.square") { toggleStrip() } }
            }
            Button("שינוי שם", icon: "pencil") { renaming = Renaming(notebook) }
            Button("שיתוף", icon: "square.and.arrow.up") { share(notebook, page: page) }.disabled(page == nil)
            Button(notebook.isBoard ? "חיפוש בלוח" : "חיפוש במחברת", icon: "magnifyingglass") { openFind() }
            if !notebook.isBoard { Button("תוכן וסימניות", icon: "list.bullet.indent") { contentsOpen = true } }
        }
        if !notebook.isBoard { Section { ofPages(notebook, page: page, reads: reads) } } // a board is one page with no edge
        Section {
            if let beside { Button(NotebookPlace.Beside.title, icon: beside.icon, action: beside.ask) }
            if let close = place.onClose { Button("סגירת המחברת הזאת", icon: "xmark", action: close) }
            Button("מעבר למחברת אחרת", icon: "rectangle.on.rectangle", action: place.onList)
            let night = Binding(get: { isNight(notebook) }, set: { setNight($0, notebook) })
            if notebook.isBoard {
                BoardMenu(notebook: notebook, canvas: canvas, night: night) { focused = true }
            } else {
                ViewMenu(notebook: notebook, canvas: canvas, night: night) { focused = true }
            }
            Button("שעון לימוד", icon: "timer") { showTimer() }
            Menu("עוד", icon: "ellipsis") { rare(notebook, page: page, reads: reads) }
        }
        Section { Button("הגדרות", icon: "gearshape") { settingsOpen = true } }
    }

    /// What is done to a notebook once in a while.
    @ViewBuilder private func rare(_ notebook: Notebook, page: Page?, reads: Bool) -> some View {
        Section {
            Button("הדפסה", icon: "printer") { startPrinting() }.disabled(page == nil)
            Button("היסטוריה", icon: "clock.arrow.circlepath") {
                canvas.view?.flush() // the version of now is read from disk
                historyOpen = true
            }
            if sound != nil { Button("הקלטות", icon: "waveform") { recordings.list = true } }
        }
        Section {
            Toggle(MeasureWords.title, icon: "ruler", isOn: Binding(get: { tools.measuring != nil }, set: { on in
                if on { canvas.measures.begin(with: tools) } else { tools.stopMeasuring() }
            }))
            Picker(ToolWords.place, selection: Binding(get: { kept }, set: { side in withAnimation(Motion.move) { kept = side } })) {
                ForEach([ToolBarDock.top, .bottom, .right, .left], id: \.self) { Text($0.moveName).tag($0) }
            }
            .pickerStyle(.menu)
            if store.canBecomeBoard(notebook.id) {
                Button("הפיכה ללוח", icon: Words.boardIcon) {
                    canvas.view?.flush() // a line that is not on disk yet keeps the notebook what it is
                    store.becomeBoard(notebook.id)
                }
            }
        }
        .disabled(reads)
        // Last, and by itself: not where a hand that meant something else lands.
        Section {
            let trash = Library.CardAction.trash
            Button(trash.title, icon: trash.icon, role: .destructive) { Self.trash(notebook.id, canvas: canvas, sound: sound, in: store) }
        }
    }

    /// To the trash from inside the notebook. What was written goes to disk first, a recording that
    /// is under way in it ends and is kept, and one that is heard falls silent. Where the window goes
    /// then is for what shows the notebooks: they are only the ones that are not in the trash.
    static func trash(_ id: UUID, canvas: CanvasHandle, sound: SoundDesk?, in store: NotebookStore) {
        canvas.view?.flush()
        if let sound {
            if sound.recorder.isOn, sound.recorder.notebook == id { sound.recorder.stop() }
            if sound.player.notebook == id { sound.player.close() }
        }
        store.trashNotebook(id)
    }

    /// What only a notebook of pages has.
    @ViewBuilder private func ofPages(_ notebook: Notebook, page: Page?, reads: Bool) -> some View {
        // The page on screen is marked to find again, or loses its mark.
        if let page {
            let key = Words.bookmark(on: page.isBookmarked)
            Button(key.title, icon: key.icon) { store.setBookmark(!page.isBookmarked, page: page.id, in: notebook.id) }
        }
        Button("עמוד חדש", icon: "doc.badge.plus") { addPage(to: notebook, after: page?.id) }.disabled(reads)
        Button("נייר", icon: "doc.text") { paperOpen = true }.disabled(reads || page == nil)
        Menu("הוספת דפים", icon: "square.and.arrow.down") {
            Button("מקובץ…", icon: "folder") { bringing = .file }
            if DocumentScanner.isSupported { Button("סריקה…", icon: "doc.viewfinder") { bringing = .scan } }
            Button("תבניות…", icon: "square.grid.2x2") { bringing = .template }.disabled(page == nil)
        }
        .disabled(reads)
    }

    /// Under the keys, over the page: what has something to say now, and nothing at any other time.
    private func notices(_ notebook: Notebook, pages: [Page], page: Page?, toolsLeft: Bool) -> some View {
        VStack(spacing: Space.s2) {
            if !focused {
                SaveChip().fixedSize()
                if let state = notebook.handInState, state.isBehind {
                    // Under the key it opens the same as, and in the middle where the tools stand on that side.
                    HandInChip(state: state) { handIn(notebook) }
                        .padding(.horizontal, ToolBarLayout.edge)
                        .frame(maxWidth: .infinity, alignment: toolsLeft ? .center : .trailing)
                }
            }
            if let seder {
                AskMark(desk: seder, canvas: canvas, isHidden: focused, ask: page?.ask)
                if !focused { HandKey(desk: seder, canvas: canvas, ask: page?.ask) }
            }
            if let sound {
                if sound.recorder.isOn { RecordingNow(desk: sound, notebookID: notebook.id, words: notebook.isBoard ? nil : $recordings.words).transition(.move(edge: .top).combined(with: .opacity).lettingGo) }
                RecordingRows(desk: sound, notebookID: notebook.id, open: $recordings, hasWords: !notebook.isBoard)
            }
            // Out of the key it is asked for from, over its left end.
            if find.isOpen && !focused { FindBar(find: find) { closeFind() }.transition(Motion.opens(from: .topLeading)) }
            // Slides are added in the middle of the notebook only after the ink is written.
            ImportBanner(notebookID: notebook.id) { canvas.view?.flush() }
                .animation(Motion.calm, value: store.imports[notebook.id]?.state)
            if canvas.objects.arriving > 0 { arriving.transition(Motion.opens(from: .top)) }
            if notebook.isBoard { BoardChips(canvas: canvas) }
            if !focused {
                ShowingKey(canvas: canvas)
                LowRoomChip().fixedSize()
            }
            if canvas.asksWhatWrites && !focused { WhatWrites(answer: whatWrites).transition(Motion.opens(from: .top)) }
            PassingWords(words: $passing)
            wayBack(pages)
        }
        .animation(Motion.move, value: sound?.recorder.isOn)
        .animation(Motion.move, value: find.isOpen)
        .animation(Motion.move, value: canvas.objects.arriving > 0)
        .animation(Motion.move, value: passing)
        .animation(Motion.move, value: canvas.asksWhatWrites)
        .animation(Motion.move, value: jump.origin)
    }

    private func toggleStrip() { withAnimation(Motion.move) { stripOpen.toggle() } }

    private func share(_ notebook: Notebook, page: Page?) {
        canvas.view?.flush() // the export reads the ink from disk
        export = ExportRequest(notebooks: [notebook.id], page: page.flatMap { $0.isWaiting ? nil : $0.id })
    }

    private func handIn(_ notebook: Notebook) {
        canvas.view?.flush() // the file is made of what is on disk
        export = ExportRequest(notebooks: [notebook.id], handIn: store.handInName(of: notebook, seder))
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

    /// How much of the page's bottom the box of tools takes.
    private func foot(_ notebook: Notebook) -> CGFloat {
        let atBottom = kept.standing(in: width - (stripOpen ? PageLayout.stripWidth(in: width) : 0)) == .bottom
        let writes = notebook.readOnly != true && notebook.textOnly != true && !systemTools && !notebook.livePages.isEmpty
        return !focused && atBottom && writes ? ToolBarLayout.top - ToolBarLayout.margin : 0
    }

    /// What lies over the page, for the card of the study timer to keep clear of.
    private func studyPlace(_ notebook: Notebook, dock: ToolBarDock?, typing: Bool, fresh: Bool, tries: Bool) -> StudyCardPlace {
        var room = StudyCardPlace(width: 0, dock: dock, isThick: open.options != nil, focused: focused)
        let standing = dock == .bottom ? ToolBarLayout.top : 0
        if typing {
            room.below = TextBar.height + 2 * TextBar.margin
        } else if canvas.writing.isOpen {
            room.below = canvas.writing.height + Size.field + standing
        } else if canvas.objects.mode == .objects {
            room.below = TextBar.height + 2 * ToolBarLayout.margin + standing
        } else {
            room.below = Space.s4 + foot(notebook) - StudyCardPlace.gap
            if systemTools, !focused, notebook.readOnly != true, notebook.textOnly != true { room.below = Size.appleTray }
            if tries {
                room.middle = Size.triesRoom
            } else if fresh {
                room.middle = Size.freshRoom
            } else if countsPages, !notebook.isBoard, !focused, notebook.textOnly != true {
                room.middle = Size.counterRoom // also while the number is hidden: the card does not move with it
            }
        }
        return room
    }

    /// Asked only here, on a tap: the screen of the notebook does not follow the time.
    private func showTimer() {
        let clock = StudyClock.shared
        if clock.timer == nil { timerOpen = true } else { clock.isOpen = true }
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
    private var covered: Bool { managing || historyOpen || settingsOpen || timerOpen || paperOpen || contentsOpen || export != nil || recordings.list || renaming.notebook != nil }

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
        case .manager: managing = !notebook.isBoard
        case .zoomIn: canvas.view?.zoom(up: true)
        case .zoomOut: canvas.view?.zoom(up: false)
        case .fit: if notebook.isBoard { canvas.view?.showAllAsked() } else { canvas.view?.zoom(to: 1) }
        case .focus: focused.toggle()
        case .share: if page != nil { share(notebook, page: notebook.livePages.first { $0.id == page }) }
        case .print: startPrinting()
        case .library: dismiss()
        case .switcher: place.onList()
        case .tool, .lastTool, .eraser, .colour, .nextColour, .previousColour, .width: tools.answer(key)
        case .insertText, .insertPicture, .insertFormula, .insertGraph:
            guard notebook.readOnly != true else { return }
            focused = false
            canvas.objects.answer(key)
        case .largerLetters, .smallerLetters: canvas.objects.answer(key)
        case .newNotebook: newNotebook()
        case .choosePage, .newWindow, .sort: break // the library's, and the menu's own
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
        case _ where screen.hasPrefix("board"):
            if let view = canvas.view, let page = pages.first?.id { await Launch.showBoard(screen, on: view, page: page) }
        case "things-strip", "figures-strip", "forms": stripOpen = true
        case "figures-open": canvas.view?.things.setAllTapes(open: true)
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
        case "platform-assign-sheet", "platform-assign-again", "platform-assign-marked", "platform-assign-trouble", "platform-assign-after":
            if let notebook = store.notebook(notebookID) { handIn(notebook) }
        case "history":
            await Launch.seedVersions(store, of: notebookID)
            historyOpen = true
        case "find", "find-none":
            find.query = screen == "find" ? "מחיר" : "אינטגרל"
            openFind()
            stripOpen = true
        case "find-kinds", "find-heard":
            Launch.seedHeard(sound, store, in: notebookID)
            find.query = "מחיר"
            openFind()
            try? await Task.sleep(for: .seconds(1)) // it was looked for by now
            if screen == "find-heard" { find.narrow(to: .heard) }
        case "contents": contentsOpen = true
        case "paper": paperOpen = true
        case "focus": focused = true
        case "timer-setup": timerOpen = true
        case "timer-open", "timer-break": StudyClock.shared.isOpen = true
        case "showing": Showing.shared.begin(on: Launch.audience)
        case "night": store.setNight(true, in: notebookID)
        case "reading": store.setReadOnly(true, in: notebookID)
        case "words-only": store.setTextOnly(true, in: notebookID)
        case "tools-more": open.page = 1
        case "try", "try-done": trying = 2
        case "window", "window-half", "window-right", "window-on":
            guard let view = canvas.view else { return }
            canvas.writing.open(on: view)
            if screen == "window-right" { canvas.writing.turn() }
            if screen == "window-on" { canvas.writing.newLine(); canvas.writing.advance() }
        // As after a squeeze of the pencil over the page.
        case "what-writes": canvas.asksWhatWrites = true
        case _ where screen.hasPrefix("tools-palette"):
            canvas.view?.pencilAsked(.palette, at: screen == "tools-palette-corner" ? CGPoint(x: 20, y: 700) : CGPoint(x: 420, y: 420))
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
        case _ where screen.hasPrefix("typed"):
            if let view = canvas.view, let page = pages.first?.id { await Launch.showTyping(screen, view, canvas.objects, tools, on: page) }
        case _ where screen.hasPrefix("ruler-"):
            Launch.showRuler(screen, on: pages.first?.id, canvas, tools, open: $open)
            if screen == "ruler-order" { settingsOpen = true }
        case _ where screen.hasPrefix("sound-"): recordings = await Launch.showSound(screen, sound, in: notebookID)
        default:
            // "tools-highlighter": that tool in hand, with its choices open.
            if screen.hasPrefix("tools-"), let kind = ToolKind(rawValue: String(screen.dropFirst(6))) {
                tools.tap(kind)
                open.options = tools.hand
                // "tools-top" and the ones after it show the row alone; the rest, all that is behind it.
                if screen != "tools-ballPen", kind != .lasso { open.panel = .all }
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
        .modifier(FloatBox())
    }

    /// After a jump through the strip: one tap back to where the student was.
    @ViewBuilder private func wayBack(_ pages: [Page]) -> some View {
        if let origin = jump.origin, let index = pages.firstIndex(where: { $0.id == origin }) {
            Button {
                jump = JumpBack()
                canvas.view?.scroll(to: origin, animated: true)
            } label: {
                HStack(spacing: Space.s2) {
                    Image(icon: "arrow.backward").font(.iconSmall).foregroundStyle(Color.text2)
                    Text("חזרה לעמוד \(index + 1)")
                }
                    .font(.app(.label, .medium))
                    .foregroundStyle(Color.text)
                    .monospacedDigit()
                    .padding(.horizontal, Space.s4)
                    .frame(height: Size.control)
                    .modifier(FloatBox())
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("notebook.wayBack")
            .transition(Motion.opens(from: .top))
        }
    }
}

/// A few keys in a box of their own over the page.
struct BarBox: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(height: Size.control)
            .padding(.horizontal, Space.s1)
            .modifier(FloatBox(corner: Size.control / 2))
    }
}

/// A key of a bar: a picture in a square of 44 points. The one that is on stands on a step of the
/// surface.
struct BarKeyLook: ViewModifier {
    var on = false

    func body(content: Content) -> some View {
        content
            .font(.iconBar)
            .foregroundStyle(on ? Color.iconOn : Color.icon)
            .frame(width: Size.control, height: Size.control)
            // On: a step of the surface behind the picture.
            .background {
                if on { RoundedRectangle(cornerRadius: Radius.key).fill(Color.field).padding(Space.s1) }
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
            Label(title, icon: icon)
                .labelStyle(.iconOnly)
                .modifier(BarKeyLook(on: on))
                .opacity(isEnabled ? 1 : 0.38)
        }
        .buttonStyle(PressStyle(isKey: true))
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
