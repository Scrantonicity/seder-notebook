import SwiftUI

/// The notebook's pages as small pictures beside the page. A tap goes to a page; a blank page
/// can be put after any of them, by the "+" under the page on screen or by a long press.
struct PageStrip: View {
    @Environment(NotebookStore.self) private var store
    let notebookID: UUID
    let pages: [Page]
    /// The page on screen.
    let current: UUID?
    let canvas: CanvasHandle
    @Binding var jump: JumpBack
    /// Opens the page manager.
    let manage: () -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    Button(action: manage) { Text("בחירה").modifier(LinkLook()) }
                        .padding(.bottom, -10)
                        .accessibilityIdentifier("strip.choose")
                    ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                        cell(page, number: index + 1)
                        if page.id == current {
                            Button { addBlank(after: page.id) } label: {
                                Label("דף ריק אחרי עמוד \(index + 1)", systemImage: "plus")
                                    .labelStyle(.iconOnly)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color.text3)
                                    .frame(width: 24, height: 24)
                                    .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 5))
                                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.text.opacity(0.22)) }
                                    // The small box is the picture; the whole row under the page answers.
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            // The row is taller than the room the design leaves between two pages.
                            .padding(.vertical, -14)
                            .accessibilityIdentifier("strip.addAfterCurrent")
                        }
                    }
                    Button { addBlank(after: pages.last?.id) } label: {
                        Image(systemName: "plus")
                            .font(.icon(22))
                            .foregroundStyle(Color.text3)
                            .frame(width: 80, height: 113)
                            .overlay {
                                RoundedRectangle(cornerRadius: 5)
                                    .strokeBorder(Color.text.opacity(0.22), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("דף חדש בסוף")
                    .accessibilityIdentifier("strip.addAtEnd")
                }
                .frame(maxWidth: .infinity)
                .padding(.bottom, 16)
            }
            .onChange(of: current, initial: true) { _, page in
                if let page { withAnimation { proxy.scrollTo(page, anchor: .center) } }
            }
        }
        .background(Color.side.ignoresSafeArea(edges: .bottom))
        // The pictures are drawn from the pages' files.
        .onAppear { canvas.view?.flush() }
    }

    private func cell(_ page: Page, number: Int) -> some View {
        let isCurrent = page.id == current
        return Button { open(page.id) } label: {
            VStack(spacing: 7) {
                PageThumbnail(notebook: notebookID, page: page)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(Color(UIColor.pageEdge)) }
                    // The frame of the page on screen lies around the paper with a sliver of the
                    // ground between them, so it shows on any paper, light or dark.
                    .overlay { if isCurrent { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.keyFill, lineWidth: 2.5).padding(-4) } }
                    // An upright page is 80 points wide; a slide may take the strip's width.
                    .frame(maxWidth: 136, maxHeight: 113)
                Text("\(number)")
                    .font(.app(13, isCurrent ? .semibold : .medium))
                    .foregroundStyle(isCurrent ? Color.text : Color.text3)
                    .monospacedDigit()
            }
            .padding(.top, 4) // room for the frame of the page on screen
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("דף ריק אחרי", systemImage: "plus") { addBlank(after: page.id) }
            Button("שכפל", systemImage: "plus.square.on.square") {
                canvas.view?.flush() // the copy takes the ink that is on disk
                store.duplicatePages([page.id], in: notebookID)
            }
            Button("העבר לסל", systemImage: "trash", role: .destructive) {
                canvas.view?.flush()
                store.trashPages([page.id], in: notebookID)
            }
        }
        .id(page.id)
        .accessibilityLabel("עמוד \(number)")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("strip.page.\(number)")
    }

    private func open(_ page: UUID) {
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
