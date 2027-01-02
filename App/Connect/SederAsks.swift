import CoreGraphics
import Foundation

// A question the student chose on the platform to solve by hand: it waits in the library, and
// becomes a page to write on when they open it. It never opens by itself.

extension SederDesk {
    /// What waits for the student, the newest first.
    var waiting: [PenAsk] { isShown ? asks.filter { !opened.contains($0.id) } : [] }

    // MARK: Asking

    /// The app came to the front: the student may have just chosen a question.
    func wakeAsks() { (asksStirred, asksAsked, asksRest, handNext) = (now(), .distantPast, false, .distantPast) }

    /// Nothing goes in or out while the student writes.
    var isPenDown: Bool { pens.values.contains { $0() } }

    /// Every quarter of a minute, and every minute once ten passed with nothing new.
    var askEvery: TimeInterval { isOld(asksStirred) ? 60 : 15 }

    /// Asks when it is time to, and says in how many seconds to look again. Every window calls it,
    /// and together they ask no more than one does.
    func lookForAsks() async -> TimeInterval {
        guard connection.state == .connected else { return 5 }
        guard !isPenDown else { return 1 }
        sendWaiting()
        guard kept.me?.can.asks == true, !asksRest else { return 5 }
        let every = askEvery, since = now().timeIntervalSince(asksAsked)
        guard since < 0 || since >= every else { return max(1, every - since) }
        areAsksWanted = true
        await talk().value
        return every
    }

    /// First what the platform is yet to be told, then what it has: one call at a time, so that a
    /// list from before a question was opened never brings it back.
    @discardableResult private func talk() -> Task<Void, Never> {
        if let telling { return telling }
        let task = Task {
            defer { telling = nil }
            do {
                while !opened.isEmpty || areAsksWanted {
                    if let id = opened.first {
                        do { try await connection.ask { try await $0.opened(id) } } catch PenError.notFound, PenError.badRequest {}
                        asks.removeAll { $0.id == id }
                        opened.remove(id)
                    } else {
                        (areAsksWanted, asksAsked) = (false, now())
                        let new = try await connection.ask { try await $0.asks() }.items.filter { $0.state == .open }
                        if !Set(new.map(\.id)).isSubset(of: asks.map(\.id)) {
                            asksStirred = now()
                            await learnMe() // before it is shown, so that it opens in its course
                        }
                        if new != asks { asks = new }
                    }
                }
            } catch PenError.offline, PenError.tooOften, is CancellationError {
                areAsksWanted = false
            } catch {
                (areAsksWanted, asksRest) = (false, true)
            }
        }
        telling = task
        return task
    }

    /// The question an address of the platform leads to. Nil for any other address, and for a
    /// question that does not wait here: nothing opens then.
    func ask(at url: URL) async -> PenAsk? {
        guard let id = Self.ask(in: url), connection.state == .connected, kept.me?.can.asks == true else { return nil }
        if !asks.contains(where: { $0.id == id }) {
            areAsksWanted = true
            await talk().value
        }
        return asks.first { $0.id == id }
    }

    /// `seder-notebook://ask/<id>`
    static func ask(in url: URL) -> UUID? {
        guard url.scheme?.lowercased() == NotebookLink.scheme, url.host()?.lowercased() == "ask", url.pathComponents.count == 2 else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }

    // MARK: Its page

    /// The page that was made for the question. Nil also when it is in the trash: it then starts anew.
    func page(of ask: UUID) -> NotebookLink? {
        store.liveNotebooks.lazy.compactMap { notebook in
            notebook.livePages.first { $0.ask == ask }.map { NotebookLink(notebook: notebook.id, page: $0.id) }
        }.first
    }

    /// The page to solve it on: the one it has, or one made now. Nil when the page it is on did not
    /// come. The row then says so, and the next tap opens the question without it, as does a second
    /// tap while it is on its way.
    func open(_ ask: PenAsk) async -> NotebookLink? {
        var pdf: URL?
        if page(of: ask.id) == nil, let file = file(of: ask) {
            if let since = coming[file], now().timeIntervalSince(since) < 1 { return nil } // the second half of a double tap
            if coming[file] == nil, failed[file] == nil {
                pdf = await fetch(file)
                guard isShown, pdf != nil || failed[file] == nil else { return nil }
            }
        }
        // It may have been opened while its page was on the way.
        let had = page(of: ask.id)
        guard let place = had ?? write(ask, on: pdf) else { return nil }
        opened.insert(ask.id)
        solves(ask, printed: had == nil ? place.page : nil)
        talk()
        return place
    }

    /// The file whose page is put beside the question.
    func file(of ask: PenAsk) -> UUID? {
        guard hasFiles, let source = ask.material, source.page != nil, bare[source.id].map(isOld) ?? true else { return nil }
        return source.id
    }

    /// A notebook of its own in the course's subject: the question's words at the top, and under
    /// them the page it is on, with room to write at its side.
    private func write(_ ask: PenAsk, on pdf: URL?) -> NotebookLink? {
        let notebook = UUID(), edge: CGFloat = 32
        // Under the key that hands it back, and two lines of it over the first line of the paper.
        let words = Self.printed(ask.question ?? ask.title, in: CGRect(x: edge, y: 48, width: PageGeometry.size.width - 2 * edge, height: 0))
        let top = words.frame.maxY + edge
        var page = Page(id: UUID(), paper: .lined, paperColor: .white)
        if let pdf, let number = ask.material?.page {
            // The file is in the notebook's folder before there is a page that shows it.
            if let document = try? PDFImportJob.open(pdf),
               let source = try? store.keepSource(pdf, in: notebook),
               var shown = PDFImportJob.page(forSlide: number - 1, of: document, source: source, margin: .side) {
                shown.background?.slideRect.origin.y += top
                shown.size.height += top
                page = shown
            } else {
                store.lastError = "עמוד המקור של השאלה לא נפתח. השאלה עצמה כאן."
            }
        }
        page.size.height = max(page.size.height, PageGeometry.size.height, top + PageGeometry.size.height / 2)
        page.ask = ask.id
        store.create(id: notebook, title: ask.title, pages: [page])
        store.save([words], notebook: notebook, page: page.id)
        store.setSubject(subject(of: ask.course)?.id, notebooks: [notebook])
        return NotebookLink(notebook: notebook, page: page.id)
    }

    /// Letters the pencil and the eraser pass over, in a box as high as they are.
    private static func printed(_ text: String, in frame: CGRect) -> PageElement {
        let body = TextBody(string: text, size: 18)
        var frame = frame
        #if canImport(UIKit)
        frame.size.height = body.height(in: frame.width, now: 0)
        #else
        frame.size.height = 24 * (CGFloat(text.count) / 70).rounded(.up) // the tests that run with no screen
        #endif
        return PageElement(frame: frame, kind: .text(body), locked: true)
    }
}
