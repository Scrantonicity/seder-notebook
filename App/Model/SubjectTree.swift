import Foundation

/// Subjects inside subjects. Each says which one it is in (`Subject.parent`); the order among those
/// in one place is their order in the store's list. A subject whose place is no longer there
/// stands by itself, so that nothing under it is out of reach.
extension Library {
    /// How deep subjects go, one inside another.
    nonisolated static let levels = 6

    /// A subject in its place in the tree.
    nonisolated struct Branch: Identifiable, Hashable, Sendable {
        let subject: Subject
        /// How many subjects it is inside of.
        let level: Int
        /// Whether there are subjects in it.
        let opens: Bool
        var id: UUID { subject.id }
    }

    /// The subjects read from the top: each one, then those in it. Of a `closed` one, only itself.
    static func tree(_ subjects: [Subject], closed: Set<UUID> = []) -> [Branch] {
        let known = Set(subjects.map(\.id))
        let under = Dictionary(grouping: subjects) { subject in subject.parent.flatMap { known.contains($0) ? $0 : nil } }
        var seen: Set<UUID> = [], tree: [Branch] = []
        func add(_ subject: Subject, _ level: Int, _ shown: Bool) {
            guard seen.insert(subject.id).inserted else { return }
            let inner = under[subject.id] ?? []
            if shown { tree.append(Branch(subject: subject, level: level, opens: !inner.isEmpty)) }
            for one in inner { add(one, level + 1, shown && !closed.contains(subject.id)) }
        }
        for subject in subjects where subject.parent.map({ !known.contains($0) }) ?? true { add(subject, 0, true) }
        // A ring of subjects, each in the next, which only a damaged file can hold.
        for subject in subjects { add(subject, 0, true) }
        return tree
    }

    /// The subject and every one inside it, at any depth.
    static func inside(_ id: UUID, _ subjects: [Subject]) -> Set<UUID> {
        var found: Set<UUID> = [id]
        while case let more = subjects.filter({ $0.parent.map(found.contains) ?? false && !found.contains($0.id) }), !more.isEmpty {
            found.formUnion(more.map(\.id))
        }
        return found
    }

    /// Whether the subject can go into `parent` (nil: out of all): not into itself, and not too deep.
    static func canMove(_ id: UUID, into parent: UUID?, _ subjects: [Subject]) -> Bool {
        guard let parent else { return true }
        let tree = tree(subjects), inner = inside(id, subjects)
        guard !inner.contains(parent), let above = tree.first(where: { $0.id == parent })?.level else { return false }
        let levels = tree.filter { inner.contains($0.id) }.map(\.level)
        return above + 2 + (levels.max() ?? 0) - (levels.min() ?? 0) <= Self.levels
    }

    /// The names of the subjects on the way to each one, and its own: "לימודים › סטטיסטיקה".
    static func paths(_ subjects: [Subject]) -> [UUID: String] {
        var paths: [UUID: String] = [:]
        for branch in tree(subjects) {
            let above = branch.level > 0 ? branch.subject.parent.flatMap { paths[$0] } : nil
            paths[branch.id] = above.map { "\($0) › \(branch.subject.name)" } ?? branch.subject.name
        }
        return paths
    }
}

extension NotebookStore {
    /// Puts a subject inside another, after those that are in it already, or out of all (nil).
    func moveSubject(_ id: UUID, into parent: UUID?) {
        guard Library.canMove(id, into: parent, subjects), var moved = subjects.first(where: { $0.id == id }), moved.parent != parent else { return }
        moved.parent = parent
        changeSubjects(subjects.filter { $0.id != id } + [moved])
    }

    /// Reorders the subjects as a list on screen reports a move: the ones at `fromOffsets` go, in
    /// their order, to where `toOffset` was before the move. `shown` is what the list shows, when
    /// that is not every subject in order. Where a place can belong to more than one subject, what
    /// is moved stays in the one it was in, and otherwise goes to where the one under it is.
    func moveSubject(fromOffsets: IndexSet, toOffset: Int, among shown: [Subject]? = nil) {
        let shown = shown ?? subjects
        let moving = fromOffsets.filter(shown.indices.contains).map { shown[$0].id }
        guard !moving.isEmpty else { return }
        let going = moving.reduce(into: Set<UUID>()) { $0.formUnion(Library.inside($1, subjects)) }
        let staying = shown.indices.filter { !going.contains(shown[$0].id) }
        let place = staying.filter { $0 < toOffset }.count
        let above = place > 0 ? shown[staying[place - 1]] : nil, next = place < staying.count ? shown[staying[place]] : nil
        let level = next.map { chain(to: $0.id).count - 1 } ?? 0
        // Each subject the place can be in: of the one above, those it is in down to the level of the next.
        let can = chain(to: above?.id).map(\.parent).enumerated().filter { $0.offset >= level }.map(\.element)
        var order = subjects.filter { !moving.contains($0.id) }
        var at = next.flatMap { next in order.firstIndex { $0.id == next.id } } ?? order.count
        for id in moving {
            guard var moved = subjects.first(where: { $0.id == id }) else { continue }
            let parent = can.contains(moved.parent) ? moved.parent : next?.parent
            guard Library.canMove(id, into: parent, subjects) else { return }
            moved.parent = parent
            if next == nil || next?.parent != parent { at = order.count }
            order.insert(moved, at: at)
            at += 1
        }
        changeSubjects(order)
    }

    /// The subjects in the order of their names, each in its place in the tree.
    func sortSubjects() {
        changeSubjects(subjects.enumerated().sorted { a, b in
            let order = Library.nameOrder(a.element.name, b.element.name)
            return order == .orderedSame ? a.offset < b.offset : order == .orderedAscending
        }.map(\.element))
    }

    /// Removes the subject. What is in it moves up to the subject it was in, or stands by itself:
    /// notebooks, live or in the trash, with everything in them, and subjects. `withNotebooks`:
    /// the notebooks in it, at any depth, go to the trash, and the subjects in it go with it.
    func deleteSubject(_ id: UUID, withNotebooks: Bool = false) {
        guard let subject = subjects.first(where: { $0.id == id }) else { return }
        let gone = withNotebooks ? Library.inside(id, subjects) : [id]
        let inIt = notebooks.filter { $0.subject.map(gone.contains) ?? false }
        if withNotebooks { trashNotebooks(inIt.filter { $0.deletedAt == nil }.map(\.id)) }
        let above = subject.parent.flatMap { parent in subjects.contains { $0.id == parent } ? parent : nil }
        changeSubjects(subjects.filter { !gone.contains($0.id) }.map { one in
            var one = one
            if one.parent == id { one.parent = above }
            return one
        }, moving: inIt.map(\.id), to: above)
    }
}
