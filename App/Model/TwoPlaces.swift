import Foundation

extension PageElements {
    /// `now` with the change that led from `old` to `new` made in it, and nothing else touched:
    /// what lay in neither stays. So a step taken back in one place, or a text typed there, takes
    /// nothing from the page that was put on it in another place where the notebook is open.
    /// When nothing else happened to the page, `now` is `old` and what comes out is `new`.
    static func changed(_ now: [PageElement], from old: [PageElement], to new: [PageElement]) -> [PageElement] {
        guard now != old else { return new }
        let (was, becomes) = (byID(old), byID(new))
        var result = now.compactMap { element in
            was[element.id] == becomes[element.id] ? element : becomes[element.id]
        }
        let there = Set(now.map(\.id))
        // What comes back lies where it lay, over whatever was under it.
        for (at, element) in new.enumerated() where !there.contains(element.id) && was[element.id] != element {
            result.insert(element, at: min(at, result.count))
        }
        return result
    }

    private static func byID(_ elements: [PageElement]) -> [UUID: PageElement] {
        Dictionary(elements.map { ($0.id, $0) }) { first, _ in first }
    }
}
