import SwiftUI

/// The paper of the page on screen, or of the pages chosen in the page manager. The other
/// pages stay as they are unless the student asks for all of them.
struct PaperPopover: View {
    @Environment(NotebookStore.self) private var store
    let notebookID: UUID
    let pages: [UUID]

    var body: some View {
        let live = store.notebook(notebookID)?.livePages ?? []
        let numbers = live.indices.filter { pages.contains(live[$0].id) }.map { $0 + 1 }
        // The first of them is the one shown, and the one whose paper is marked as chosen.
        if let first = numbers.first {
            let page = live[first - 1]
            VStack(alignment: .leading, spacing: Space.s4) {
                HStack(spacing: Space.s4) {
                    PageThumbnail(notebook: notebookID, page: page)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                        .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Color(UIColor.pageEdge)) }
                        .frame(width: Space.s10, height: Space.steps(14))
                    VStack(alignment: .leading, spacing: Space.nudge) {
                        Text(Words.paper(for: numbers)).font(.app(.heading, .medium)).foregroundStyle(Color.text)
                        Text("שאר הדפים נשארים כמו שהם").font(.app(.note)).foregroundStyle(Color.text3)
                    }
                }
                Color.hair.frame(height: Size.hair)
                PaperPicker(paper: Binding(get: { page.paper }, set: { set($0, page.paperColor, pages) }),
                            color: Binding(get: { page.paperColor }, set: { set(page.paper, $0, pages) }))
                // Said before it happens: a dark colour, or a light one in a dark notebook, changes every page.
                Text("נייר כהה או בהיר נקבע לכל המחברת, כדי שהכתב ייראה בכל דף")
                    .font(.app(.note))
                    .foregroundStyle(Color.text3)
                    .fixedSize(horizontal: false, vertical: true)
                Button("החל על כל הדפים") { set(page.paper, page.paperColor, nil) }
                    .buttonStyle(KeyStyle(wide: true))
                    .accessibilityIdentifier("paper.allPages")
            }
            .padding(.horizontal, Space.s6)
            .padding(.top, Space.s4)
            .padding(.bottom, Space.s6)
            .frame(width: 470)
        }
    }

    private func set(_ paper: Paper, _ color: PaperColor, _ pages: [UUID]?) {
        store.setPaper(paper, color: color, pages: pages, in: notebookID, oneFamily: true)
    }
}
