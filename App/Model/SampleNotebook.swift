#if canImport(UIKit)
import UIKit

/// The notebook a new student finds in the library, "מתחילים כאן": one page that says what to
/// try (the pen, the marker, the pages, the save state) and leaves room to try it, and a page
/// of lined paper after it. It is a notebook like any other: it can be written in, renamed
/// and deleted.
enum SampleNotebook {
    static let title = "מתחילים כאן"
    /// Set at the first launch, whatever that launch found, and never cleared.
    static let done = "welcome.done"

    /// Called at every launch. The first time, in a library that holds no notebook, not in the
    /// trash either, it makes the sample and returns it, for the card that offers it. Every
    /// other time it does nothing: someone who already has notebooks here knows the way, and a
    /// sample that was deleted stays deleted.
    static func firstLaunch(_ store: NotebookStore, defaults: UserDefaults = .standard) -> UUID? {
        guard !defaults.bool(forKey: done) else { return nil }
        // Before the work: a launch that fails here is not tried again at every launch.
        defaults.set(true, forKey: done)
        guard store.notebooks.isEmpty, let file = try? pdf() else { return nil }
        defer { try? FileManager.default.removeItem(at: file) } // the notebook has its own copy
        let options = ImportOptions(title: title, margin: .none, blankAfterEach: true, isSample: true)
        return (try? store.importPDF(at: file, options: options))?.notebookID
    }

    /// The first page as a file to import: lined paper, with the writing on its lines.
    static func pdf() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "sample-\(UUID().uuidString).pdf")
        let page = CGRect(origin: .zero, size: PageGeometry.size)
        let ink = UIColor(red: 0.102, green: 0.102, blue: 0.192, alpha: 1)
        // A right-to-left page starts at the right; the writing keeps this far from both edges.
        let inset: CGFloat = 54
        let right = NSMutableParagraphStyle()
        right.alignment = .right
        right.baseWritingDirection = .rightToLeft
        /// The ruling's line number `row`, counted from the first.
        func line(_ row: CGFloat) -> CGFloat { PaperRenderer.topMargin + row * PaperRenderer.lineSpacing }
        /// One line of writing that stands on the ruling's line `row`.
        func write(_ text: String, on row: CGFloat, size: CGFloat = 21, weight: UIFont.Weight = .regular, color: UIColor = ink) {
            let font = UIFont.systemFont(ofSize: size, weight: weight)
            (text as NSString).draw(in: CGRect(x: inset, y: line(row) - 8 - font.ascender, width: page.width - 2 * inset, height: font.lineHeight * 1.5),
                                    withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: right])
        }
        try UIGraphicsPDFRenderer(bounds: page).writePDF(to: url) { context in
            context.beginPage()
            PaperRenderer.draw(.lined, color: .white, in: context.cgContext)
            write(title, on: -0.25, size: 40, weight: .semibold)
            write("1. כותבים משהו בעט, כאן בתוך המסגרת", on: 2)
            // The frame to write in: three lines of the ruling, at the side the page starts.
            let frame = UIBezierPath(roundedRect: CGRect(x: page.width - inset - 330, y: line(2.5), width: 330, height: 3 * PaperRenderer.lineSpacing),
                                     cornerRadius: 8)
            frame.setLineDash([8, 6], count: 2, phase: 0)
            frame.lineWidth = 1.5
            UIColor(red: 0.56, green: 0.6, blue: 0.7, alpha: 1).setStroke()
            frame.stroke()
            write("2. מסמנים במרקר את המילה: ממוצע", on: 7)
            write("3. פותחים את כל הדפים בכפתור הריבועים למעלה", on: 9)
            write("4. רואים למעלה \"נשמר\"? כל קו נשמר מיד", on: 11)
            write("אפשר למחוק את המחברת הזאת כשמסיימים", on: 14, color: UIColor(white: 0.45, alpha: 1))
        }
        return url
    }
}
#endif
