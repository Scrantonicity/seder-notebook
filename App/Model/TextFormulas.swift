import CoreGraphics
import Foundation

/// A formula among the letters of a text. While it is shown and typed it is one letter
/// (`Formula.mark`) whose look has what was typed; in the file it is `$x^2$` in the string itself,
/// and `formulas` says where. So a build that knows no formula shows what the student typed.
nonisolated extension TextBody {
    /// The text with its formulas in letters, and where in it they are.
    var spelled: (body: TextBody, formulas: [Span]) {
        guard block == nil else {
            guard case .table(var table) = block else { return (self, []) }
            table.spell()
            var body = self
            body.string = table.string
            return (body, [])
        }
        let marks = runs.flatMap { run in
            run.look.formula.map { latex in (run.start..<run.start + run.length).map { (NSRange(location: $0, length: 1), "$\(latex)$") } } ?? []
        }
        guard !marks.isEmpty else { return (self, []) }
        var body = replacing(marks)
        body.take(body.runs.map { run in
            var run = run
            run.look.formula = nil
            return run
        }.filter { $0.look != Look() })
        var moved = 0
        return (body, marks.map { mark in
            defer { moved += mark.1.utf16.count - 1 }
            return Span(start: mark.0.location + moved, length: mark.1.utf16.count)
        })
    }

    /// The text in letters alone, for another app and for whoever listens.
    var plain: String { spelled.body.string }

    /// What `spans` name in the string is a formula again. One that is not there is left as it is.
    mutating func read(formulas spans: [Span]) {
        let letters = string as NSString
        // One that reaches past the end was of other letters.
        let there = spans.filter { $0.length <= letters.length - max(0, $0.start) }
        let found = Self.ranges(there, in: letters.length).sorted { $0.location < $1.location }.reduce(into: [(NSRange, String)]()) { found, range in
            let text = letters.substring(with: range)
            guard range.length > 2, text.first == "$", text.last == "$", found.last.map({ NSMaxRange($0.0) <= range.location }) ?? true else { return }
            found.append((range, String(text.dropFirst().dropLast())))
        }
        guard !found.isEmpty else { return }
        self = replacing(found.map { ($0.0, Formula.mark) })
        var moved = 0
        for (range, latex) in found {
            take(dressed(NSRange(location: range.location - moved, length: 1)) { $0.formula = latex })
            moved += range.length - 1
        }
    }

    /// The text with other letters in `places`, which follow one another; every look stays by its letters.
    private func replacing(_ places: [(range: NSRange, text: String)]) -> TextBody {
        func moved(_ at: Int) -> Int {
            places.reduce(at) { to, place in
                if NSMaxRange(place.range) <= at { return to + place.text.utf16.count - place.range.length }
                return at > place.range.location ? to - (at - place.range.location) : to
            }
        }
        var body = self
        let letters = NSMutableString(string: string)
        for place in places.reversed() { letters.replaceCharacters(in: place.range, with: place.text) }
        body.string = letters as String
        body.take(runs.compactMap { run in
            let (start, end) = (moved(run.start), moved(run.start + run.length))
            return end > start ? Run(start: start, length: end - start, look: run.look) : nil
        })
        return body
    }

    /// The formula that ends where `$` is typed at `at`: from the `$` before it in its line, when
    /// what is between them is one. An amount of money is none, so it has to have a sign of a formula.
    func formula(closedAt at: Int) -> (range: NSRange, latex: String)? {
        let before = (string as NSString).substring(to: at) as NSString
        let line = before.lineRange(for: NSRange(location: at, length: 0))
        let open = before.range(of: "$", options: .backwards, range: line)
        guard open.location != NSNotFound else { return nil }
        let latex = before.substring(from: open.location + 1).trimmingCharacters(in: .whitespaces)
        guard latex.contains(where: { "\\^_=+/".contains($0) }), !latex.contains(Formula.mark), (try? Formula(latex)) != nil else { return nil }
        return (NSRange(location: open.location, length: at - open.location), latex)
    }
}

nonisolated extension TableBody {
    fileprivate mutating func spell() {
        for row in rows.indices {
            for column in columns.indices {
                let place = Place(row: row, column: column)
                self[place] = self[place].spelled.body
            }
        }
    }
}

nonisolated extension FormulaLayout {
    private final class Kept { let layout: FormulaLayout?; init(_ layout: FormulaLayout?) { self.layout = layout } }
    /// A page is drawn again at every zoom, and a text at every letter: its formulas are set once.
    private nonisolated(unsafe) static let kept: NSCache<NSString, Kept> = { // it is safe to use from anywhere
        let cache = NSCache<NSString, Kept>()
        cache.countLimit = 500
        return cache
    }()

    /// Nil for what is no formula.
    static func of(_ latex: String, size: CGFloat, alone: Bool) -> FormulaLayout? {
        let key = "\(alone) \(size) \(latex)" as NSString
        if let kept = kept.object(forKey: key) { return kept.layout }
        let layout = (try? Formula(latex)).map { FormulaLayout($0, size: size, alone: alone) }
        kept.setObject(Kept(layout), forKey: key)
        return layout
    }
}
