import Foundation
import UniformTypeIdentifiers

/// The files of an office suite that come in as pages: a document, a presentation, a spreadsheet,
/// and rich text.
nonisolated enum OfficeFile: CaseIterable, Sendable {
    /// How long a file may take. The first one waits for the system's web process to start, which took
    /// up to 24 seconds on a loaded test machine; the tests set a longer wait.
    @MainActor static var patience = Duration.seconds(60)
    /// How long the first try may take. The system's web process can stall as it starts and never end
    /// the reading, and a new one then reads the file in seconds.
    @MainActor static var firstTry = Duration.seconds(20)

    /// The most that is taken in: a file from outside is not trusted to be of a sane size.
    static let mostBytes = 300_000_000
    /// The tests set fewer, so as not to wait for 2,000 pages.
    @MainActor static var mostPages = 2_000

    case document, slides, table, text

    var types: [UTType] {
        switch self {
        case .document: ["org.openxmlformats.wordprocessingml.document", "com.microsoft.word.doc"].compactMap { UTType($0) }
        case .slides: ["org.openxmlformats.presentationml.presentation", "com.microsoft.powerpoint.ppt"].compactMap { UTType($0) }
        case .table: ["org.openxmlformats.spreadsheetml.sheet", "com.microsoft.excel.xls"].compactMap { UTType($0) }
        case .text: [.rtf]
        }
    }

    /// What the file is called on its row in the import sheet.
    var words: String {
        switch self {
        case .document: "מסמך Word"
        case .slides: "מצגת PowerPoint"
        case .table: "גיליון Excel, הגיליון הראשון"
        case .text: "מסמך RTF"
        }
    }

    /// Nil for a file of any other kind.
    init?(_ url: URL) {
        guard let type = UTType(filenameExtension: url.pathExtension),
              let kind = Self.allCases.first(where: { $0.types.contains { type.conforms(to: $0) } }) else { return nil }
        self = kind
    }
}

#if canImport(UIKit)
import PDFKit
import UIKit
import WebKit

extension OfficeFile {
    /// The file as PDF pages, in a new temporary file: a page of the slide's shape for each slide,
    /// and A4 for the rest. Made on the iPad itself: the system reads the file, and nothing in it
    /// may run a script or ask for anything from the network.
    /// Throws an `ImportError` that says why, and leaves nothing behind, when there is nothing to show.
    @MainActor func pages(of url: URL) async throws -> URL {
        let made = FileManager.default.temporaryDirectory.appending(path: "office-\(UUID().uuidString).pdf")
        do {
            let head = try Self.head(of: url)
            if head.starts(with: Data("{\\rtf".utf8)) {
                // Also what old tools save under the name of a document.
                let text = try NSAttributedString(url: url, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
                guard text.length > 0 else { throw ImportError.unreadable }
                try Self.print(UISimpleTextPrintFormatter(attributedText: text), to: made)
            } else {
                // The new files are ZIPs. One that is closed with a password is wrapped in the old
                // form, and would only wait for it.
                let isNew = url.pathExtension.lowercased().hasSuffix("x"), isOld = head.starts(with: [0xD0, 0xCF, 0x11, 0xE0])
                if isOld, try Self.isLocked(url) { throw ImportError.locked }
                guard self != .text, head.starts(with: [0x50, 0x4B, 3, 4]) || (!isNew && isOld) else { throw ImportError.unreadable }
                var reader = OfficeReader()
                do { try await reader.open(url, within: isOld ? Self.patience : min(Self.firstTry, Self.patience)) } catch ImportError.tooSlow {
                    // An old file with a password waits for it for ever, so it is not said to be slow.
                    if isOld { throw ImportError.unreadable }
                    reader = OfficeReader()
                    try await reader.open(url, within: Self.patience)
                }
                let slides = self == .slides ? await reader.slides() : []
                if slides.isEmpty {
                    try Self.print(reader.web.viewPrintFormatter(), width: await reader.width(), to: made)
                } else {
                    try await reader.write(slides.prefix(Self.mostPages), to: made)
                }
            }
            return made
        } catch {
            try? FileManager.default.removeItem(at: made)
            throw error as? ImportError ?? (NotebookStore.isOutOfSpace(error) ? .noSpace : .unreadable)
        }
    }

    private static func head(of url: URL) throws -> Data {
        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { throw ImportError.unreadable }
        guard size <= mostBytes else { throw ImportError.tooLarge }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return try file.read(upToCount: 8) ?? Data()
    }

    /// Whether a file in the old form wraps a new one that is closed with a password: what is closed
    /// is a stream of this name. An old file with a password of its own has none, and is not told from
    /// a damaged one.
    private static func isLocked(_ url: URL) throws -> Bool {
        let name = Data("EncryptedPackage\0".utf16.flatMap { [UInt8(truncatingIfNeeded: $0), 0] })
        return try Data(contentsOf: url, options: .mappedIfSafe).range(of: name) != nil
    }

    /// Prints on A4 pages, or on larger ones of the same shape where a wide table needs them: a
    /// page is always shown as wide as the notebook's, so what is wide comes out smaller, and whole.
    @MainActor private static func print(_ formatter: UIPrintFormatter, width: CGFloat = 0, to url: URL) throws {
        let sheet = PrintedSheet(scale: min(max(width / PrintedSheet.writing, 1), 4))
        sheet.addPrintFormatter(formatter, startingAtPageAt: 0)
        let count = min(sheet.numberOfPages, mostPages)
        guard count > 0 else { throw ImportError.unreadable }
        sheet.prepare(forDrawingPages: NSRange(location: 0, length: count))
        try UIGraphicsPDFRenderer(bounds: sheet.paperRect).writePDF(to: url) { context in
            for page in 0..<count {
                context.beginPage()
                sheet.drawPage(at: page, in: sheet.paperRect)
            }
        }
    }
}

/// An A4 page with a margin all round, for the system's own printing.
private nonisolated final class PrintedSheet: UIPrintPageRenderer {
    static let (paper, margin) = (CGSize(width: 595, height: 842), CGFloat(40))
    static let writing = paper.width - margin * 2
    private let scale: CGFloat

    init(scale: CGFloat) { self.scale = scale }

    override var paperRect: CGRect { CGRect(x: 0, y: 0, width: Self.paper.width * scale, height: Self.paper.height * scale) }
    override var printableRect: CGRect { paperRect.insetBy(dx: Self.margin * scale, dy: Self.margin * scale) }
}

/// Reads one office file, off the screen.
private final class OfficeReader: NSObject, WKNavigationDelegate {
    let web: WKWebView
    private var waiting: CheckedContinuation<Bool, Never>?
    private var isLate = false

    override init() {
        let setup = WKWebViewConfiguration()
        setup.websiteDataStore = .nonPersistent()
        setup.defaultWebpagePreferences.allowsContentJavaScript = false
        web = WKWebView(frame: CGRect(origin: .zero, size: PrintedSheet.paper), configuration: setup)
        super.init()
        web.navigationDelegate = self
    }

    /// Throws when the file cannot be read, has nothing in it, or takes more than `patience`.
    func open(_ url: URL, within patience: Duration) async throws {
        // Nothing is fetched from anywhere, whatever the file asks for.
        let shut = "[" + ["https?", "wss?", "ftp"].map { #"{"trigger":{"url-filter":"^\#($0)://"},"action":{"type":"block"}}"# }.joined(separator: ",") + "]"
        guard let rules = try await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "office", encodedContentRuleList: shut) else { throw ImportError.unreadable }
        web.configuration.userContentController.add(rules)
        let late = Task { [weak self] in
            try await Task.sleep(for: patience)
            self?.isLate = true
            self?.done(false)
        }
        defer { late.cancel() }
        let read = await withCheckedContinuation { waiting in
            self.waiting = waiting
            web.loadFileURL(url, allowingReadAccessTo: url)
        }
        guard read || !isLate else { throw ImportError.tooSlow }
        let something = "document.body.innerText.trim().length + document.querySelectorAll('img, svg, canvas, table').length"
        guard read, let count = await ask(something) as? Int, count > 0 else { throw ImportError.unreadable }
    }

    /// Where each slide lies in what was read. Empty when it was not read as slides.
    func slides() async -> [CGRect] {
        let places = "Array.from(document.querySelectorAll('.slide')).map(e => { const r = e.getBoundingClientRect(); return [r.x + scrollX, r.y + scrollY, r.width, r.height] })"
        return (await ask(places) as? [[Double]] ?? []).compactMap { place in
            guard place.count == 4, place[2] >= 1, place[3] >= 1 else { return nil }
            return CGRect(x: place[0], y: place[1], width: place[2], height: place[3])
        }
    }

    func width() async -> CGFloat { await ask("document.documentElement.scrollWidth") as? CGFloat ?? 0 }

    /// A page of the slide's own size for each.
    func write(_ slides: some Collection<CGRect>, to url: URL) async throws {
        let all = PDFDocument()
        for slide in slides {
            let setup = WKPDFConfiguration()
            setup.rect = slide
            guard let page = PDFDocument(data: try await web.pdf(configuration: setup))?.page(at: 0) else { throw ImportError.unreadable }
            all.insert(page, at: all.pageCount)
        }
        guard all.pageCount > 0, let data = all.dataRepresentation() else { throw ImportError.unreadable }
        try data.write(to: url) // says when there is no room, which PDFKit's own writing does not
    }

    private func ask(_ script: String) async -> Any? {
        try? await web.evaluateJavaScript(script, in: nil, contentWorld: .defaultClient)
    }

    private func done(_ read: Bool) {
        waiting?.resume(returning: read)
        waiting = nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        ["http", "https"].contains(action.request.url?.scheme?.lowercased()) ? .cancel : .allow
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done(true) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { done(false) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { done(false) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { done(false) }
}
#endif
