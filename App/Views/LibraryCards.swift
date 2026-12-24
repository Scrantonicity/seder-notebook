import SwiftUI

/// A notebook in the library: its first page as it really looks, its name, and its age and length.
struct NotebookCard: View {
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
            .overlay(alignment: .topTrailing) {
                // Kept at the head of the library: a small pin says why it is there.
                if notebook.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.iconSmall)
                        .foregroundStyle(Color.text2)
                        .frame(width: Space.s6, height: Space.s6)
                        .background(Color(.systemBackground), in: Circle())
                        .overlay { Circle().strokeBorder(Color.edge) }
                        .padding(Space.s2)
                        .accessibilityHidden(true)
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

/// Over the notebooks: the one to go on with, and the page it was left on.
struct LastNotebookRow: View {
    let notebook: Notebook
    let open: () -> Void

    /// The page it was left on, as it looks now.
    private var page: Page? {
        notebook.livePages.first { $0.id == notebook.lastPage } ?? notebook.livePages.first
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: Space.s4) {
                if let page { SmallPage(notebook: notebook.id, page: page) }
                VStack(alignment: .leading, spacing: Space.nudge) {
                    Text("המחברת האחרונה").font(.app(.note)).foregroundStyle(Color.text3)
                    Text(notebook.title).font(.app(.body, .medium)).foregroundStyle(Color.text).lineLimit(2)
                    Text(Words.leftAt(notebook, now: .now)).font(.app(.note)).foregroundStyle(Color.text3).monospacedDigit()
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                // Points the way the text runs, so it turns with it.
                Image(systemName: "chevron.forward").font(.iconSmall).foregroundStyle(Color.text3).accessibilityHidden(true)
            }
            .padding(Space.s3)
            .frame(maxWidth: Size.lastNotebook)
            .background(Color.side, in: RoundedRectangle(cornerRadius: Radius.surface))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("library.last")
    }
}

/// A page small, in a box of one size whatever its shape.
struct SmallPage: View {
    let notebook: UUID
    let page: Page

    var body: some View {
        PageThumbnail(notebook: notebook, page: page)
            .clipShape(RoundedRectangle(cornerRadius: Radius.small))
            .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Color(UIColor.pageEdge)) }
            .frame(width: Size.facePicture.width, height: Size.facePicture.height)
    }
}
