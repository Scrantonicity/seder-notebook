import SwiftUI

// The files of a course in the page of its subject: the newest under the notebooks, and all of them
// in a sheet, with a search.

struct CourseFiles: View {
    let desk: SederDesk
    let course: UUID
    /// Opens the notebook a file is in.
    let open: (UUID) -> Void
    @Environment(NotebookStore.self) private var store
    @Environment(Thumbnails.self) private var thumbnails
    @Environment(\.scenePhase) private var phase
    @State private var asked = false
    @State private var showsAll = Launch.sample == "platform-files"

    private struct Ask: Equatable {
        let course: UUID
        let inFront: Bool
        let isOpen: Bool
    }

    var body: some View {
        let files = desk.files(of: course)
        VStack(alignment: .leading, spacing: 0) {
            if desk.hasFiles {
                Text("קבצים מהקורס").font(.appTitle(.heading)).foregroundStyle(Color.text)
                    .padding(.bottom, Space.s2)
                    .accessibilityAddTraits(.isHeader)
                if let files, !files.isEmpty {
                    CourseFileRows(files: Array(files.prefix(5)), desk: desk, course: course, open: open)
                    if files.count > 5 {
                        Button { showsAll = true } label: { Text("לכל הקבצים").modifier(LinkLook()) }
                            .buttonStyle(PressStyle())
                            .accessibilityIdentifier("course.allFiles")
                    }
                } else if files == nil, !asked || desk.asking.contains(course) {
                    ProgressView().frame(height: Size.control).accessibilityLabel("הקבצים בדרך")
                } else {
                    Text(files == nil ? "הקבצים עוד לא הגיעו." : "אין עדיין קבצים בקורס.").font(.app(.body)).foregroundStyle(Color.text2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: Ask(course: course, inFront: phase == .active, isOpen: desk.hasFiles)) {
            guard phase == .active else { return }
            await desk.askFiles(of: course)
            asked = true
        }
        .sheet(isPresented: $showsAll) {
            AllCourseFiles(desk: desk, course: course) { notebook in
                showsAll = false
                open(notebook)
            }
            .presented(with: store, thumbnails)
        }
    }
}

/// Every file of a course. There can be close to two hundred.
private struct AllCourseFiles: View {
    let desk: SederDesk
    let course: UUID
    let open: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let found = SederDesk.files(desk.files(of: course) ?? [], matching: query)
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "קבצים מהקורס") {
                RoundKey("סגירה", "xmark", raised: true) { dismiss() }
            } trailing: { EmptyView() }
            SearchField(query: $query, hint: "חיפוש לפי שם או סוג", name: "files")
                .padding(.horizontal, Space.s6)
                .padding(.vertical, Space.s3)
            ScrollView {
                if found.isEmpty {
                    Text("לא נמצאו קבצים. אפשר לנסות מילה אחרת.").font(.app(.body)).foregroundStyle(Color.text2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, Space.s3)
                }
                CourseFileRows(files: found, desk: desk, course: course, open: open)
            }
            .contentMargins(.horizontal, Space.s6, for: .scrollContent)
            .contentMargins(.bottom, Space.s9, for: .scrollContent)
            .scrollDismissesKeyboard(.immediately)
        }
    }
}

private struct CourseFileRows: View {
    let files: [PenFile]
    let desk: SederDesk
    let course: UUID
    let open: (UUID) -> Void

    var body: some View {
        let notebooks = desk.notebooks(of: files)
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(files) { file in
                Button {
                    Task {
                        if let notebook = await desk.open(file.id, title: file.title, of: course) { open(notebook) } else { Words.sayTrouble(of: file.id, desk, triesAgain: true) }
                    }
                } label: {
                    HStack(spacing: Space.s4) {
                        Image(icon: file.kind.icon).font(.iconRow).foregroundStyle(Color.text2)
                            .frame(width: Size.iconColumn)
                        VStack(alignment: .leading, spacing: Space.s1) {
                            Text(file.title).font(.app(.body, .medium)).foregroundStyle(Color.text).lineLimit(2)
                            // As it is: a line of values alone, as words to translate, is laid out left to right.
                            Text(verbatim: "\(Words.kind(file.kind)), \(Words.day(file.addedAt, now: .now))").font(.app(.note)).foregroundStyle(Color.text3)
                            if let said = Words.trouble(of: file.id, desk, triesAgain: true) { Text(said).font(.app(.note)).foregroundStyle(Color.caution) }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        if desk.coming[file.id] != nil {
                            ProgressView().accessibilityLabel("הקובץ בדרך")
                        } else if notebooks[file.id] != nil {
                            Image(icon: "book.closed").font(.iconRow).foregroundStyle(Color.text3).accessibilityLabel("יש לו מחברת")
                        }
                    }
                    .padding(.vertical, Space.s2)
                    .frame(maxWidth: .infinity, minHeight: Size.line, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("course.file")
                Color.hair.frame(height: Size.hair)
            }
        }
    }
}

extension PenFileKind {
    /// The sign beside its name. An exam and what is to be handed in have the signs of the dates ahead.
    var icon: String {
        switch self {
        case .slides, .lecture: "presentation"
        case .assignment, .handout: "checklist"
        case .pastExam: "graduationcap"
        case .summary: "note"
        case .formulaSheet: "function"
        case .syllabus: "list.bullet"
        case .announcement: "info.circle"
        case .document, .other: "doc.text"
        }
    }
}
