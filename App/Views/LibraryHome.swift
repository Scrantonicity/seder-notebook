import SwiftUI

/// The first screen: what day it is, the quick ways to begin, today's lessons, the notebooks that
/// were open last, and every subject as a folder.
struct LibraryHome<Lessons: View, Latest: View>: View {
    @Environment(NotebookStore.self) private var store
    /// The room there is between the edges of the sheet.
    let width: CGFloat
    let quick: [QuickWay]
    @Binding var naming: SubjectNaming
    let acts: SubjectActs
    let open: (LibraryPlace) -> Void
    /// Chooses files or a folder to bring in.
    let bring: () -> Void
    @ViewBuilder let lessons: Lessons
    /// The notebooks open last, as cards side by side.
    @ViewBuilder let latest: Latest
    @State private var drag = SubjectDragging()
    /// The subjects that were chosen in the question here, by their names, while this screen stands.
    @State private var picked: [String: UUID] = [:]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TimelineView(.everyMinute) { time in
                    Text(Words.today(time.date))
                        .font(.appTitle(.title))
                        .foregroundStyle(Color.text)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("home.today")
                }
                .padding(.top, Space.s4)
                .padding(.bottom, Space.s6)
                if store.liveNotebooks.isEmpty {
                    EmptyLibrary(width: width, bring: bring).padding(.bottom, Space.s5)
                }
                ways
                    .padding(.horizontal, LibraryView.margin)
                    .padding(.bottom, Space.steps(11))
                lessons
                if !store.liveNotebooks.isEmpty {
                    HomeHeading(title: "אחרונות") {
                        Button { open(.notebooks) } label: { Text("לכל המחברות").modifier(LinkLook()) }
                            .buttonStyle(PressStyle())
                            .accessibilityIdentifier("home.everything")
                    }
                    latest.padding(.bottom, Space.steps(11))
                }
                // Asked until there is a subject, and as long as those there are were chosen right here.
                if store.subjects.allSatisfy({ picked.values.contains($0.id) }) {
                    FirstSubjects(picked: $picked) { naming = SubjectNaming(open: true) }
                } else {
                    HomeHeading(title: "נושאים") { EmptyView() }
                    folders.padding(.horizontal, LibraryView.margin)
                }
            }
            .padding(.bottom, Space.s10)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// Side by side, and one under the other where a window or large words leave no room.
    private var ways: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s3) { ForEach(quick) { key($0) } }
            VStack(spacing: Space.s2) { ForEach(quick) { key($0) } }
        }
    }

    private func key(_ way: QuickWay) -> some View {
        Button(action: way.act) {
            HStack(spacing: Space.s3) {
                Image(icon: way.icon).font(.iconLarge).foregroundStyle(Color.icon)
                Text(way.title).font(.app(.body, .medium)).foregroundStyle(Color.text).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, Space.s4)
            .frame(maxWidth: .infinity, minHeight: Size.quick)
            .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key, style: .continuous))
            .contentShape(Rectangle())
            .opacity(way.isOff ? 0.4 : 1)
        }
        .buttonStyle(PressStyle())
        .disabled(way.isOff)
        .accessibilityIdentifier(way.id)
    }

    private var folders: some View {
        let shown = store.subjects.filter { $0.parent == nil }
        return FolderGrid {
            ForEach(shown) { subject in
                FolderKey(subject: subject, among: shown, acts: acts, drag: $drag) { open(.subject(subject.id)) }
                    .transition(Motion.grown)
            }
            Button { naming = SubjectNaming(open: true) } label: {
                VStack(alignment: .leading, spacing: Space.s3) {
                    CourseFolder(plus: true)
                    Text("נושא חדש").font(.app(.body, .medium)).foregroundStyle(Color.text2)
                }
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("home.addSubject")
        }
        .animation(Motion.move, value: shown.map(\.id))
    }
}

/// One of the quick ways to begin, under the date.
struct QuickWay: Identifiable {
    let id: String
    let title: String
    let icon: String
    var isOff = false
    let act: () -> Void
}

/// The name of a part of the first screen, and a way from it to the whole.
private struct HomeHeading<Way: View>: View {
    let title: String
    @ViewBuilder let way: Way

    var body: some View {
        HStack(spacing: Space.s3) {
            Text(title).font(.appTitle(.heading)).foregroundStyle(Color.text).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            way
        }
        .frame(minHeight: Size.control)
        .padding(.horizontal, LibraryView.margin)
        .padding(.bottom, Space.s2)
    }
}

/// What the student learns, asked where the subjects will be, in one row: a touch on a cover makes its subject,
/// and another takes it back as long as nothing is in it.
private struct FirstSubjects: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    @Binding var picked: [String: UUID]
    let another: () -> Void

    static let offered = [("סטטיסטיקה", "blue"), ("כלכלה", "green"), ("מתמטיקה", "purple"), ("פסיכולוגיה", "pink"), ("משפטים", "orange"),
                          ("מדעי המחשב", "teal"), ("ביולוגיה", "green"), ("היסטוריה", "orange"), ("פיזיקה", "blue")]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s3) {
                Text("מה לומדים הסמסטר?").font(.appTitle(.heading)).foregroundStyle(Color.text).openingWords()
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("home.question")
                Spacer(minLength: 0)
                Button(action: another) { Text("נושא אחר").modifier(LinkLook()) }
                    .buttonStyle(PressStyle())
                    .accessibilityIdentifier("home.addSubject")
            }
            .frame(minHeight: Size.control)
            .padding(.horizontal, LibraryView.margin)
            Text("נוגעים בנושא, והוא נוסף למחברות.").font(.app(.body)).foregroundStyle(Color.text2).openingWords()
                .padding(.horizontal, LibraryView.margin)
                .padding(.bottom, Space.s4)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: Space.s4) {
                    ForEach(Self.offered, id: \.0) { name, colour in
                        let on = picked[name] != nil
                        Button { touch(name, colour) } label: {
                            cell(name, isOn: on) { CourseCover(family: CourseArt.family(of: name), tones: CourseTones(colour: colour, shade: nil)) }
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(name)
                        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                        .accessibilityIdentifier("home.offered")
                        .frame(width: LibraryGrid.folder(largeWords: textSize.isAccessibilitySize).lowerBound)
                    }
                }
                .padding(.horizontal, LibraryView.margin)
                .padding(.vertical, Space.s2) // the shadows, and the ring of a chosen one
            }
        }
        .felt(.selection, picked)
    }

    private func cell(_ name: String, isOn: Bool, @ViewBuilder cover: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Color.clear
                .aspectRatio(OpeningCover.shape, contentMode: .fit)
                .overlay { cover() }
                .clipShape(RoundedRectangle(cornerRadius: Radius.key, style: .continuous))
                .overlay(alignment: .topTrailing) { if isOn { OpeningTick(size: Space.s8).padding(Space.s2) } }
                .modifier(Lifted(high: false))
                .openingRing(isOn, corner: Radius.key)
            Text(name).font(.app(.body, .medium)).foregroundStyle(Color.text).multilineTextAlignment(.leading)
        }
        .contentShape(Rectangle())
    }

    private func touch(_ name: String, _ colour: String) {
        withAnimation(Motion.land) {
            if let id = picked[name] {
                guard !store.notebooks.contains(where: { $0.subject == id }) else { return }
                picked[name] = nil
                store.deleteSubject(id)
            } else {
                // The name first: the subject is known as chosen here from its first moment.
                picked[name] = store.createSubject(name: name, colour: colour).id
            }
        }
    }
}

/// Folders side by side, as many as fit.
struct FolderGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @ViewBuilder let content: Content

    var body: some View {
        let width = LibraryGrid.folder(largeWords: textSize.isAccessibilitySize)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: width.lowerBound, maximum: width.upperBound), spacing: Space.s7, alignment: .top)],
                  alignment: .leading, spacing: Space.s7) { content }
            // The papers of the last folder in a row show past its edge.
            .padding(.trailing, Space.s3)
    }
}

/// A subject as a folder with its name: a tap opens it, notebooks let go on it go into it, and a
/// long press offers what can be done to it.
struct FolderKey: View {
    @Environment(NotebookStore.self) private var store
    let subject: Subject
    let among: [Subject]
    let acts: SubjectActs
    @Binding var drag: SubjectDragging
    var name = "library.subject"
    let open: () -> Void

    var body: some View {
        let count = Library.notebooks(store.notebooks, on: .subject(subject.id), subjects: store.subjects).count
        Button(action: open) {
            VStack(alignment: .leading, spacing: Space.nudge) {
                CourseFolder(subject: subject, isOpen: drag.takes(subject.id)).padding(.bottom, Space.s2)
                Text(subject.name)
                    .font(.app(.body, .medium))
                    .foregroundStyle(Color.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: Space.s1) {
                    if store.locks.isOn(subject.id) { Image(icon: "lock").font(.iconTiny).accessibilityLabel("נעול") }
                    Text(Words.notebooks(count))
                }
                .font(.app(.small))
                .foregroundStyle(Color.text2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .contentShape([.dragPreview, .contextMenuPreview], RoundedRectangle(cornerRadius: Radius.surface, style: .continuous))
        .modifier(SubjectPlace(subject: subject, among: among, isRow: false, acts: acts, drag: $drag))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(subject.name) · \(Words.notebooks(count))")
        .accessibilityValue(store.locks.isOn(subject.id) ? "נעול" : "")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(name)
    }
}

/// The parts of all the notebooks, over them: a line slides under the one on screen.
struct ShelfTabs: View {
    let rows: [Library.Row]
    let shelf: Library.Shelf
    let choose: (Library.Shelf) -> Void
    @Namespace private var places

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s6) {
                ForEach(rows) { row in
                    let on = row.shelf == shelf
                    Button { choose(row.shelf) } label: {
                        Text(row.title)
                            .font(.app(.body, .medium))
                            .foregroundStyle(on ? Color.text : .text2)
                            .frame(minHeight: Size.control)
                            .overlay(alignment: .bottom) {
                                if on {
                                    Capsule().fill(Color.text)
                                        .frame(height: Size.grip.height)
                                        .matchedGeometryEffect(id: Motion.isStill ? row.title : "", in: places)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(row.label)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("library.tab")
                }
            }
            .padding(.horizontal, LibraryView.margin)
            .animation(Motion.move, value: shelf)
        }
        .background(alignment: .bottom) { Color.hair.frame(height: Size.hair) }
    }
}
