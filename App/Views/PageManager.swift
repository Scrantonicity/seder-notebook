import SwiftUI
import UniformTypeIdentifiers

/// Every page of the notebook at once: choose pages, drag them to another place, and move
/// them to the trash, copy them, change their paper or export them.
struct PageManager: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(\.dismiss) private var dismiss
    let notebookID: UUID
    let canvas: CanvasHandle

    /// The pages chosen. A caller may open the screen with some already chosen.
    @State var chosen: Set<UUID> = []
    /// What undoes each change made here, the last one last.
    @State private var undo: [() -> Void] = []
    /// The page a drag started on, and the page it is over.
    @State private var dragged: UUID?
    @State private var target: UUID?
    @State private var paperOpen = false
    /// The pages' paper as it was when the paper choice opened.
    @State private var paperBefore: [Page] = []
    @State private var export: ExportRequest?
    /// What a page's menu asked of the templates.
    @State private var template: TemplateAsk?
    /// Pages chosen by their numbers.
    @State private var rangeOpen = false
    @State private var range = ""

    private var pages: [Page] { store.notebook(notebookID)?.livePages ?? [] }
    /// The chosen pages in the order they have in the notebook.
    private var chosenInOrder: [UUID] { pages.map(\.id).filter(chosen.contains) }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                grid
                    .padding(.horizontal, Space.s8)
                    .padding(.top, Space.s4)
                    .padding(.bottom, Space.steps(30)) // the last row clears the actions
            }
        }
        .background(Color.side.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            VStack(spacing: Space.s3) {
                UndoToast()
                actions
            }
            .padding(.bottom, Space.s6)
            .animation(Motion.calm, value: store.lastTrashed)
        }
        .sheet(item: $export) { ExportSheet(request: $0).presented(with: store, thumbnails) }
        .onChange(of: paperOpen) { _, open in paperChoice(open: open) }
        .modifier(AnsweringTemplates(ask: $template, notebookID: notebookID, canvas: canvas))
        // The pictures are drawn from the pages' files, and so is a copy of a page.
        .onAppear { canvas.view?.flush() }
    }

    // MARK: Parts

    private var header: some View {
        ZStack {
            Text(Words.chosenPages(chosen.count))
                .font(.appTitle(.heading))
                .foregroundStyle(Color.text)
                .monospacedDigit()
            HStack(spacing: Space.s2) {
                Button { dismiss() } label: {
                    Text("סיום").modifier(LinkLook())
                }
                .accessibilityIdentifier("manager.done")
                Button { undo.popLast()?() } label: {
                    Label("ביטול הפעולה האחרונה", systemImage: "arrow.uturn.left")
                        .labelStyle(.iconOnly)
                        .font(.iconBar)
                        .foregroundStyle(Color.text2)
                        .frame(width: Size.field, height: Size.control)
                        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.surface))
                        .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
                        .opacity(undo.isEmpty ? 0.4 : 1)
                }
                .buttonStyle(PressStyle())
                .disabled(undo.isEmpty)
                .accessibilityIdentifier("manager.undo")
                Spacer()
                Button { rangeOpen = true } label: { Text("טווח").modifier(LinkLook()) }
                    .accessibilityLabel("בחירה לפי מספרי עמודים")
                    .accessibilityIdentifier("manager.range")
                    .popover(isPresented: $rangeOpen) { rangeChoice }
                Button {
                    chosen = chosen.isEmpty ? Set(pages.map(\.id)) : []
                } label: {
                    Text(chosen.isEmpty ? "בחירת הכול" : "ביטול הבחירה").modifier(LinkLook())
                }
                .accessibilityIdentifier("manager.chooseAll")
            }
        }
        .padding(.horizontal, Space.s6)
        .frame(height: Size.line)
        .padding(.top, Space.s1)
    }

    private var rangeChoice: some View {
        let places = PageRange.places(range, of: pages.count)
        func choose() {
            guard let places else { return }
            chosen = Set(places.map { pages[$0].id })
            (rangeOpen, range) = (false, "")
        }
        return VStack(alignment: .leading, spacing: Space.s4) {
            FormLabel("אילו עמודים לבחור")
            RangeField(text: $range, count: pages.count)
                .onSubmit(choose)
            Button("בחירה", action: choose)
                .buttonStyle(KeyStyle(wide: true))
                .disabled(places == nil)
                .accessibilityIdentifier("manager.range.choose")
        }
        .padding(Space.s6)
        .frame(width: 340)
        .presentationCompactAdaptation(.popover)
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 230), spacing: Space.s8, alignment: .top)], spacing: Space.s10) {
            ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                cell(page, number: index + 1)
            }
        }
    }

    private func cell(_ page: Page, number: Int) -> some View {
        let isChosen = chosen.contains(page.id)
        let moving = dragged.map { PageLayout.moving($0, chosen: chosen) } ?? []
        let drop = target == page.id ? PageLayout.drop(moving, on: page.id, in: pages.map(\.id)) : nil
        // Read here, where the pictures are at hand: a drag's picture is drawn outside this screen.
        let picture = thumbnails.shown(notebook: notebookID, page: page.id, width: PageThumbnail.width)
        return VStack(spacing: Space.s2) {
            PageThumbnail(notebook: notebookID, page: page)
                .clipShape(RoundedRectangle(cornerRadius: Radius.key))
                .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color.edge) }
                // The frame of a chosen page lies around the paper with a sliver of the ground
                // between them, so it shows on any paper.
                .overlay { if isChosen { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.keyFill, lineWidth: Size.ring).padding(-Space.s1) } }
                // The mark hangs on the corner where the page starts.
                .overlay(alignment: .topLeading) { SelectionMark(on: isChosen).offset(x: Space.s2, y: -Space.s2) }
                // An upright page is kept as low as a slide is wide, so the rows stay even.
                .frame(maxHeight: 240)
            Text("\(number)")
                .font(.app(.note, isChosen ? .medium : .regular))
                .foregroundStyle(isChosen ? Color.text : Color.text3)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        // Where the dragged pages will land: a bar on that side of the page.
        .overlay(alignment: drop?.after == true ? .trailing : .leading) {
            if drop != nil {
                RoundedRectangle(cornerRadius: Space.nudge)
                    .fill(Color.keyFill)
                    .frame(width: Space.s1)
                    .padding(.bottom, Space.s7)
                    // Into the gap: outwards from the page, which is leftwards on its trailing side.
                    .offset(x: drop?.after == true ? -Space.s4 : Space.s4)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if isChosen { chosen.remove(page.id) } else { chosen.insert(page.id) }
        }
        .contextMenu {
            // On one of the chosen pages, for all of them.
            let on = isChosen ? chosenInOrder : [page.id]
            ForEach(PageLayout.stripMenu(for: page, pasting: store.clipboard != nil), id: \.self) { one in
                Button(one.key.title, systemImage: one.key.icon, role: one == .trash ? .destructive : nil) { act(one, on: on) }
            }
            PaperButtons(page: page.id, on: on, notebookID: notebookID, ask: $template) { remember() }
        }
        // Around the menu, as in the strip: a page that is held and then moved is dragged, and the menu goes.
        .onDrag {
            dragged = page.id
            return PageDrag.provider(pages.map(\.id).filter(PageLayout.moving(page.id, chosen: chosen).contains), in: notebookID)
        } preview: {
            DragPicture(image: picture, count: PageLayout.moving(page.id, chosen: chosen).count)
        }
        .onDrop(of: [.text], delegate: PageDrop(page: page.id, dragged: $dragged, target: $target, move: { move(to: page.id) }) {
            store.bringPages($0, from: $1, after: page.id, in: notebookID)
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("עמוד \(number)")
        .accessibilityValue(page.style.title) // a page read aloud is told apart by its paper
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("manager.page.\(number)")
    }

    private var actions: some View {
        // The words go before a key does.
        ViewThatFits(in: .horizontal) {
            bar(wordless: false)
            bar(wordless: true)
        }
        .modifier(ActionBar())
    }

    private func bar(wordless: Bool) -> some View {
        HStack(spacing: Space.s1) {
            Group {
                action("העבר לסל", "trash", tint: .caution, wordless, id: "trash") { act(.trash) }
                    .keyboardShortcut(.delete, modifiers: [])
                action("שכפל", "square.on.square", wordless, id: "duplicate") { act(.duplicate) }
                    .keyboardShortcut("d")
                action("העתק", "doc.on.doc", wordless, id: "copy") { act(.copy) }
                    .keyboardShortcut("c")
            }
            .disabled(chosen.isEmpty)
            if store.clipboard != nil {
                // After the chosen pages, and with none chosen at the end.
                action("הדבק", "doc.on.clipboard", wordless, id: "paste") { act(.paste) }
                    .keyboardShortcut("v")
            }
            Group {
                action("נייר", "doc.text", wordless, id: "paper") { paperOpen = true }
                    .popover(isPresented: $paperOpen) {
                        PaperPopover(notebookID: notebookID, pages: chosenInOrder, before: { canvas.view?.flush() })
                            .presented(with: store, thumbnails)
                    }
                action("ייצוא", "square.and.arrow.up", wordless, id: "export") { exportChosen() }
                Menu {
                    let marked = pages.filter { chosen.contains($0.id) }.allSatisfy(\.isBookmarked)
                    let slides = pages.contains { chosen.contains($0.id) && $0.background != nil }
                    ForEach([marked ? .unbookmark : .bookmark, .cut] + (slides ? [.turn] : []) + [PageLayout.StripAction.clear], id: \.self) { one in
                        Button(one.key.title, systemImage: one.key.icon) { act(one) }
                    }
                } label: {
                    ActionLabel(title: "עוד", icon: "ellipsis", wordless: true)
                }
                .accessibilityIdentifier("manager.more")
            }
            .disabled(chosen.isEmpty)
        }
        // A menu's own key works only while the menu is open.
        .background {
            Button("גזור") { act(.cut) }
                .keyboardShortcut("x")
                .disabled(chosen.isEmpty)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }

    private func action(_ title: String, _ icon: String, tint: Color = .text, _ wordless: Bool, id: String,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            ActionLabel(title: title, icon: icon, tint: tint, wordless: wordless)
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("manager.\(id)")
    }

    // MARK: What the actions do

    /// Does it to the chosen pages, or to those given, as one step to undo.
    private func act(_ action: PageLayout.StripAction, on given: [UUID]? = nil) {
        store.lastTrashed = nil
        PageActions(store: store, canvas: canvas, notebookID: notebookID)(action, on: given ?? chosenInOrder)
        remember()
        // A page that was cleared or turned stands in another's place.
        let live = Set(pages.map(\.id))
        if case .changed(let change)? = store.lastTrashed, !change.gone.isEmpty, !chosen.isEmpty { chosen.formUnion(change.made.keys) }
        chosen.formIntersection(live)
    }

    private func remember() {
        guard let done = store.lastTrashed else { return }
        undo.append {
            store.takeBack(done)
            store.lastTrashed = nil
            chosen.formIntersection(pages.map(\.id))
        }
    }

    private func move(to page: UUID) {
        let before = pages.map(\.id)
        guard let dragged else { return }
        let moving = PageLayout.moving(dragged, chosen: chosen)
        guard let drop = PageLayout.drop(moving, on: page, in: before) else { return }
        canvas.view?.flush()
        store.lastTrashed = nil
        store.movePages(Array(moving), in: notebookID, toLiveIndex: drop.index)
        remember()
    }

    /// Paper is chosen in the popover, which changes the pages as the student taps. What it
    /// changed is one step to undo.
    private func paperChoice(open: Bool) {
        if open {
            paperBefore = store.notebook(notebookID)?.pages ?? []
            return
        }
        store.lastTrashed = nil
        store.offerPaperBack(to: paperBefore, in: notebookID)
        remember()
    }

    private func exportChosen() {
        canvas.view?.flush() // the export reads the ink from disk
        export = ExportRequest(notebooks: [notebookID], chosen: chosenInOrder)
    }
}

/// What follows the finger while pages or notebooks are dragged: the page, and how many go together.
struct DragPicture: View {
    let image: UIImage?
    let count: Int

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
            } else {
                Color.white.aspectRatio(0.7, contentMode: .fit)
            }
        }
        .frame(width: Size.dragged)
        .overlay(alignment: .topTrailing) {
            if count > 1 {
                Text("\(count)")
                    .font(.app(.small, .medium))
                    .foregroundStyle(.white)
                    .frame(minWidth: Size.mark, minHeight: Size.mark)
                    .background(Color.ink, in: Circle())
                    .padding(Space.s1)
            }
        }
    }
}
