import PDFKit
import PencilKit
import SwiftUI

/// Every template there is, by group: what was used last, the marked ones, the student's own,
/// and the app's. For a page that is there a tap gives it the template at once. For a new page
/// or notebook (`adding`) the sheet, its direction and its colour are chosen here too.
struct TemplatePicker: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    /// The words of the key that adds what was chosen. Nil: a tap is all it takes.
    let adding: String?
    let onChoose: (PageStyle) -> Void

    @State private var style: PageStyle
    @State private var query = ""
    @State private var group = Group.all
    @State private var pickingFile = false
    @State private var scanning = false
    /// The student's own template that is being renamed, or asked about before it goes.
    @State private var renaming: OwnTemplate?
    @State private var removing: OwnTemplate?
    @State private var name = ""
    @State private var trouble: String?

    init(adding: String? = nil, style: PageStyle, onChoose: @escaping (PageStyle) -> Void) {
        self.adding = adding
        self.onChoose = onChoose
        _style = State(initialValue: style)
    }

    /// What the row under the search narrows the screen to.
    enum Group: Hashable {
        case all, own, app(PaperForm.Group)
    }

    private var shelf: TemplateShelf { store.templates }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "תבניות") {
                Button { dismiss() } label: { Text("ביטול").modifier(LinkLook()) }
                    .padding(.leading, -Space.s2)
                    .accessibilityIdentifier("templates.close")
            } trailing: {
                HStack(spacing: Space.s2) {
                    bringing
                    if let adding {
                        Button(adding) { finish() }
                            .buttonStyle(KeyStyle(filled: true))
                            .accessibilityIdentifier("templates.add")
                    }
                }
            }
            VStack(spacing: Space.s3) {
                SearchField(query: $query, hint: "חיפוש תבנית", name: "templates")
                    .frame(maxWidth: .infinity, alignment: .leading)
                if query.isEmpty {
                    ChoiceRow(options: [(.all, "הכול"), (.app(.basic), "בסיסי"), (.app(.planning), "תכנון"), (.app(.study), "לימודים"),
                                        (.app(.personal), "אישי"), (.own, "שלי")], choice: $group)
                }
            }
            .padding(.horizontal, Space.s6)
            .padding(.vertical, Space.s4)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.s6) {
                    ForEach(shown, id: \.title) { part in
                        VStack(alignment: .leading, spacing: Space.s3) {
                            FormLabel(part.title)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: Space.steps(26), maximum: Space.steps(34)), spacing: Space.s4, alignment: .top)],
                                      alignment: .leading, spacing: Space.s5) {
                                ForEach(part.templates) { tile($0) }
                            }
                        }
                    }
                    if let nothing {
                        Text(nothing)
                            .font(.app(.body))
                            .foregroundStyle(Color.text3)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Space.s8)
                            .accessibilityIdentifier("templates.none")
                    }
                }
                .padding(.horizontal, Space.s6)
                .padding(.bottom, Space.s7)
            }
            if adding != nil { foot }
        }
        .frame(idealWidth: 720, idealHeight: 860)
        .fittedSheet()
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: PickedFile.papers) { picked in
            if let url = try? picked.get() { bring(url) }
        }
        .fullScreenCover(isPresented: $scanning) {
            DocumentScanner { pages in
                scanning = false
                guard let pages else { return trouble = "הסריקה לא הצליחה." }
                guard let first = pages.first else { return }
                do { bring(try scanPDF([first]), ours: true, name: "תבנית סרוקה") } catch { trouble = error.localizedDescription }
            }
            .ignoresSafeArea()
        }
        .alert("שם התבנית", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { one in
            TextField("שם התבנית", text: $name)
            Button("ביטול", role: .cancel) {}
            Button("שמירה") { attempt { try shelf.rename(one.id, to: name) } }
        }
        .alert("למחוק את התבנית?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { one in
            Button("ביטול", role: .cancel) {}
            Button("מחיקה", role: .destructive) { remove(one) }
        } message: { _ in
            Text("דפים שכבר נעשו ממנה נשארים כמו שהם.")
        }
        .alert(trouble ?? "", isPresented: Binding(get: { trouble != nil }, set: { if !$0 { trouble = nil } })) {
            Button("סגירה") {}
        }
    }

    // MARK: What is shown

    private struct Part {
        let title: String
        let templates: [Template]
    }

    private var shown: [Part] {
        if !query.trimmingCharacters(in: .whitespaces).isEmpty { return [Part(title: "תוצאות", templates: shelf.search(query))].filter { !$0.templates.isEmpty } }
        let own = Part(title: "שלי", templates: shelf.own.map(Template.own))
        func part(_ group: PaperForm.Group) -> Part {
            Part(title: group.title, templates: (group == .basic ? Paper.allCases.map(Template.paper) : []) + group.forms.map(Template.form))
        }
        let parts = switch group {
        case .own: [own]
        case .app(let group): [part(group)]
        case .all: [Part(title: "אחרונים", templates: shelf.recent.compactMap(shelf.template)),
                    Part(title: "מועדפים", templates: shelf.stars.compactMap(shelf.template)), own]
            + [.basic, .planning, .study, .personal].map(part)
        }
        return parts.filter { !$0.templates.isEmpty }
    }

    private var nothing: String? {
        guard shown.isEmpty else { return nil }
        return query.isEmpty ? "עוד אין תבניות שלך. אפשר להוסיף מקובץ או מסריקה, או לשמור דף מהמחברת כתבנית." : "אין תבנית בשם הזה"
    }

    private func tile(_ template: Template) -> some View {
        let chosen = style.template == template.id, starred = shelf.isStarred(template.id)
        var look = style
        look.choose(template)
        return Button { choose(template) } label: {
            PaperTile(image: shelf.sample(look), title: template.title, chosen: chosen)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("template.\(template.id)")
        .overlay(alignment: .topTrailing) {
            Button { shelf.star(!starred, template.id) } label: {
                Image(systemName: starred ? "star.fill" : "star")
                    .font(.iconSmall)
                    .foregroundStyle(starred ? Color.text : Color.text3)
                    .frame(width: Size.mark, height: Size.mark)
                    .background(Color(.systemBackground), in: Circle())
                    .overlay { Circle().strokeBorder(Color.edge) }
                    .modifier(TapTarget())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(starred ? "הסרת \(template.title) מהמועדפים" : "הוספת \(template.title) למועדפים")
            .accessibilityIdentifier("template.star.\(template.id)")
        }
        .contextMenu {
            Button("קבועה למחברות חדשות", systemImage: "pin") {
                var fresh = NewNotebook.saved()
                fresh.page = look
                fresh.save()
            }
            Button(starred ? "הסרה מהמועדפים" : "הוספה למועדפים", systemImage: starred ? "star.slash" : "star") { shelf.star(!starred, template.id) }
            if case .own(let one) = template {
                Button("שינוי שם", systemImage: "pencil") { (renaming, name) = (one, one.title) }
                Button("מחיקה", systemImage: "trash", role: .destructive) { removing = one }
            }
        }
    }

    // MARK: Choosing

    private func choose(_ template: Template) {
        style.choose(template)
        if adding == nil { finish() }
    }

    private func finish() {
        shelf.used(style.template)
        dismiss()
        onChoose(style)
    }

    /// The sheet of what is added, which way it lies, and its colour.
    private var foot: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            SheetPicker(size: $style.size, sideways: $style.sideways)
            // A page of the student's own has the colour it was made with.
            if !style.template.hasPrefix(Page.own) { PaperColors(style: $style) }
        }
        .padding(.horizontal, Space.s6)
        .padding(.vertical, Space.s4)
        .background(Color(.systemBackground))
        .overlay(alignment: .top) { Color.hair.frame(height: Size.hair) }
    }

    // MARK: The student's own

    private var bringing: some View {
        Menu {
            Button("מקובץ PDF או מתמונה", systemImage: "arrow.down.doc") { pickingFile = true }
            // Where there is a camera to scan with.
            if DocumentScanner.isSupported { Button("מסריקה", systemImage: "doc.viewfinder") { scanning = true } }
        } label: {
            Image(systemName: "plus").font(.iconBar).foregroundStyle(Color.text2).modifier(TapTarget())
        }
        .accessibilityLabel("תבנית חדשה משלך")
        .accessibilityIdentifier("templates.bring")
    }

    /// The first page of a file, as a template under the file's name.
    private func bring(_ url: URL, ours: Bool = false, name: String? = nil) {
        attempt {
            let file = try PickedFile(url, ours: ours)
            defer { file.release() }
            guard !file.isLocked else { throw Locked() }
            style.choose(.own(try shelf.add(file.document, title: name ?? file.name)))
            (query, group) = ("", .own)
        }
    }

    private struct Locked: LocalizedError {
        var errorDescription: String? { "הקובץ נעול בסיסמה. אפשר לייבא אותו למחברת, ולשמור משם דף כתבנית." }
    }

    private func remove(_ one: OwnTemplate) {
        attempt {
            try shelf.remove(one.id)
            if style.template == one.form { style.choose(Paper.lined) }
        }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { trouble = error.localizedDescription }
    }
}

extension TemplateShelf {
    /// A page of that style as it will look, `width` points wide.
    func picture(_ style: PageStyle, width: CGFloat) -> UIImage {
        var page = style.page()
        var source: PDFDocument?
        if page.isOwn, let name = page.form.map({ String($0.dropFirst(Page.own.count)) }), let size = Self.size(of: file(name)) {
            page.size = size
            page.background = PageBackground(source: name, pageIndex: 0, slideRect: CGRect(origin: .zero, size: size))
            source = PDFDocument(url: file(name))
        }
        return PageImage.image(page, ink: PKDrawing(), source: source, width: width, scale: 2)
    }

    /// The small picture a template is chosen by.
    func sample(_ style: PageStyle) -> UIImage {
        style.template.hasPrefix(Page.own) ? Self.pictures.object(forKey: style.template as NSString) ?? {
            let picture = picture(style, width: 120)
            Self.pictures.setObject(picture, forKey: style.template as NSString)
            return picture
        }() : PaperPicker.sample(style)
    }

    /// By the hash of the template, so a picture is never of another.
    private static let pictures = NSCache<NSString, UIImage>()
}

extension NotebookStore {
    /// Keeps a page as it is now, with everything on it, as a template of the student's own.
    /// A canvas that shows the page flushes first.
    /// ponytail: the ink goes in as a picture at twice the page's size, as in an exported PDF.
    @discardableResult
    func keepAsTemplate(_ page: Page, in id: UUID, title: String) throws -> OwnTemplate {
        let source = page.background.flatMap { PDFDocument(url: sourceURL(notebook: id, source: $0.source)) }
        let pdf = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: page.size)).pdfData { context in
            context.beginPage()
            PageImage.draw(page, ink: drawing(notebook: id, page: page.id), source: source, elements: elements(notebook: id, page: page.id),
                           media: mediaFolder(id), in: context.cgContext)
        }
        return try templates.add(pdf, title: title, color: page.paperColor)
    }
}

/// What a page's menu asks for with templates, until it is answered.
enum TemplateAsk: Equatable {
    /// A new page from a template, after this one.
    case after(UUID)
    /// This page as a template.
    case keep(UUID)
    /// The notebook's cover.
    case cover
}

/// The lines of a page's menu that are about its paper: a page from a template after it, the
/// page as a template, and its background alone, copied and put on other pages.
struct PaperButtons: View {
    @Environment(NotebookStore.self) private var store
    let page: UUID
    /// The pages a background is put on: this one, or all that are chosen.
    let on: [UUID]
    let notebookID: UUID
    @Binding var ask: TemplateAsk?
    /// Called after pages changed.
    var changed: () -> Void = {}

    var body: some View {
        Menu("נייר ורקע", systemImage: "doc.text") {
            Button("דף מתבנית אחרי", systemImage: "square.grid.2x2") { ask = .after(page) }
            Button("שמירה כתבנית", systemImage: "square.and.arrow.down") { ask = .keep(page) }
            Button("העתקת הרקע בלבד", systemImage: "square.on.square.dashed") { store.copyLook(of: page, in: notebookID) }
            Button("כריכת המחברת", systemImage: "book.closed") { ask = .cover }
            if store.notebook(notebookID)?.livePages.first?.id != page {
                // The first page is what the library shows.
                Button("הדף הזה ככריכה", systemImage: "book.closed") {
                    store.movePages([page], in: notebookID, toLiveIndex: 0)
                    changed()
                }
            }
            if store.look != nil {
                Button("הדבקת הרקע על הדף", systemImage: "square.on.square.dashed") {
                    store.pasteLook(on: on, in: notebookID)
                    changed()
                }
            }
        }
    }
}

/// What answers them: the templates for the new page, and a name for the page that is kept.
struct AnsweringTemplates: ViewModifier {
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Binding var ask: TemplateAsk?
    let notebookID: UUID
    let canvas: CanvasHandle
    /// Called with the page that was added.
    var added: (UUID) -> Void = { _ in }
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: open { if case .after = $0 { true } else { false } }) {
                if case .after(let id) = ask, let page = page(id) {
                    TemplatePicker(adding: "הוספה", style: PageStyle(of: page)) { style in
                        canvas.view?.flush() // the ink goes to disk in the layout it was drawn in
                        if let made = store.addPage(to: notebookID, after: id, style: style) { added(made) }
                    }
                    .presented(with: store, thumbnails)
                }
            }
            .sheet(isPresented: open { $0 == .cover }) {
                let cover = store.cover(of: notebookID)
                CoverPicker(design: Cover(name: cover?.form), tint: cover?.tint) { choice in
                    canvas.view?.flush()
                    store.setCover(choice, in: notebookID)
                }
                .presented(with: store, thumbnails)
            }
            .alert("שמירה כתבנית", isPresented: open { if case .keep = $0 { true } else { false } }) {
                TextField("שם התבנית", text: $name)
                Button("ביטול", role: .cancel) {}
                Button("שמירה") { keep() }
            } message: {
                Text("הדף, עם כל מה שכתוב בו, יופיע בתבניות שלך.")
            }
            .onChange(of: ask) { if ask != nil { name = "" } }
    }

    private func page(_ id: UUID) -> Page? { store.notebook(notebookID)?.pages.first { $0.id == id } }

    private func open(_ mine: @escaping (TemplateAsk) -> Bool) -> Binding<Bool> {
        Binding(get: { ask.map(mine) ?? false }, set: { if !$0, ask.map(mine) ?? false { ask = nil } })
    }

    private func keep() {
        guard case .keep(let id) = ask, let page = page(id) else { return }
        canvas.view?.flush()
        do { try store.keepAsTemplate(page, in: notebookID, title: name) } catch { store.lastError = "התבנית לא נשמרה: \(error.localizedDescription)" }
    }
}
