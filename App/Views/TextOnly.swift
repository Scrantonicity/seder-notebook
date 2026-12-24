import SwiftUI
import UIKit

/// The typed text of a notebook in one column as wide as the screen, page after page: for reading
/// where the page itself would be too small. The writing, the pictures and the paper are not
/// shown, and nothing of them changes.
struct TextOnly: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.colorScheme) private var look
    let notebook: Notebook
    /// The page the student was on.
    let page: UUID?
    /// Back to a page as it is.
    let open: (UUID) -> Void
    @State private var parts: [Part]?

    struct Part: Identifiable, Equatable {
        let id: UUID
        /// From 1.
        let number: Int
        let texts: [PageElement]
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.s6) {
                    ForEach(parts ?? []) { part in
                        Button { open(part.id) } label: {
                            Text("עמוד \(part.number)").font(.app(.small)).foregroundStyle(Color.text3)
                                .frame(minHeight: Size.control)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityHint("פותח את העמוד עצמו")
                        ForEach(part.texts) { element in
                            if case .text(let text) = element.kind {
                                if text.block == nil {
                                    ReadText(text: TextLayout.styled(text, dark: look == .dark))
                                } else {
                                    picture(of: element)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: Size.sentence, alignment: .leading)
                .padding(.horizontal, Space.s6)
                .padding(.vertical, Space.s6)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: parts != nil) {
                // The page the student was on, or the next one with text.
                let from = notebook.livePages.firstIndex { $0.id == page } ?? 0
                if let part = parts?.first(where: { $0.number > from }), part.number > 1 { scroll.scrollTo(part.id, anchor: .top) }
            }
        }
        .background(Color(.systemBackground).ignoresSafeArea(edges: .bottom))
        .overlay {
            if parts?.isEmpty == true {
                ContentUnavailableView("אין כאן טקסט מוקלד", systemImage: "text.alignright",
                                       description: Text("כתב יד ותמונות מופיעים בתצוגה הרגילה."))
            }
        }
        .task(id: notebook.modified) {
            parts = Self.parts(of: notebook) { store.elements(notebook: notebook.id, page: $0) }
        }
        .accessibilityIdentifier("notebook.textOnly")
    }

    /// The pages with typed text, and on each the texts in the order they are read.
    static func parts(of notebook: Notebook, elements: (UUID) -> [PageElement]) -> [Part] {
        notebook.livePages.enumerated().compactMap { index, page in
            let texts = elements(page.id).filter { element in
                guard case .text(let text) = element.kind else { return false }
                return text.block != nil || !text.string.allSatisfy(\.isWhitespace)
            }
            return texts.isEmpty ? nil : Part(id: page.id, number: index + 1, texts: read(texts))
        }
    }

    /// From the top down, and from the right where two begin at one height.
    /// ponytail: heights in steps of a line; two columns of long texts are read across. Read them
    /// column by column if students type that way.
    nonisolated static func read(_ texts: [PageElement]) -> [PageElement] {
        let row = { (element: PageElement) in (element.frame.minY / 32).rounded() }
        return texts.sorted { (row($0), -$0.frame.maxX) < (row($1), -$1.frame.maxX) }
    }

    /// A table, a formula, a graph or lines of code, as on the page.
    private func picture(of element: PageElement) -> some View {
        var upright = element
        (upright.angle, upright.frame.origin) = (0, .zero)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: upright.frame.size, format: format).image {
            PageImage.draw(upright, on: look == .dark ? .dark : .white, media: store.mediaFolder(notebook.id), in: $0.cgContext)
        }
        return Image(uiImage: image).resizable().scaledToFit()
            .frame(maxWidth: upright.frame.width, alignment: .leading)
            .accessibilityLabel(ElementLayer.words(element))
    }
}

/// Letters to read and to choose from, not to change.
private struct ReadText: UIViewRepresentable {
    let text: NSAttributedString

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        (view.isEditable, view.isScrollEnabled, view.backgroundColor) = (false, false, .clear)
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if view.attributedText != text { view.attributedText = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        return CGSize(width: width, height: uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
    }
}
