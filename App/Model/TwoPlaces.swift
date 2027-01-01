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

/// The text that is typed straight on the page (`Render/TextStream.swift` has the rest of it).
nonisolated enum TextStream {
    /// The page's own text. A second one that came from elsewhere is a text like any other.
    static func text(in elements: [PageElement]) -> PageElement? { elements.first { $0.text?.flow != nil } }

    /// The page with `text` as its own, under all that lies on it; nil takes it away. Another text that
    /// was the page's own stays on it, as a text like any other.
    static func put(_ text: PageElement?, in elements: [PageElement]) -> [PageElement] {
        var elements = elements
        if let text, let other = elements.firstIndex(where: { $0.text?.flow != nil && $0.id != text.id }), var free = elements[other].text {
            free.flow = nil
            elements[other].kind = .text(free)
        }
        guard let at = elements.firstIndex(where: { $0.text?.flow != nil }) else {
            guard var text else { return elements }
            text.z = (elements.map(\.z).min() ?? 1) - 1
            return [text] + elements
        }
        guard var text else {
            elements.remove(at: at)
            return elements
        }
        text.z = elements[at].z
        elements[at] = text
        return elements
    }

    /// `new`, put on the page while `there` did not open, over it. What is in both is as it is in `new`.
    static func over(_ there: [PageElement], _ new: [PageElement]) -> [PageElement] {
        let own = text(in: new), ids = Set(new.map(\.id))
        let all = PageElements.adding(new.filter { $0.id != own?.id }, to: there.filter { !ids.contains($0.id) })
        return own.map { put($0, in: all) } ?? all
    }
}
