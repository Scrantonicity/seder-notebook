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
    @State private var paperBefore: [UUID: (Paper, PaperColor)] = [:]
    @State private var export: ExportFile?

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
        .sheet(item: $export) { ShareSheet(url: $0.url) }
        .onChange(of: paperOpen) { _, open in paperChoice(open: open) }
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
        .onDrag {
            dragged = page.id
            return NSItemProvider(object: page.id.uuidString as NSString)
        } preview: {
            DragPicture(image: picture, count: PageLayout.moving(page.id, chosen: chosen).count)
        }
        .onDrop(of: [.text], delegate: PageDrop(page: page.id, dragged: $dragged, target: $target) { move(to: page.id) })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("עמוד \(number)")
        .accessibilityValue(page.paper.title) // a page read aloud is told apart by its paper
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("manager.page.\(number)")
    }

    private var actions: some View {
        HStack(spacing: Space.s1) {
            action("העבר לסל", "trash", tint: .caution, id: "trash") { trash() }
            action("שכפל", "square.on.square", id: "duplicate") { duplicate() }
            action("נייר", "doc.text", id: "paper") { paperOpen = true }
                .popover(isPresented: $paperOpen) {
                    PaperPopover(notebookID: notebookID, pages: chosenInOrder)
                        .presented(with: store, thumbnails)
                }
            action("ייצוא", "square.and.arrow.up", id: "export") { exportChosen() }
        }
        .disabled(chosen.isEmpty)
        .padding(Space.s2)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.surface))
        .overlay { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.edge) }
        .modifier(Lifted())
    }

    private func action(_ title: String, _ icon: String, tint: Color = .text, id: String,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: Space.s2) {
                Image(systemName: icon).font(.iconRow)
                Text(title)
            }
                .font(.app(.label, .medium))
                .foregroundStyle(tint)
                .padding(.horizontal, Space.s5)
                .frame(minHeight: Size.field)
                .contentShape(Rectangle())
                .opacity(chosen.isEmpty ? 0.4 : 1)
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier("manager.\(id)")
    }

    // MARK: What the actions do

    private func trash() {
        let ids = chosenInOrder
        canvas.view?.flush() // the ink is written in the layout it was drawn in
        store.trashPages(ids, in: notebookID)
        chosen = []
        undo.append {
            for id in ids { store.restorePage(id, in: notebookID) }
            store.lastTrashed = nil
        }
    }

    private func duplicate() {
        canvas.view?.flush() // a copy takes the ink that is on disk
        let before = Set(pages.map(\.id))
        store.duplicatePages(chosenInOrder, in: notebookID)
        let copies = pages.map(\.id).filter { !before.contains($0) }
        undo.append {
            // A copy that is taken back is gone: it holds nothing its original does not.
            store.trashPages(copies, in: notebookID)
            for id in copies { store.deleteForever(page: id, in: notebookID) }
            store.lastTrashed = nil
        }
    }

    private func move(to page: UUID) {
        let before = pages.map(\.id)
        guard let dragged else { return }
        let moving = PageLayout.moving(dragged, chosen: chosen)
        guard let drop = PageLayout.drop(moving, on: page, in: before) else { return }
        canvas.view?.flush()
        store.movePages(Array(moving), in: notebookID, toLiveIndex: drop.index)
        undo.append {
            // ponytail: one index write per page; one write for the whole order if a long notebook shows it.
            for (index, id) in before.enumerated() { store.movePages([id], in: notebookID, toLiveIndex: index) }
        }
    }

    /// Paper is chosen in the popover, which changes the pages as the student taps. What it
    /// changed is one step to undo.
    private func paperChoice(open: Bool) {
        if open {
            paperBefore = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, ($0.paper, $0.paperColor)) })
            return
        }
        let before = paperBefore
        guard pages.contains(where: { page in before[page.id].map { $0 != (page.paper, page.paperColor) } ?? false }) else { return }
        undo.append {
            for (id, paper) in before { store.setPaper(paper.0, color: paper.1, pages: [id], in: notebookID) }
        }
    }

    private func exportChosen() {
        guard let notebook = store.notebook(notebookID) else { return }
        canvas.view?.flush() // the export reads the ink from disk
        do {
            export = ExportFile(url: try PDFExport.write(notebook, pages: chosenInOrder, store: store))
        } catch {
            store.lastError = "ה־PDF לא נוצר: \(error.localizedDescription)"
        }
    }
}

/// What follows the finger while pages are dragged: the page, and how many go with it.
private struct DragPicture: View {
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
        .frame(width: 150)
        .overlay(alignment: .topTrailing) {
            if count > 1 {
                Text("\(count)")
                    .font(.footnote.bold())
                    .foregroundStyle(.white)
                    .frame(minWidth: Size.mark, minHeight: Size.mark)
                    .background(Color.ink, in: Circle())
                    .padding(Space.s1)
            }
        }
    }
}

/// A page of the grid as a place to drop the dragged pages on.
private struct PageDrop: DropDelegate {
    let page: UUID
    @Binding var dragged: UUID?
    @Binding var target: UUID?
    let move: () -> Void

    func validateDrop(info: DropInfo) -> Bool { dragged != nil }
    func dropEntered(info: DropInfo) { target = page }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func dropExited(info: DropInfo) {
        if target == page { target = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        move()
        (dragged, target) = (nil, nil)
        return true
    }
}
