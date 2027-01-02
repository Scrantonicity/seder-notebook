import CoreGraphics
import Foundation
import Observation
import SwiftUI

/// A search inside the open notebook: the words, the places they are at, and the place the
/// student stands on. It can be narrowed to one kind of place.
@Observable
final class FindSession {
    var isOpen = false
    /// How high its bar stands over the page: the page begins under it.
    var height: CGFloat = 0
    var query = ""
    /// The places found, of the kind it is narrowed to.
    private(set) var hits: [FindHit] = []
    /// Every place found. The kinds there are to choose from come from it.
    private var all: [FindHit] = []
    private(set) var kind: FindKind?
    private(set) var at = 0
    /// Counts the times the student should be brought to `current`. A page that was changed or
    /// read meanwhile adds places and brings nobody anywhere: they may be writing.
    private(set) var jumps = 0
    /// The words that were searched last; `hits` answers them.
    private(set) var searched = ""
    /// The search opens with the notebook, from a search in the library. If the words are only in
    /// the notebook's name there is nothing to show in it, and the bar closes again.
    @ObservationIgnored private var tentative = false
    @ObservationIgnored private let finder: Finder

    init(query: String = "", finder: Finder = .shared) {
        self.finder = finder
        self.query = query
        isOpen = !query.isEmpty
        tentative = isOpen
    }

    var current: FindHit? { hits.indices.contains(at) ? hits[at] : nil }
    /// The words are there, and nothing answers them.
    var isEmpty: Bool { !words.isEmpty && searched == query && hits.isEmpty }
    private var words: String { FoldedText(query).string }
    /// The kinds of places the words are in. Fewer than two leave nothing to choose.
    var kinds: [FindKind] { FindKind.allCases.filter { kind in all.contains { $0.kind == kind } } }
    /// The pages the words are on, for the strip; nil while nothing is being looked for.
    var pages: Set<UUID>? { isOpen && !words.isEmpty && searched == query ? Set(hits.map(\.page)) : nil }

    /// Looks for the words in the notebook as it is now. A new word starts from the page the
    /// student is on; the same word in a notebook that changed stays where it stood.
    func search(in notebook: FindNotebook, from page: UUID?, order: [UUID]) async {
        guard isOpen else { return }
        let asked = query
        let found = await finder.hits(asked, in: notebook)
        guard !Task.isCancelled, asked == query else { return }
        let stood = searched == asked ? current : nil, page = stood?.page ?? page
        (all, searched) = (found, asked)
        // Nothing of that kind any more: what was found is not hidden behind an old choice.
        if let kind, !kinds.contains(kind) { self.kind = nil }
        hits = narrowed
        at = stood.flatMap { hits.firstIndex(of: $0) } ?? Self.first(in: hits, from: tentative ? nil : page, order: order)
        if stood == nil, !hits.isEmpty { jumps += 1 }
        if tentative, found.isEmpty { close() }
        tentative = false
    }

    private var narrowed: [FindHit] { kind.map { kind in all.filter { $0.kind == kind } } ?? all }

    /// Leaves only the places of one kind, or with nil all of them again. The place the student
    /// stands on stays when it is one of them.
    func narrow(to kind: FindKind?) {
        let stood = current
        self.kind = kind
        hits = narrowed
        at = stood.flatMap { hits.firstIndex(of: $0) } ?? 0
        if current != stood { jumps += 1 }
    }

    /// The first place on `page` or after it; from the end the search goes on at the beginning.
    static func first(in hits: [FindHit], from page: UUID?, order: [UUID]) -> Int {
        guard let page, let start = order.firstIndex(of: page) else { return 0 }
        let after = Set(order[start...])
        return hits.firstIndex { after.contains($0.page) } ?? 0
    }

    /// To the next place, or with -1 to the one before; around at both ends.
    func step(_ by: Int) {
        guard !hits.isEmpty else { return }
        at = (at + by + hits.count) % hits.count
        jumps += 1
    }

    /// To the first place on `page`, as after a tap on it in the strip.
    func stand(on page: UUID) {
        if current?.page != page, let first = hits.firstIndex(where: { $0.page == page }) { (at, jumps) = (first, jumps + 1) }
    }

    func open() {
        (isOpen, tentative) = (true, false)
    }

    func close() {
        (isOpen, tentative) = (false, false)
        (all, hits, at, searched, kind) = ([], [], 0, "", nil)
        Task { await finder.close() }
    }

    /// The marks on the pages around `page` and on the page of the place the student stands on.
    /// Only these: a word that is everywhere is not measured in three hundred pages to show one.
    func marks(around page: UUID?, in notebook: Notebook, folder: URL) async -> FindMarks.Marks {
        let live = notebook.livePages
        let middle = live.firstIndex { $0.id == page } ?? 0
        var near = Set(live[max(0, middle - 2)..<min(live.count, middle + 3)].map(\.id))
        let current = current
        if let current { near.insert(current.page) }
        var marks = FindMarks.Marks()
        let hits = hits
        for page in live where near.contains(page.id) {
            let onPage = hits.filter { $0.page == page.id }
            guard !onPage.isEmpty, !Task.isCancelled else { continue }
            let rects = await finder.rects(of: onPage, on: page, in: folder)
            marks.pages[page.id] = rects.flatMap { $0 }
            if let current, let place = onPage.firstIndex(of: current) { marks.current = (page.id, rects[place]) }
        }
        return marks
    }
}

/// The bar of the search, over the page: the words, where the student stands among the places
/// found, and the keys to the next and the one before.
struct FindBar: View {
    @Bindable var find: FindSession
    let close: () -> Void
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Image(icon: "magnifyingglass")
                    .font(.iconSmall)
                    .foregroundStyle(Color.text3)
                    .padding(.leading, Space.s2)
                    .accessibilityHidden(true)
                TextField("חיפוש במחברת", text: $find.query)
                    .font(.app(.body))
                    .foregroundStyle(Color.text)
                    .focused($typing)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit {
                        find.step(1)
                        typing = true // the next return goes on to the next place
                    }
                    .padding(.horizontal, Space.s2)
                    .frame(height: Size.control)
                    .accessibilityIdentifier("find.field")
                if !find.hits.isEmpty {
                    Text(Words.found(find.at + 1, of: find.hits.count))
                        .font(.app(.small))
                        .monospacedDigit()
                        .foregroundStyle(Color.text2)
                        .fixedSize()
                        .accessibilityIdentifier("find.count")
                }
                BarKey("התוצאה הקודמת", "chevron.up") { find.step(-1) }
                    .disabled(find.hits.isEmpty)
                    .accessibilityIdentifier("find.previous")
                BarKey("התוצאה הבאה", "chevron.down") { find.step(1) }
                    .disabled(find.hits.isEmpty)
                    .accessibilityIdentifier("find.next")
                BarKey("סגירת החיפוש", "xmark", action: close)
                    .accessibilityIdentifier("find.close")
            }
            if find.kinds.count > 1 {
                ViewThatFits(in: .horizontal) {
                    kinds
                    ScrollView(.horizontal) { kinds.fixedSize() }.scrollIndicators(.hidden)
                }
                .padding(.horizontal, Space.s2)
                .padding(.bottom, Space.s2)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("איפה לחפש")
                .accessibilityIdentifier("find.kinds")
            }
            if find.isEmpty {
                Text(Words.nothingFound)
                    .font(.app(.small))
                    .foregroundStyle(Color.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Space.s2)
                    .padding(.bottom, Space.s3)
                    .accessibilityIdentifier("find.empty")
            }
        }
        .padding(.horizontal, Space.s1)
        .frame(maxWidth: 520)
        .modifier(FloatBox())
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { find.height = $0 }
        .padding(.horizontal, Space.s4)
        .onAppear { if find.query.isEmpty { typing = true } }
        .onChange(of: find.hits.count) { _, count in
            if find.isOpen, count > 0 { AccessibilityNotification.Announcement(Words.found(find.at + 1, of: count)).post() }
        }
    }

    /// Only the kinds the words were found in, and first all of them.
    private var kinds: some View {
        let options: [(FindKind?, String)] = [(nil, Words.kind(nil))] + find.kinds.map { (Optional($0), Words.kind($0)) }
        return ChoiceRow(options: options, choice: Binding(get: { find.kind }, set: { find.narrow(to: $0) }))
    }
}

/// Keeps the search, the marks on the page and the place on screen together.
struct Finding: ViewModifier {
    @Environment(NotebookStore.self) private var store
    let find: FindSession
    let notebook: Notebook
    let page: UUID?
    let canvas: CanvasHandle
    /// False while a recording is made: no other one can be opened then.
    let heard: Bool
    /// Opens a recording at a second.
    let hear: (UUID, Double) async -> Void

    private nonisolated struct Search: Equatable {
        let isOpen: Bool
        let query: String
        let notebook: FindNotebook?
    }

    private nonisolated struct Marking: Equatable {
        let hits: Int
        let words: String
        let current: FindHit?
        let page: UUID?
        let revision: Int
    }

    func body(content: Content) -> some View {
        // Nothing of the notebook is read for the search until it is open.
        let place = find.isOpen ? FindNotebook(notebook, in: store.folder(notebook.id), heard: heard) : nil
        let search = Search(isOpen: find.isOpen, query: find.query, notebook: place)
        content
            .task(id: search) {
                guard let place else { return }
                canvas.view?.flush()
                await find.search(in: place, from: page, order: notebook.livePages.map(\.id))
                // A picture or a scanned page that nobody read yet: what is in it joins what was found.
                if await Finder.shared.look(through: place) {
                    await find.search(in: place, from: page, order: notebook.livePages.map(\.id))
                }
            }
            // What was written since the last time: read a page at a time while the pen rests, and
            // each page that was read joins what was found.
            .task(id: search, priority: .utility) {
                guard let place else { return }
                while await Finder.shared.readInk(in: place, may: { await penRests() }) {
                    await find.search(in: place, from: page, order: notebook.livePages.map(\.id))
                }
            }
            .task(id: Marking(hits: find.hits.count, words: find.searched, current: find.current, page: page,
                              revision: notebook.pages.first { $0.id == find.current?.page }?.revision ?? 0)) {
                let found = await find.marks(around: page, in: notebook, folder: store.folder(notebook.id))
                if !Task.isCancelled { canvas.view?.mark(found) }
            }
            // The place the search stands on, and a new word: into sight.
            .task(id: find.jumps) {
                guard let hit = find.current else { return }
                if case .spoken(let second) = hit.piece {
                    // Not at every letter that is typed: a recording is opened from its file.
                    guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
                    return await hear(hit.page, second)
                }
                let found = await find.marks(around: hit.page, in: notebook, folder: store.folder(notebook.id))
                guard !Task.isCancelled else { return }
                canvas.view?.mark(found)
                let rects = found.current?.rects ?? []
                canvas.view?.reveal(rects.dropFirst().reduce(rects.first ?? .zero) { $0.union($1) }, on: hit.page)
            }
            // The notebook's text is read in the background as it opens, so the first search is quick.
            .task(priority: .utility) {
                await Finder.shared.prepare(FindNotebook(notebook, in: store.folder(notebook.id)))
            }
    }

    /// Waits until the pen is off the page for a moment. False when nobody waits any longer.
    private func penRests() async -> Bool {
        var changes = store.inkChanges, rested = 0
        while rested < 2 {
            guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return false }
            // The other side of the screen may be written on too: its strokes are told of in the store.
            let still = canvas.view?.things.penIsDown != true && store.inkChanges == changes
            (changes, rested) = (store.inkChanges, still ? rested + 1 : 0)
        }
        return true
    }
}
