import UIKit

/// What was typed in a notebook, by itself, for a program that edits text.
nonisolated enum TypedText {
    /// A page is 768 points wide here, and a sheet of paper 595.
    private static let onPaper: CGFloat = 595 / 768

    /// The texts of the pages in the order they are read, with a line between two of them, as rich
    /// text: the letters, the lines and the lists as they are here, a table as its cells with a tab
    /// between them, a formula as it was typed. Nil when nothing was typed.
    static func rtf(_ pages: [[PageElement]]) throws -> Data? {
        let whole = NSMutableAttributedString()
        // What a measurement says is not typed, and changes with its line.
        for element in pages.flatMap({ TextOnly.read($0.filter { $0.shape?.measure == nil }) }) {
            guard let text = element.letters, !text.string.allSatisfy(\.isWhitespace) else { continue }
            if whole.length > 0 { whole.append(NSAttributedString(string: "\n\n")) }
            whole.append(plain(text.scaled(by: onPaper)))
        }
        guard whole.length > 0 else { return nil }
        return try whole.data(from: NSRange(location: 0, length: whole.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    /// The letters as they are set on a page, with what only this app draws in a form that any
    /// program reads.
    private static func plain(_ text: TextBody) -> NSAttributedString {
        let styled = NSMutableAttributedString(attributedString: TextLayout.styled(text))
        let all = NSRange(location: 0, length: styled.length)
        styled.enumerateAttributes(in: all) { has, range, _ in
            guard let font = has[.font] as? UIFont else { return }
            styled.addAttribute(.font, value: Self.font(like: font, slanted: has[.obliqueness] != nil), range: range)
        }
        for run in text.runs.reversed() {
            guard let formula = run.look.formula else { continue }
            for at in (run.start..<min(run.start + run.length, styled.length)).reversed() where (styled.string as NSString).character(at: at) == 0xFFFC {
                styled.removeAttribute(.attachment, range: NSRange(location: at, length: 1))
                styled.replaceCharacters(in: NSRange(location: at, length: 1), with: formula)
            }
        }
        return styled
    }

    /// The system's own fonts have no name elsewhere: a common one with Hebrew letters stands for them.
    private static func font(like font: UIFont, slanted: Bool) -> UIFont {
        var traits = font.fontDescriptor.symbolicTraits.intersection([.traitBold, .traitMonoSpace])
        let family = font.familyName.hasPrefix(".") ? traits.contains(.traitMonoSpace) ? "Courier New" : "Arial" : font.familyName
        traits.remove(.traitMonoSpace)
        if slanted { traits.insert(.traitItalic) }
        let size = font.pointSize.rounded(), plain = UIFontDescriptor(fontAttributes: [.family: family])
        return UIFont(descriptor: plain.withSymbolicTraits(traits) ?? plain, size: size)
    }
}
