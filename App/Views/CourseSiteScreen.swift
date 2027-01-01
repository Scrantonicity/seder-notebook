import PDFKit
import SwiftUI
import WebKit

/// The institution's course site inside the app, tried out: signing in, a file that becomes a
/// notebook, and the courses by themselves. It is reached by five touches on the version in
/// "על האפליקציה", and keeps nothing but the site's own address, as `CourseSite` cuts it.
struct CourseSiteScreen: View {
    private enum Part: Hashable { case site, courses, happened }

    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("courseSite.address") private var kept = ""
    @State private var typed = ""
    @State private var isWrong = false
    @State private var visit: CourseSiteVisit?
    @State private var part = Part.site
    /// The first page is long in coming, and the student is told so.
    @State private var isLate = false
    @State private var courses: [CourseSiteReader.Course]?
    @State private var files: [Int: [CourseSiteReader.File]] = [:]
    @State private var coming: Set<String> = []
    /// The names of the notebooks that were made in this visit.
    @State private var made: [String] = []

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "ניסוי: אתר הקורסים") {
                RoundKey("סגירה", "xmark", raised: true) {
                    visit?.end()
                    dismiss()
                }
            } trailing: { EmptyView() }
            if let visit { shown(visit) } else { address }
        }
        .background(Color.ground)
        .interactiveDismissDisabled()
    }

    private var address: some View {
        Form {
            Section {
                TextField("https://", text: $typed)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .environment(\.layoutDirection, .leftToRight)
                    .onSubmit(open)
                    .accessibilityLabel("כתובת אתר הקורסים")
                    .accessibilityIdentifier("site.address")
                Button("פתיחה", action: open).accessibilityIdentifier("site.open")
            } header: {
                Text("כתובת אתר הקורסים")
            } footer: {
                Text(isWrong ? "זו לא כתובת של אתר. צריך כתובת שמתחילה ב־https." : "נכנסים כרגיל, בדף של המוסד. האפליקציה לא קוראת את הסיסמה. כשסוגרים את המסך, יוצאים מהאתר.")
                    .foregroundStyle(isWrong ? Color.caution : Color.text2)
            }
        }
        .formStyle(.grouped)
        .onAppear {
            // An earlier build kept what was typed, whole.
            kept = CourseSite(typed: kept)?.base ?? ""
            if typed.isEmpty { typed = kept }
        }
    }

    private func open() {
        guard let site = CourseSite(typed: typed) else { return isWrong = true }
        (kept, typed) = (site.base, site.base)
        let visit = CourseSiteVisit(site)
        visit.arrived = { file in Task { await make(from: file, in: visit) } }
        self.visit = visit
        visit.start()
    }

    /// A page that stands still does not go on by itself; a new window does.
    private func reopen() {
        visit?.end()
        open()
        visit?.note("נפתח מחדש, הדף הראשון לא הגיע")
    }

    @ViewBuilder private func shown(_ visit: CourseSiteVisit) -> some View {
        Picker("מה רואים", selection: $part) {
            Text("האתר").tag(Part.site)
            Text("קורסים").tag(Part.courses)
            Text("מה קרה").tag(Part.happened)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, Space.s6)
        .padding(.bottom, Space.s3)
        switch part {
        case .site:
            HStack(spacing: Space.s2) {
                Text(verbatim: visit.host).font(.app(.note)).foregroundStyle(Color.text2)
                if visit.isLoading { ProgressView().controlSize(.small) }
            }
            .padding(.bottom, Space.s2)
            if let last = made.last {
                Text("נוצרה מחברת: \(last)").font(.app(.note)).foregroundStyle(Color.text).padding(.bottom, Space.s2)
                    .accessibilityIdentifier("site.made")
            }
            if isLate, !visit.hasOpened {
                HStack(spacing: Space.s3) {
                    Text("האתר עוד לא נפתח.").font(.app(.note)).foregroundStyle(Color.text)
                    Button("פתיחה מחדש", action: reopen).accessibilityIdentifier("site.reopen")
                }
                .padding(.bottom, Space.s2)
            }
            CourseSiteWindow(web: visit.web)
                .id(ObjectIdentifier(visit))
                .task(id: ObjectIdentifier(visit)) {
                    isLate = false
                    try? await Task.sleep(for: .seconds(20))
                    if !Task.isCancelled { isLate = true }
                }
        case .courses: list(visit)
        case .happened: happened(visit)
        }
    }

    // MARK: The courses

    private func list(_ visit: CourseSiteVisit) -> some View {
        List {
            if let courses {
                if courses.isEmpty { Text("האתר לא החזיר קורסים.") }
                ForEach(courses) { course in
                    Section(course.fullname) {
                        if let files = files[course.id] {
                            if files.isEmpty { Text("אין קבצים בקורס.") }
                            ForEach(files) { file in
                                row(file.filename, id: file.fileurl.absoluteString) {
                                    if let reader = visit.reader { try await make(from: reader.download(file), in: visit) }
                                }
                            }
                        } else {
                            row("הצגת הקבצים", id: "\(course.id)") {
                                files[course.id] = try await visit.reader?.files(of: course)
                                visit.note("קבצים בקורס: \(files[course.id]?.count ?? 0)")
                            }
                        }
                    }
                }
            } else {
                Text(visit.key == .none ? "האתר לא נתן מפתח, ולכן אין רשימה. אפשר לפתוח קבצים מתוך האתר." : visit.reader == nil ? "קודם נכנסים, בלשונית \"האתר\"." : "הקורסים בדרך.")
            }
        }
        .task(id: visit.key) {
            guard courses == nil, let reader = visit.reader else { return }
            await tell(visit) {
                let me = try await reader.me()
                try await Task.sleep(for: .seconds(1)) // one question a second, whoever asks
                courses = try await reader.courses(of: me)
                visit.note("קורסים: \(courses?.count ?? 0)")
            }
        }
    }

    private func row(_ title: String, id: String, _ act: @escaping () async throws -> Void) -> some View {
        Button {
            guard coming.isEmpty, let visit else { return }
            coming.insert(id)
            Task {
                await tell(visit, act)
                coming.remove(id)
            }
        } label: {
            HStack {
                Text(title)
                Spacer()
                if coming.contains(id) { ProgressView() }
            }
        }
    }

    /// Does `act`, and what goes wrong goes to the list of what happened.
    private func tell(_ visit: CourseSiteVisit, _ act: () async throws -> Void) async {
        do { try await act() } catch is CancellationError {} catch {
            visit.note(CourseSiteVisit.told(error))
        }
    }

    /// A file that arrived becomes a notebook. The site's page in the place of a file does not.
    private func make(from file: URL, in visit: CourseSiteVisit) async {
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        do {
            let picked = try await PickedFile.open(file, ours: true)
            defer { picked.release() }
            guard !picked.isLocked else { return visit.note("הקובץ נעול בסיסמה") }
            _ = try store.importPDF(at: picked.pdf, options: ImportOptions(title: picked.name, margin: .none, blankAfterEach: false))
            made.append(picked.name)
            visit.note("נוצרה מחברת, \(picked.document.pageCount) עמודים")
        } catch { visit.note("מהקובץ לא נוצרה מחברת: \(CourseSiteVisit.told(error))") }
    }

    // MARK: What happened

    private func happened(_ visit: CourseSiteVisit) -> some View {
        List {
            Section("הבדיקות") {
                check("הכניסה הסתיימה בחלון", visit.isSignedIn)
                check("קובץ נפתח כמחברת", !made.isEmpty)
                check("הגיעה רשימת קורסים", courses?.isEmpty == false)
            }
            Section {
                ForEach(visit.moments) { Text(verbatim: line($0)).font(.app(.note)).textSelection(.enabled) }
                ShareLink(item: visit.moments.map(line).joined(separator: "\n")) { Text("שיתוף הרשימה") }
                    .accessibilityIdentifier("site.share")
            } footer: {
                Text("אין כאן סיסמה, מפתח, שם או שמות של קורסים. יש כאן כתובות של אתרים.")
            }
        }
    }

    private func check(_ what: String, _ isDone: Bool) -> some View {
        LabeledContent(what, value: isDone ? "כן" : "עוד לא")
    }

    private func line(_ moment: CourseSiteVisit.Moment) -> String { "\(Int(moment.after)) שנ׳ · \(moment.what)" }
}

private struct CourseSiteWindow: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ view: WKWebView, context: Context) {}
}
