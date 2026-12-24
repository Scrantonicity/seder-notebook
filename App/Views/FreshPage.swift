import SwiftUI

/// At the foot of a notebook that nothing is in yet: the paper, and the ways to begin with something
/// that is already there. It goes with the first line, and is not in the way of any other page.
struct FreshPage: View {
    @Environment(NotebookStore.self) private var store
    let notebookID: UUID
    let page: Page
    let bring: (BringPages.Source) -> Void

    /// Whether the notebook is as it was made. The first line is on the canvas before it is on the disk.
    static func isFresh(_ notebook: Notebook, wrote: Bool, in store: NotebookStore) -> Bool {
        guard !wrote, !notebook.isBoard, notebook.pageCount <= 1, let page = notebook.livePages.first,
              page.background == nil, page.form == nil, notebook.readOnly != true else { return false }
        return page.revision == 0 || !store.isWritten(page.id, in: notebook.id)
    }

    var body: some View {
        // In a narrow window the row rolls.
        ViewThatFits(in: .horizontal) {
            keys
            ScrollView(.horizontal, showsIndicators: false) { keys }
        }
        .modifier(FloatBox())
        .padding(.horizontal, ToolBarLayout.edge)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("fresh")
    }

    private var keys: some View {
        HStack(spacing: 0) {
            ForEach([Paper.lined, .grid, .dotted, .blank]) { paper in
                let chosen = page.paper == paper
                Button { store.restyle(nil, in: notebookID, oneFamily: true) { $0.choose(paper) } } label: {
                    mark(paper.title, chosen: chosen) {
                        Image(uiImage: sample(paper))
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: Size.iconColumn, height: Size.iconColumn, alignment: .top)
                            .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                            .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(chosen ? Color.keyFill : Color(UIColor.pageEdge), lineWidth: chosen ? Size.ring : Size.hair) }
                    }
                }
                .buttonStyle(PressStyle(isKey: true))
                .accessibilityLabel("נייר: \(paper.title)")
                .accessibilityAddTraits(chosen ? .isSelected : [])
                .accessibilityIdentifier("fresh.\(paper.rawValue)")
            }
            Color.divide.frame(width: Size.hair, height: Size.control).padding(.horizontal, Space.s1)
            way("קובץ", "arrow.down.doc", "הוספת מצגת או קובץ", .file)
            if DocumentScanner.isSupported { way("סריקה", "doc.viewfinder", "סריקת דף", .scan) }
            way("תבניות", "square.grid.2x2", "תבניות", .template)
        }
        .padding(Space.s1)
    }

    private func sample(_ paper: Paper) -> UIImage {
        var style = page.style
        style.choose(paper)
        return PaperPicker.sample(style)
    }

    private func way(_ title: String, _ icon: String, _ said: String, _ source: BringPages.Source) -> some View {
        Button { bring(source) } label: { mark(title) { Image(icon: icon).font(.iconBar).foregroundStyle(Color.icon) } }
            .buttonStyle(PressStyle(isKey: true))
            .accessibilityLabel(said)
            .accessibilityIdentifier("fresh.\(source)")
    }

    private func mark(_ title: String, chosen: Bool = false, @ViewBuilder _ picture: () -> some View) -> some View {
        VStack(spacing: Space.nudge) {
            picture().frame(height: Size.iconColumn)
            Text(title).font(.app(.small, chosen ? .medium : .regular)).foregroundStyle(chosen ? Color.text : Color.text2).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, Space.s2)
        .frame(minWidth: Space.steps(14), minHeight: Space.steps(13))
        .contentShape(Rectangle())
    }
}
