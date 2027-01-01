import CryptoKit
import Foundation
import Observation
import PDFKit

/// A template of the student's own: a page of their notebook, or the first page of a file. It
/// is a PDF of one page, so a page that wears it is drawn, exported and zoomed as a slide is.
nonisolated struct OwnTemplate: Codable, Identifiable, Hashable, Sendable {
    /// The hash of its PDF, which is the file's name and what a page keeps in `Page.form`.
    let id: String
    var title: String
    /// The paper the ink on it is shown as on.
    var color: PaperColor
    var created: Date

    /// What a page that wears it keeps in `Page.form`.
    var form: String { Page.own + id }
}

/// Anything a page can start as: one of the papers, a form of the app, or the student's own.
nonisolated enum Template: Identifiable, Hashable, Sendable {
    case paper(Paper), form(PaperForm), own(OwnTemplate)

    /// Its name among the favourites and the recent ones.
    var id: String {
        switch self {
        case .paper(let paper): paper.rawValue
        case .form(let form): form.rawValue
        case .own(let own): own.form
        }
    }

    var title: String {
        switch self {
        case .paper(let paper): paper.title
        case .form(let form): form.title
        case .own(let own): own.title
        }
    }
}

nonisolated extension PageStyle {
    mutating func choose(_ template: Template) {
        switch template {
        case .paper(let paper): choose(paper)
        case .form(let form): choose(form)
        case .own(let own): (paper, form, color, tint) = (.blank, own.form, own.color, nil)
        }
    }

    /// The name of the template it has, as `Template.id` gives it.
    var template: String { form ?? paper.rawValue }
}

/// The templates the student made, those they marked, and those they used last.
///
/// The templates are files of their own beside the notebooks. A notebook that uses one keeps a
/// copy among its sources, so a template can be deleted and no page changes.
@Observable
final class TemplateShelf {
    private(set) var own: [OwnTemplate] = []
    /// The list is there and does not open: the templates show with no names, and nothing of them changes.
    private(set) var isUnopened = false
    /// The names of the marked ones, in the order they were marked.
    private(set) var stars: [String]
    /// The names of the ones used last, the newest first.
    private(set) var recent: [String]

    private let folder: URL
    private let defaults: UserDefaults
    private var list: URL { folder.appending(path: "templates.json") }
    private static let starsKey = "templates.stars", recentKey = "templates.recent"
    /// How many of the last used are offered.
    static let kept = 8

    /// `directory`: where the notebooks are. The folder's name is no notebook's id, so a search
    /// for lost notebooks passes over it.
    init(directory: URL, defaults: UserDefaults = .standard) {
        folder = directory.appending(path: "templates", directoryHint: .isDirectory)
        self.defaults = defaults
        stars = defaults.stringArray(forKey: Self.starsKey) ?? []
        recent = defaults.stringArray(forKey: Self.recentKey) ?? []
        read()
    }

    func file(_ id: String) -> URL { folder.appending(path: id + ".pdf") }

    /// The template of that name, when this build knows it and it is still here.
    func template(_ id: String) -> Template? {
        if let paper = Paper(rawValue: id) { return .paper(paper) }
        if let form = PaperForm(rawValue: id) { return .form(form) }
        return own.first { $0.form == id }.map(Template.own)
    }

    // MARK: Finding

    /// Every template whose name has `query` in it, the student's own first. All, for no query.
    func search(_ query: String) -> [Template] {
        let all = own.map(Template.own) + Paper.allCases.map(Template.paper) + PaperForm.allCases.map(Template.form)
        let query = query.trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? all : all.filter { $0.title.localizedCaseInsensitiveContains(query) || $0.group.contains(query) }
    }

    func isStarred(_ id: String) -> Bool { stars.contains(id) }

    func star(_ on: Bool, _ id: String) {
        stars.removeAll { $0 == id }
        if on { stars.append(id) }
        defaults.set(stars, forKey: Self.starsKey)
    }

    func used(_ id: String) {
        recent = Array(([id] + recent.filter { $0 != id }).prefix(Self.kept))
        defaults.set(recent, forKey: Self.recentKey)
    }

    // MARK: The student's own

    /// Keeps the first page of `document` as a template. Two of one page are one template, under
    /// its newest name.
    @discardableResult
    func add(_ document: PDFDocument, title: String, color: PaperColor = .white) throws -> OwnTemplate {
        let one = PDFDocument()
        guard !document.isLocked, let page = document.page(at: 0)?.copy() as? PDFPage else { throw ImportError.unreadable }
        one.insert(page, at: 0)
        guard let data = one.dataRepresentation() else { throw ImportError.unreadable }
        return try add(data, title: title, color: color)
    }

    /// Keeps a PDF of one page as a template.
    @discardableResult
    func add(_ pdf: Data, title: String, color: PaperColor) throws -> OwnTemplate {
        guard !isUnopened else { throw ListNotOpened() }
        let id = SHA256.hash(data: pdf).map { String(format: "%02x", $0) }.joined()
        guard PDFDocument(data: pdf)?.pageCount ?? 0 > 0 else { throw ImportError.unreadable }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let made = OwnTemplate(id: id, title: name.isEmpty ? Self.nameless : name, color: color, created: .now)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try pdf.write(to: file(id), options: .atomic) // before the list names it
        try write([made] + own.filter { $0.id != id })
        return made
    }

    func rename(_ id: String, to title: String) throws {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        try write(own.map { one in
            var one = one
            if one.id == id { one.title = title }
            return one
        })
    }

    func remove(_ id: String) throws {
        try write(own.filter { $0.id != id })
        try? FileManager.default.removeItem(at: file(id))
        let name = Page.own + id
        star(false, name)
        recent.removeAll { $0 == name }
        defaults.set(recent, forKey: Self.recentKey)
    }

    private static let nameless = "תבנית"

    private func write(_ templates: [OwnTemplate]) throws {
        guard !isUnopened else { throw ListNotOpened() }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(templates).write(to: list, options: .atomic)
        own = templates
    }

    /// Reads the list again when it did not open. False while it does not.
    func openAgain() -> Bool {
        if isUnopened { read() }
        return !isUnopened
    }

    /// The list, and after it every template whose file is here and the list does not name: a
    /// list that cannot be read is set aside, and loses names and not templates. One that does not open stays.
    private func read() {
        own = []
        let fm = FileManager.default
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data: Data?
        do { (data, isUnopened) = (try Data.opened(at: list), false) } catch { (data, isUnopened) = (nil, true) }
        if let data {
            if let read = try? decoder.decode([OwnTemplate].self, from: data) {
                own = read.filter { fm.fileExists(atPath: file($0.id).path(percentEncoded: false)) }
            } else {
                try? fm.moveItem(at: list, to: folder.appending(path: "templates.json.corrupt-\(Int(Date.now.timeIntervalSince1970))"))
            }
        }
        let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let found = files.filter { $0.pathExtension == "pdf" }.map { $0.deletingPathExtension().lastPathComponent }
        let lost = found.filter { id in id.count == 64 && !own.contains { $0.id == id } }.sorted()
        own += lost.map { OwnTemplate(id: $0, title: Self.nameless, color: .white, created: .now) }
    }

    /// How large a page of the notebook is that shows the first page of this PDF whole.
    nonisolated static func size(of pdf: URL) -> CGSize? {
        guard let page = CGPDFDocument(pdf as CFURL)?.page(at: 1) else { return nil }
        let box = page.getBoxRect(.cropBox), turned = page.rotationAngle % 180 != 0
        let sheet = turned ? CGSize(width: box.height, height: box.width) : box.size
        guard sheet.width > 0, sheet.height > 0 else { return nil }
        let width = PageGeometry.size.width
        return CGSize(width: width, height: (width * sheet.height / sheet.width).rounded())
    }
}

nonisolated extension Template {
    /// The names of the groups it is found under.
    var group: String {
        switch self {
        case .paper: PaperForm.Group.basic.title
        case .form(let form): form.group.title
        case .own: "שלי"
        }
    }
}
