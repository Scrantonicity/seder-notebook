import SwiftUI
import UniformTypeIdentifiers

/// The notebook's pages as small pictures beside the page. A tap goes to a page; a blank page
/// can be put after any of them, by the "+" under the page on screen or by a long press. A page
/// the student marked wears a ribbon, and the strip can show the marked pages alone.
struct PageStrip: View {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(\.supportsMultipleWindows) private var supportsWindows
    @Environment(\.openWindow) private var openWindow
    let notebookID: UUID
    let pages: [Page]
    /// The page on screen.
    let current: UUID?
    let canvas: CanvasHandle
    @Binding var jump: JumpBack
    /// The search in the notebook: while it looks for something, only the pages that have it are here.
    let find: FindSession
    /// Opens the contents: the bookmarks and the tables of the PDFs.
    let openContents: () -> Void
    /// Opens the page manager.
    let manage: () -> Void
    /// Which pages are shown. Back to every page each time the strip is opened.
    @State private var shows = PageLayout.StripShows.all
    /// The pages with something on them, while only those are shown.
    @State private var written: Set<UUID> = []
    /// The page being dragged to another place, and the page it is over.
    @State private var dragged: UUID?
    @State private var target: UUID?
    /// How many times a page was let go in a new place.
    @State private var landed = 0
    /// What a page's menu asked of the templates.
    @State private var template: TemplateAsk?

    /// An upright page in the strip; a slide may be as wide as `slide`.
    static let page = CGSize(width: 80, height: 112)
    static let slide: CGFloat = 136

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: Space.s4) {
                    // Side by side where the strip is wide enough for both.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 0) { head }
                        VStack(spacing: 0) { head }
                    }
                    .padding(.bottom, -Space.s2)
                    if let found = find.pages {
                        Text(Words.pages(found.count))
                            .font(.app(.small))
                            .foregroundStyle(Color.text3)
                            .accessibilityIdentifier("strip.found")
                    } else if shows != .all && shown.isEmpty {
                        Text(shows == .written ? Words.nothingWritten : Words.noBookmarks)
                            .font(.app(.small))
                            .foregroundStyle(Color.text3)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, Space.s2)
                            .padding(.top, Space.s4)
                            .accessibilityIdentifier("strip.noBookmarks")
                    }
                    ForEach(shown) { item in
                        let (page, number) = (item.page, item.number)
                        cell(page, number: number)
                            .transition(Motion.grown.lettingGo)
                        // Among marked pages alone there is no saying where a new page would go.
                        if page.id == current && !filtered {
                            HStack(spacing: 0) {
                                Button { addBlank(after: page.id) } label: { small("דף ריק אחרי עמוד \(number)", "plus") }
                                    .buttonStyle(PressStyle())
                                    .accessibilityIdentifier("strip.addAfterCurrent")
                                Menu { menu(for: page) } label: { small("פעולות על עמוד \(number)", "ellipsis") }
                                    .accessibilityIdentifier("strip.pageMenu")
                            }
                            // The row is taller than the room the design leaves between two pages.
                            .padding(.vertical, -Space.s4)
                        }
                    }
                    if !filtered {
                        Button { addBlank(after: pages.last?.id) } label: {
                            Image(icon: "plus")
                                .font(.iconBar)
                                .foregroundStyle(Color.text3)
                                .frame(width: PageStrip.page.width, height: PageStrip.page.height)
                                .overlay {
                                    RoundedRectangle(cornerRadius: Radius.key)
                                        .strokeBorder(Color.outline, style: StrokeStyle(lineWidth: Size.hair, dash: [Space.s1, Space.s1]))
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("דף חדש בסוף")
                        .accessibilityIdentifier("strip.addAtEnd")
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, Space.s4)
                // A page that was added or carried: the others make room for it.
                .animation(Motion.move, value: pages.map(\.id))
            }
            .onChange(of: current, initial: true) { _, page in
                if let page { withAnimation(Motion.calm) { proxy.scrollTo(page, anchor: .center) } }
            }
        }
        .background(Color.side.ignoresSafeArea(edges: .bottom))
        .felt(.impact(weight: .light), landed)
        // The pictures are drawn from the pages' files.
        .onAppear { canvas.view?.flush() }
        .onChange(of: shows) { findWritten() }
        .onChange(of: pages) { findWritten() }
        .modifier(AnsweringTemplates(ask: $template, notebookID: notebookID, canvas: canvas) { canvas.view?.scroll(to: $0, animated: true) })
    }

    private var actions: PageActions { PageActions(store: store, canvas: canvas, notebookID: notebookID) }

    @ViewBuilder private func menu(for page: Page) -> some View {
        actions.buttons(PageLayout.stripMenu(for: page, pasting: store.clipboard != nil), on: [page.id])
        PaperButtons(page: page.id, on: [page.id], notebookID: notebookID, ask: $template)
        if supportsWindows {
            Button("פתיחה בחלון חדש", icon: "macwindow.badge.plus") { openWindow(value: WindowStart(notebook: notebookID, page: page.id)) }
        }
    }

    /// A key under the page on screen. The small box is the picture; its half of the row answers.
    private func small(_ title: String, _ icon: String) -> some View {
        Label(title, icon: icon)
            .labelStyle(.iconOnly)
            .font(.iconSmall)
            .foregroundStyle(Color.text3)
            .frame(width: Space.s6, height: Space.s6)
            .background(Color.box, in: RoundedRectangle(cornerRadius: Radius.key))
            .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color.outline) }
            .frame(maxWidth: .infinity, minHeight: Size.control)
            .contentShape(Rectangle())
    }

    private func findWritten() {
        guard shows == .written else { return }
        canvas.view?.flush()
        written = Set(pages.map(\.id).filter { store.isWritten($0, in: notebookID) })
    }

    private var shown: [PageLayout.StripPage] {
        let shown = PageLayout.strip(pages, onlyBookmarks: shows == .bookmarks).filter { shows != .written || written.contains($0.id) }
        guard let found = find.pages else { return shown }
        return shown.filter { found.contains($0.page.id) }
    }

    /// Some of the pages are not shown: there is no saying where a new one would go.
    private var filtered: Bool { shows != .all || find.pages != nil }

    /// The head of the strip: the way to the page manager, the search, and the choice of the
    /// pages shown.
    @ViewBuilder private var head: some View {
        Button(action: manage) { Text("בחירה").modifier(LinkLook()) }
            .accessibilityIdentifier("strip.choose")
        Button { find.isOpen ? find.close() : find.open() } label: {
            Label("חיפוש במחברת", icon: "magnifyingglass")
                .labelStyle(.iconOnly)
                .font(.iconRow)
                .foregroundStyle(find.isOpen ? Color.text : Color.text2)
                .frame(width: Size.control, height: Size.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(find.isOpen ? .isSelected : [])
        .accessibilityIdentifier("strip.find")
        Menu {
            Picker("אילו דפים להראות", selection: $shows) {
                ForEach(PageLayout.StripShows.allCases) { Label($0.key.title, icon: $0.key.icon) }
            }
            Button("תוכן וסימניות", icon: "list.bullet.indent", action: openContents)
        } label: {
            Label("אילו דפים להראות", icon: shows.key.icon)
                .labelStyle(.iconOnly)
                .font(.iconRow)
                .foregroundStyle(shows != .all ? Color.text : Color.text2)
                .frame(width: Size.control, height: Size.control)
                // On: ink on a soft patch, as everything here that is chosen.
                .background {
                    if shows != .all { RoundedRectangle(cornerRadius: Radius.key).fill(Color.field).padding(Space.nudge) }
                }
                .contentShape(Rectangle())
        }
        .accessibilityValue(shows.key.title)
        .accessibilityIdentifier("strip.shows")
    }

    private func cell(_ page: Page, number: Int) -> some View {
        let isCurrent = page.id == current
        let drop = target == page.id ? dragged.flatMap { PageLayout.drop([$0], on: page.id, in: pages.map(\.id)) } : nil
        // Read here, where the pictures are at hand: a drag's picture is drawn outside this screen.
        let picture = thumbnails.shown(notebook: notebookID, page: page.id, width: PageThumbnail.width)
        return Button { open(page.id) } label: {
            VStack(spacing: Space.s2) {
                PageThumbnail(notebook: notebookID, page: page)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                    .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Color(UIColor.pageEdge)) }
                    .overlay(alignment: .topTrailing) {
                        if page.isBookmarked { Ribbon().padding(.trailing, Space.s2).offset(y: -Space.nudge) }
                    }
                    // The frame of the page on screen lies around the paper with a sliver of the
                    // ground between them, so it shows on any paper, light or dark.
                    .overlay { if isCurrent { RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Color.keyFill, lineWidth: Size.ring).padding(-Space.s1) } }
                    // An upright page is 80 points wide; a slide may take the strip's width.
                    .frame(maxWidth: PageStrip.slide, maxHeight: PageStrip.page.height)
                // The page on screen: the marker under its number.
                Text("\(number)")
                    .marked(isCurrent, .small)
                    .foregroundStyle(isCurrent ? Color.text : Color.text3)
                    .monospacedDigit()
            }
            .padding(.top, Space.s1) // room for the frame of the page on screen
            .frame(minHeight: Size.control)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        // The corner of the page on screen marks it, or takes its mark off. A tap on the rest of
        // it goes nowhere, so the corner takes nothing from the way to a page.
        .overlay(alignment: .topTrailing) {
            if isCurrent {
                let key = Words.bookmark(on: page.isBookmarked)
                Button { actions(page.isBookmarked ? .unbookmark : .bookmark, on: [page.id]) } label: {
                    Label(key.title, icon: "bookmark")
                        .labelStyle(.iconOnly)
                        .font(.iconSmall)
                        .foregroundStyle(Color(UIColor.pageEdge))
                        .opacity(page.isBookmarked ? 0 : 1)
                        .frame(width: Size.control, height: Size.control, alignment: .top)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("strip.ribbon")
            }
        }
        .contextMenu { menu(for: page) }
        // Where the dragged page will land: a bar on that side of the page.
        .overlay(alignment: drop?.after == true ? .bottom : .top) {
            if drop != nil {
                RoundedRectangle(cornerRadius: Space.nudge)
                    .fill(Color.keyFill)
                    .frame(width: PageStrip.page.width, height: Space.s1)
                    .offset(y: drop?.after == true ? Space.s2 : -Space.s2)
            }
        }
        .onDrag {
            dragged = page.id
            return PageDrag.provider([page.id], in: notebookID)
        } preview: {
            DragPicture(image: picture, count: 1)
        }
        .onDrop(of: [.text], delegate: PageDrop(page: page.id, dragged: $dragged, target: $target, move: { move(to: page.id) }) {
            store.bringPages($0, from: $1, after: page.id, in: notebookID)
            landed += 1
        })
        .id(page.id)
        .accessibilityLabel("עמוד \(number)")
        .accessibilityValue(page.isBookmarked ? "עם סימנייה" : "")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("strip.page.\(number)")
    }

    private func move(to page: UUID) {
        guard let dragged, let drop = PageLayout.drop([dragged], on: page, in: pages.map(\.id)) else { return }
        canvas.view?.flush() // the ink goes to disk in the layout it was drawn in
        store.movePages([dragged], in: notebookID, toLiveIndex: drop.index)
        landed += 1
    }

    private func open(_ page: UUID) {
        // Among the pages found, a page is opened at the place found on it.
        if find.pages != nil { return find.stand(on: page) }
        jump.jump(from: current, to: page)
        canvas.view?.scroll(to: page, animated: true)
    }

    /// A blank page after `page`, or the first page of a notebook that has none; then to it.
    private func addBlank(after page: UUID?) {
        canvas.view?.flush() // the ink goes to disk in the layout it was drawn in
        let added = page.flatMap { store.addBlankPages(to: notebookID, after: [$0]).first } ?? store.addPage(to: notebookID)
        if let added { canvas.view?.scroll(to: added, animated: true) }
    }
}

/// The ribbon of a page the student marked to find again: it hangs from the page's top edge,
/// with a line of the ground around it so that it shows on any paper, light or dark.
struct Ribbon: View {
    var body: some View {
        Tail()
            .fill(Color.keyFill)
            .background { Tail().stroke(Color.box, style: StrokeStyle(lineWidth: Space.nudge, lineJoin: .round)) }
            .frame(width: Space.s3, height: Space.s5)
            .accessibilityHidden(true)
    }

    /// A strip of cloth with a notch cut into its end.
    private struct Tail: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.width / 2))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.closeSubpath()
            }
        }
    }
}
