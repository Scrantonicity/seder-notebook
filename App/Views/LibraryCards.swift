import SwiftUI
import UniformTypeIdentifiers

/// A notebook in the library: a white card with its first page over the top of it, and under the
/// page its name, the day it was last written in, and its subject.
struct NotebookCard: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    let notebook: Notebook
    /// Nil also where every card on the screen is of the same one.
    let subject: Subject?
    let width: CGFloat
    /// Nil when notebooks are not being chosen.
    let chosen: Bool?
    private let shape = RoundedRectangle(cornerRadius: Radius.surface, style: .continuous)

    /// The first page, and the second with it when both are low, as the pages of slides are.
    private var face: [Page] {
        let pages = notebook.livePages.prefix(2)
        return pages.count == 2 && pages.allSatisfy(Self.isLow) ? Array(pages) : Array(pages.prefix(1))
    }

    private static func isLow(_ page: Page) -> Bool { page.size.height < page.size.width * 0.7 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            picture
            Color.hair.frame(height: Size.hair)
            words
        }
        .frame(width: width)
        .clipShape(shape)
        // The shadow is the box's alone: a page and words are not drawn again for it.
        .background { shape.fill(Color.box).modifier(Lifted()) }
        .overlay {
            shape.strokeBorder(chosen == true ? Color.accent : Color.edge, lineWidth: chosen == true ? Size.ring : 0.5)
        }
        .overlay(alignment: .topLeading) {
            if let chosen {
                SelectionMark(on: chosen).padding(Space.s2).transition(.scale(scale: Motion.seed).combined(with: .opacity))
            } else if notebook.isSample {
                SampleTag().padding(Space.s2)
            }
        }
        .overlay(alignment: .topTrailing) {
            if notebook.isPinned {
                Image(systemName: "star.fill")
                    .font(.iconSmall)
                    .foregroundStyle(Color.accent)
                    .frame(width: Space.s6, height: Space.s6)
                    .background(Color.box, in: Circle())
                    .overlay { Circle().strokeBorder(Color.edge, lineWidth: 0.5) }
                    .padding(Space.s2)
                    .transition(.scale(scale: Motion.seed).combined(with: .opacity))
                    .accessibilityHidden(true)
            }
        }
        .animation(Motion.give, value: chosen)
        .animation(Motion.give, value: notebook.isPinned)
        .contentShape(shape)
    }

    /// The page fills the top of the card to its edges, whatever its shape, from the corner its
    /// writing starts at.
    private var picture: some View {
        Color.field
            .frame(height: width * LibraryGrid.page)
            .overlay(alignment: face.count == 1 && face.allSatisfy(Self.isLow) ? .center : .topLeading) {
                if store.isLocked(notebook) {
                    Image(systemName: "lock.fill").font(.iconBar).foregroundStyle(Color.text3)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: Size.hair) {
                        ForEach(face) { page in
                            // Lines of handwriting are small on a card, so the app's own upright paper comes
                            // closer. A cover, a slide and a printed page are whole across.
                            let closer = !Self.isLow(page) && !page.isCover && page.background == nil
                            PageThumbnail(notebook: notebook.id, page: page)
                                .frame(width: width * (closer ? LibraryGrid.zoom : 1))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .clipped()
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: Space.nudge) {
            Text(notebook.title)
                .font(.app(.name, .medium))
                .foregroundStyle(Color.text)
                .lineLimit(textSize.isAccessibilitySize ? 2 : 1)
                // Two lectures of one course are told apart by how their names end.
                .truncationMode(.middle)
                .multilineTextAlignment(.leading)
            // Side by side, and one under the other where the reader's words are very large.
            let details = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.nudge)) : AnyLayout(HStackLayout(spacing: Space.s1))
            details {
                Text(Words.day(of: notebook.modified, now: .now))
                    .font(.app(.date))
                    .foregroundStyle(Color.text3)
                    .monospacedDigit()
                    .lineLimit(1)
                    .layoutPriority(1)
                    .padding(.vertical, Space.nudge)
                    .accessibilityLabel(Words.card(notebook, now: .now))
                if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                if let subject { SubjectChip(subject: subject) }
            }
        }
        .padding(.horizontal, Space.s3)
        .padding(.vertical, Space.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A subject's name on its colour, pale, small enough to stand beside a date.
struct SubjectChip: View {
    let subject: Subject

    var body: some View {
        Text(subject.name)
            .font(.app(.date))
            .foregroundStyle(Color.text)
            .lineLimit(1)
            .padding(.horizontal, Space.s2)
            .padding(.vertical, Space.nudge)
            .background(Color.pale(.subject(subject.colour, shade: subject.shade)), in: Capsule())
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
                    if notebook.isPinned { Image(systemName: "star.fill").font(.iconSmall).foregroundStyle(Color.accent).accessibilityHidden(true) }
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
                Circle().fill(Color.subject(subject.colour, shade: subject.shade)).frame(width: Size.dot, height: Size.dot)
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
