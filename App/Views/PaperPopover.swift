import SwiftUI

/// The paper of the page on screen, or of the pages chosen in the page manager. The other
/// pages stay as they are unless the student asks for all of them.
struct PaperPopover: View {
    @Environment(NotebookStore.self) private var store
    let notebookID: UUID
    let pages: [UUID]
    /// A new page of the sheet that was chosen, after the last of `pages`.
    var onNewPage: ((PaperSize, Bool) -> Void)?
    /// A new page from a template, in the same place.
    var onTemplate: ((PageStyle) -> Void)?
    @Environment(Thumbnails.self) private var thumbnails
    @State private var choosing = false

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
                PaperPicker(style: Binding(get: { page.style }, set: { set($0, of: page.style, on: pages) }))
                // Said before it happens: a dark colour, or a light one in a dark notebook, changes every page.
                Text("נייר כהה או בהיר נקבע לכל המחברת, כדי שהכתב ייראה בכל דף")
                    .font(.app(.note))
                    .foregroundStyle(Color.text3)
                    .fixedSize(horizontal: false, vertical: true)
                Button("החל על כל הדפים") { set(page.style, of: nil, on: nil) }
                    .buttonStyle(KeyStyle(wide: true))
                    .accessibilityIdentifier("paper.allPages")
                // A page that is there keeps its size: what is written on it would not fit another.
                if let onNewPage {
                    Menu {
                        ForEach(PaperSize.allCases) { size in
                            Button("\(size.title) לאורך", systemImage: "rectangle.portrait") { onNewPage(size, false) }
                            Button("\(size.title) לרוחב", systemImage: "rectangle") { onNewPage(size, true) }
                        }
                    } label: {
                        Text("עמוד חדש בגודל אחר").modifier(LinkLook()).frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("paper.newPage")
                }
                if let onTemplate {
                    Button { choosing = true } label: { Text("עמוד חדש מתבנית").modifier(LinkLook()).frame(maxWidth: .infinity) }
                        .accessibilityIdentifier("paper.newFromTemplate")
                        .sheet(isPresented: $choosing) {
                            TemplatePicker(adding: "הוספה", style: PageStyle(of: page), onChoose: onTemplate).presented(with: store, thumbnails)
                        }
                }
            }
            .padding(.horizontal, Space.s6)
            .padding(.top, Space.s4)
            .padding(.bottom, Space.s6)
            .frame(width: 470)
        }
    }

    /// Gives the pages what was changed in the style shown, `old`, and leaves the rest of each
    /// page's paper as it is. Without `old` they take all of it.
    private func set(_ new: PageStyle, of old: PageStyle?, on pages: [UUID]?) {
        store.restyle(pages, in: notebookID, oneFamily: true) { style in
            if old?.paper != new.paper || old?.form != new.form { (style.paper, style.form) = (new.paper, new.form) }
            if old?.color != new.color || old?.tint != new.tint { (style.color, style.tint) = (new.color, new.tint) }
            if old?.spacing != new.spacing { style.spacing = new.spacing }
            if old?.narrow != new.narrow { style.narrow = new.narrow }
        }
    }
}
