import Foundation

/// Pages as a person writes them: "1-5, 8, 11-13".
nonisolated enum PageRange {
    /// The pages asked for by their places from 0, in the file's order and each once. Nil when
    /// something in the text is not a page of the `count` there are.
    static func places(_ text: String, of count: Int) -> [Int]? {
        var places: Set<Int> = []
        let parts = text.split(whereSeparator: { ",;،".contains($0) }).map { $0.filter { !$0.isWhitespace } }.filter { !$0.isEmpty }
        for part in parts {
            // A hyphen, a dash of either length, and the Hebrew maqaf all say "to".
            let ends = part.split(omittingEmptySubsequences: false, whereSeparator: { "-–—־".contains($0) }).map { Int($0) }
            guard (1...2).contains(ends.count), let first = ends[0], let last = ends[ends.count - 1] else { return nil }
            // "8-5" is what comes of typing a range in a line that runs from the right.
            let (from, to) = (min(first, last), max(first, last))
            guard from >= 1, to <= count else { return nil }
            places.formUnion((from - 1)...(to - 1))
        }
        return places.isEmpty ? nil : places.sorted()
    }
}
