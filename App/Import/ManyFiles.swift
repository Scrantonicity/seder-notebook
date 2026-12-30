import Foundation
import PDFKit

/// A file on its way to be a notebook of its own.
nonisolated struct ComingFile: Sendable {
    /// The file as the student picked it: what a notebook that is already here is known by.
    var url: URL
    /// Its pages: the file itself, or what was made from it.
    var pdf: URL
    var password: String?
    var isLocked = false
    /// The notebook's name.
    var name: String
    /// The folders it lay in, the outermost first.
    var folders: [String] = []
}

/// A name, and what is said of it: a file that stays out with the reason, or a notebook that came in
/// without some of its pages.
struct ImportNote: Equatable {
    var name: String
    var why: String

    init(_ name: String, _ why: String) { (self.name, self.why) = (name, why) }

    init(_ name: String, _ error: any Error) {
        let advice = (error as? any LocalizedError)?.recoverySuggestion.map { ". \($0)" } ?? ""
        self.init(name, NotebookStore.isOutOfSpace(error) ? NotebookStore.noSpace : error.localizedDescription + advice)
    }
}

/// What came of an import in which each file is a notebook.
struct ImportEnd: Equatable {
    /// The notebooks that came in, and the subjects their folders put them in.
    var made: [UUID] = []
    var subjects: Set<UUID> = []
    /// How many files were in the library already.
    var here = 0
    var out: [ImportNote] = []
    /// Notebooks some of whose pages were not read.
    var partly: [ImportNote] = []
    /// It did not get to the last file: the student closed it, or there was no space left.
    var isStopped = false
}

extension NotebookStore {
    /// Brings each file in as a notebook in its place, one after the other, and all the pages of one
    /// before the next. A file that is already here is passed over, and one that does not come in
    /// never stops the others; only closing it, or no space, does.
    /// `options`: for all of them, each with its own name. `subject`: where they and their folders go.
    /// `out`: files that stayed out before this. `began` is called with the place of each, from 1.
    func importEach(_ files: [ComingFile], options: ImportOptions, under subject: UUID? = nil, out: [ImportNote] = [], began: (Int) -> Void = { _ in }) async -> ImportEnd {
        var end = ImportEnd(out: out), held = heldFiles()
        for (at, file) in files.enumerated() {
            began(at + 1)
            do {
                try Task.checkCancellation()
                let picked = try await Self.sourceName(of: file.url)
                try Task.checkCancellation()
                if held[picked, default: []].contains(where: { isWhole($0.source, in: $0.notebook) }) {
                    end.here += 1
                    continue
                }
                guard !file.isLocked else { throw ImportError.locked }
                let pdf = try await ImportPart.file(of: [ImportPart(url: file.pdf, password: file.password)])
                defer { if pdf != file.pdf { try? FileManager.default.removeItem(at: pdf) } }
                let source = pdf == file.url ? picked : try await Self.sourceName(of: pdf)
                try Task.checkCancellation()
                var options = options
                options.title = file.name
                let job = try importPDF(at: pdf, name: source, options: options, under: subject, folders: file.folders, original: picked)
                let id = job.notebookID
                end.made.append(id)
                if !file.folders.isEmpty, let place = notebook(id)?.subject { end.subjects.insert(place) }
                held[picked, default: []].append((id, source))
                // Also when it is closed meanwhile: what is said at the end is then true of every notebook.
                await job.task?.value
                if case .finished(skipped: 1...) = job.state { end.partly.append(ImportNote(file.name, job.summary)) }
            } catch {
                let why: any Error = Task.isCancelled ? ImportError.stopped : error
                end.isStopped = Task.isCancelled || Self.isOutOfSpace(error) || error as? ImportError == .noSpace
                end.out += (end.isStopped ? files[at...] : files[at...at]).map { ImportNote($0.url.lastPathComponent, why) }
                if end.isStopped { break }
            }
        }
        return end
    }

    /// The files the live notebooks show, by the name of the file that was picked.
    private func heldFiles() -> [String: [(notebook: UUID, source: String)]] {
        var held: [String: [(notebook: UUID, source: String)]] = [:]
        for notebook in liveNotebooks {
            // A template of the student's own is paper, not a file that came in.
            for source in Set(notebook.livePages.compactMap { $0.isOwn ? nil : $0.background?.source }) {
                held[notebook.originals?[source] ?? source, default: []].append((notebook.id, source))
            }
        }
        return held
    }

    /// Whether every page of `source` is in the notebook, or on its way into it. A page the student
    /// threw out is missing, and then the file comes in again: twice is less bad than not at all.
    /// One that cannot be shown was never in, and is not missed.
    private func isWhole(_ source: String, in id: UUID) -> Bool {
        guard let notebook = notebook(id), let document = try? PDFImportJob.open(sourceURL(notebook: id, source: source)) else { return false }
        let shown = Set(notebook.livePages.compactMap { !$0.isOwn && $0.background?.source == source ? $0.background?.pageIndex : nil })
        let marker = PDFImportJob.Marker(at: importMarker(id))
        let next = marker?.source == source ? marker?.nextIndex : nil
        return (0..<document.pageCount).allSatisfy { index in
            shown.contains(index) || next.map { index >= $0 } ?? false
                || PDFImportJob.page(forSlide: index, of: document, source: source, margin: .none) == nil
        }
    }
}

/// What is said at the end of such an import, by how many there are.
extension Words {
    /// "מחברת אחת נכנסה", "שתי מחברות נכנסו", "44 מחברות נכנסו"
    nonisolated static func cameIn(_ count: Int) -> String {
        switch count {
        case 1: "מחברת אחת נכנסה"
        case 2: "שתי מחברות נכנסו"
        default: "\(count) מחברות נכנסו"
        }
    }

    /// Where they are: "בנושא אחד, לפי התיקייה.", "ב־5 נושאים, לפי התיקיות."
    nonisolated static func inSubjects(_ count: Int) -> String {
        switch count {
        case 1: "בנושא אחד, לפי התיקייה."
        case 2: "בשני נושאים, לפי התיקיות."
        default: "ב־\(count) נושאים, לפי התיקיות."
        }
    }

    /// "מחברת אחת כבר הייתה כאן", "3 כבר היו כאן"
    nonisolated static func wereHere(_ count: Int) -> String { count == 1 ? "מחברת אחת כבר הייתה כאן" : "\(count) כבר היו כאן" }
    nonisolated static func notAgain(_ count: Int) -> String { count == 1 ? "לא נכנסה פעם שנייה." : "לא נכנסו פעם שנייה." }

    /// "קובץ אחד לא נכנס", "2 לא נכנסו"
    nonisolated static func stayedOut(_ count: Int) -> String { count == 1 ? "קובץ אחד לא נכנס" : "\(count) לא נכנסו" }

    /// "מחברת אחת נכנסה בלי חלק מהעמודים"
    nonisolated static func cameInPartly(_ count: Int) -> String { cameIn(count) + " בלי חלק מהעמודים" }
}
