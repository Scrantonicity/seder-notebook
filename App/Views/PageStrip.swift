import SwiftUI

/// The notebook's pages as small pictures beside the page. A tap goes to a page; a blank page
/// can be put after any of them, by the "+" under the page on screen or by a long press. A page
/// the student marked wears a ribbon, and the strip can show the marked pages alone.
struct PageStrip: View {
    @Environment(NotebookStore.self) private var store
    let notebookID: UUID
    let pages: [Page]
    /// The page on screen.
    let current: UUID?
    let canvas: CanvasHandle
    @Binding var jump: JumpBack
    /// The search in the notebook: while it looks for something, only the pages that have it are here.
    let find: FindSession
    /// Opens the page manager.
    let manage: () -> Void
    /// Only the pages the student marked. Back to every page each time the strip is opened.
    @State private var onlyBookmarks = false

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
                    } else if onlyBookmarks && shown.isEmpty {
                        Text(Words.noBookmarks)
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
                        // Among marked pages alone there is no saying where a new page would go.
                        if page.id == current && !filtered {
                            Button { addBlank(after: page.id) } label: {
                                Label("דף ריק אחרי עמוד \(number)", systemImage: "plus")
                                    .labelStyle(.iconOnly)
                                    .font(.iconSmall)
                                    .foregroundStyle(Color.text3)
                                    .frame(width: Space.s6, height: Space.s6)
                                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: Radius.key))
                                    .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color.outline) }
                                    // The small box is the picture; the whole row under the page answers.
                                    .frame(maxWidth: .infinity, minHeight: Size.control)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle())
                            // The row is taller than the room the design leaves between two pages.
                            .padding(.vertical, -Space.s4)
                            .accessibilityIdentifier("strip.addAfterCurrent")
                        }
                    }
                    if !filtered {
                        Button { addBlank(after: pages.last?.id) } label: {
                            Image(systemName: "plus")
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
            }
            .onChange(of: current, initial: true) { _, page in
                if let page { withAnimation(Motion.calm) { proxy.scrollTo(page, anchor: .center) } }
            }
        }
        .background(Color.side.ignoresSafeArea(edges: .bottom))
        // The pictures are drawn from the pages' files.
        .onAppear { canvas.view?.flush() }
    }

    private var shown: [PageLayout.StripPage] {
        let shown = PageLayout.strip(pages, onlyBookmarks: onlyBookmarks)
        guard let found = find.pages else { return shown }
        return shown.filter { found.contains($0.page.id) }
    }

    /// Some of the pages are not shown: there is no saying where a new one would go.
    private var filtered: Bool { onlyBookmarks || find.pages != nil }

    /// The head of the strip: the way to the page manager, and the key that leaves only the
    /// marked pages.
    @ViewBuilder private var head: some View {
        Button(action: manage) { Text("בחירה").modifier(LinkLook()) }
            .accessibilityIdentifier("strip.choose")
        Button { find.isOpen ? find.close() : find.open() } label: {
            Label("חיפוש במחברת", systemImage: "magnifyingglass")
                .labelStyle(.iconOnly)
                .font(.iconRow)
                .foregroundStyle(find.isOpen ? Color.text : Color.text2)
                .frame(width: Size.control, height: Size.control)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(find.isOpen ? .isSelected : [])
        .accessibilityIdentifier("strip.find")
        Button { onlyBookmarks.toggle() } label: {
            Label(Words.onlyBookmarks, systemImage: onlyBookmarks ? "bookmark.fill" : "bookmark")
                .labelStyle(.iconOnly)
                .font(.iconRow)
                .foregroundStyle(onlyBookmarks ? Color.text : Color.text2)
                .frame(width: Size.control, height: Size.control)
                // On: a step of the surface behind the picture, as a key of the bar that is on.
                .background {
                    if onlyBookmarks { RoundedRectangle(cornerRadius: Radius.small).fill(Color(.systemBackground)).padding(Space.s1) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(onlyBookmarks ? .isSelected : [])
        .accessibilityIdentifier("strip.onlyBookmarks")
    }

    private func cell(_ page: Page, number: Int) -> some View {
        let isCurrent = page.id == current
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
        .contextMenu {
            ForEach(PageLayout.stripMenu(for: page), id: \.self) { action in
                Button(action.key.title, systemImage: action.key.icon, role: action == .trash ? .destructive : nil) { act(action, on: page.id) }
            }
        }
        .id(page.id)
        .accessibilityLabel("עמוד \(number)")
        .accessibilityValue(page.isBookmarked ? "עם סימנייה" : "")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("strip.page.\(number)")
    }

    private func act(_ action: PageLayout.StripAction, on page: UUID) {
        switch action {
        case .bookmark: store.setBookmark(true, page: page, in: notebookID)
        case .unbookmark: store.setBookmark(false, page: page, in: notebookID)
        case .blankAfter: addBlank(after: page)
        case .duplicate:
            canvas.view?.flush() // the copy takes the ink that is on disk
            store.duplicatePages([page], in: notebookID)
        case .trash:
            canvas.view?.flush()
            store.trashPages([page], in: notebookID)
        }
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
            .background { Tail().stroke(Color(.systemBackground), style: StrokeStyle(lineWidth: Space.nudge, lineJoin: .round)) }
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
