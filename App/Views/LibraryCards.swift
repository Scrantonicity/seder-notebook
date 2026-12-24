import SwiftUI
import UniformTypeIdentifiers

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

/// A notebook as a line of the list: a small first page, its name, its subject, when it was
/// changed and how long it is. Where there is no room for columns the details stand under the name.
struct NotebookLine: View {
    let notebook: Notebook
    let subject: Subject?
    /// Nil when notebooks are not being chosen.
    let chosen: Bool?
    /// The width there is for the line.
    let width: CGFloat
    /// The columns grow with the reader's text.
    @ScaledMetric(relativeTo: .footnote) private var scale = 1

    var body: some View {
        let columns = width >= LibraryGrid.wordless * scale
        HStack(spacing: Space.s4) {
            if let chosen { SelectionMark(on: chosen) }
            if let page = notebook.livePages.first { SmallPage(notebook: notebook.id, page: page) }
            VStack(alignment: .leading, spacing: Space.s1) {
                HStack(spacing: Space.s2) {
                    Text(notebook.title).font(.app(.body, .medium)).foregroundStyle(Color.text).lineLimit(2)
                    if notebook.isPinned { Image(systemName: "pin.fill").font(.iconSmall).foregroundStyle(Color.text3).accessibilityHidden(true) }
                    if notebook.isSample { SampleTag() }
                }
                if !columns {
                    HStack(spacing: Space.s2) {
                        if subject != nil { subjectName }
                        details(Words.card(notebook, now: .now)).fixedSize()
                    }
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if columns {
                subjectName.frame(width: Size.columns.subject * scale, alignment: .leading)
                details(Words.age(of: notebook.modified, now: .now)).frame(width: Size.columns.age * scale, alignment: .leading)
                details(Words.pages(notebook.pageCount)).frame(width: Size.columns.pages * scale, alignment: .leading)
            }
        }
        .padding(.vertical, Space.s2)
        .frame(maxWidth: .infinity, minHeight: Size.line, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var subjectName: some View {
        if let subject {
            HStack(spacing: Space.s2) {
                Circle().fill(Color.subject(subject.colour)).frame(width: Size.dot, height: Size.dot)
                details(subject.name).lineLimit(1)
            }
        } else {
            Color.clear.frame(height: 0)
        }
    }

    private func details(_ text: String) -> some View {
        Text(text).font(.app(.note)).foregroundStyle(Color.text3).monospacedDigit()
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

/// Notebooks on their way to a subject. What is carried is their ids, which no other app is shown.
enum NotebookDrag {
    static let type = UTType.utf8PlainText
    /// What tells a notebook of this app from any other text, wherever it is held.
    static let mark = "study.seder.notebook.drag"

    static func provider(_ ids: [UUID]) -> NSItemProvider {
        let provider = NSItemProvider()
        let data = Data(Library.dragText(ids).utf8)
        for type in [type.identifier, mark] {
            provider.registerDataRepresentation(forTypeIdentifier: type, visibility: .ownProcess) { done in
                done(data, nil)
                return nil
            }
        }
        return provider
    }

    static func holds(_ providers: [NSItemProvider]) -> Bool { providers.contains { $0.registeredTypeIdentifiers.contains(mark) } }

    /// Reads the notebooks that were let go. Text from another app holds none, and nothing happens.
    static func take(_ providers: [NSItemProvider], then move: @escaping @MainActor ([UUID]) -> Void) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
            let ids = Library.notebooks(inDrag: String(decoding: data ?? Data(), as: UTF8.self))
            guard !ids.isEmpty else { return }
            Task { @MainActor in move(ids) }
        }
        return true
    }
}
