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
                        sign(paper)
                            .frame(width: Size.iconColumn, height: Size.iconColumn)
                            .background(Color.box)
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

    /// The paper as a sign: in so small a picture of a page its lines are not seen.
    private func sign(_ paper: Paper) -> some View {
        Canvas { context, size in
            let places = [0.27, 0.5, 0.73].map { $0 * size.width }, colour = GraphicsContext.Shading.color(Color.text3)
            for y in places where paper != .blank {
                if paper == .dotted {
                    for x in places { context.fill(Path(ellipseIn: CGRect(x: x - 1.25, y: y - 1.25, width: 2.5, height: 2.5)), with: colour) }
                } else {
                    context.fill(Path(CGRect(x: 0, y: y - 0.5, width: size.width, height: 1)), with: colour)
                    if paper == .grid { context.fill(Path(CGRect(x: y - 0.5, y: 0, width: 1, height: size.height)), with: colour) }
                }
            }
        }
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
