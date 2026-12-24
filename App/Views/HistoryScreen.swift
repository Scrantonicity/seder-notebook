import PDFKit
import PencilKit
import SwiftUI
import UniformTypeIdentifiers

/// The earlier versions of a notebook: the list of them at the side, the pages of the chosen
/// one beside it, and the ways to bring it back. Nothing here changes a version.
struct HistoryScreen: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let notebookID: UUID
    /// Shows a notebook that was made here instead of this one.
    let open: (UUID) -> Void

    @State private var versions: [Version]?
    @State private var chosen: UUID?
    @State private var weight = 0
    @State private var working = false
    @State private var failure: String?
    /// A line drawn round a part of a page copies it, and the pages stand still meanwhile.
    @State private var picking = false
    /// What is said of the part, on a strip over the pages.
    @State private var said: String?

    private var version: Version? { versions?.first { $0.id == chosen } }
    /// The newest version is the notebook as it is now: one is kept as the screen opens.
    private var isNow: Bool { chosen == versions?.first?.id }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "היסטוריה") {
                RoundKey("סגירה", "xmark") { dismiss() }
                    .accessibilityIdentifier("history.done")
            } trailing: {
                HStack(spacing: Space.s4) {
                    if version != nil {
                        Button { (picking, said) = (!picking, picking ? nil : "מקיפים בקו את מה שרוצים להעתיק") } label: {
                            Text(picking ? "ביטול" : "העתקת חלק").modifier(LinkLook())
                        }
                        .accessibilityIdentifier("history.part")
                    }
                    if let version, !isNow { restoring(version) }
                }
            }
            if let versions, !versions.isEmpty {
                HStack(spacing: 0) {
                    list(versions).containerRelativeFrame(.horizontal) { width, _ in min(LibraryGrid.sideBar, width * 0.42) }
                    Color.hair.frame(width: Size.hair).ignoresSafeArea(edges: .bottom)
                    pages
                }
            } else {
                ContentUnavailableView {
                    Label(versions == nil ? "רגע אחד" : "עוד אין גרסאות", systemImage: "clock.arrow.circlepath")
                } description: {
                    if versions != nil { Text(Words.historyKept) }
                }
            }
        }
        .background(Color.side.ignoresSafeArea())
        .disabled(working)
        .overlay { if working { ProgressView().controlSize(.large) } }
        .alert("זה לא הצליח", isPresented: Binding { failure != nil } set: { if !$0 { failure = nil } }) {
            Button("סגירה", role: .cancel) {}
        } message: { Text(failure ?? "") }
        .task {
            // The notebook as it is now stands first, so that nothing newer than the list exists.
            do { try await store.keepVersion(of: notebookID) } catch { failure = error.localizedDescription }
            await read()
        }
    }

    private func read() async {
        let folder = store.folder(notebookID)
        let read = await History.shared.versions(in: folder)
        weight = await History.shared.weight(of: folder)
        versions = read
        if chosen == nil || version == nil { chosen = read.first?.id }
    }

    // MARK: The list

    private func list(_ versions: [Version]) -> some View {
        let days = Dictionary(grouping: versions) { Calendar.current.startOfDay(for: $0.date) }.sorted { $0.key > $1.key }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(days, id: \.key) { day, versions in
                    FormLabel(Words.dayHead(day))
                        .padding(.top, Space.s5)
                        .padding(.bottom, Space.s1)
                        .padding(.horizontal, Space.s4)
                    ForEach(versions) { row($0) }
                }
                Text("\(Words.historyKept) עכשיו: \(ByteCountFormatter.string(fromByteCount: Int64(weight), countStyle: .file)).")
                    .font(.app(.note))
                    .foregroundStyle(Color.text2)
                    .padding(Space.s4)
                    .padding(.top, Space.s4)
            }
            .padding(.bottom, Space.s8)
        }
    }

    private func row(_ version: Version) -> some View {
        let isChosen = version.id == chosen, isFirst = version.id == versions?.first?.id
        return Button { chosen = version.id } label: {
            VStack(alignment: .leading, spacing: Space.nudge) {
                Text(isFirst ? "עכשיו" : SaveState.time(version.date)).monospacedDigit().marked(isChosen)
                let length = version.pages.first?.page.isBoard == true ? Words.board : Words.pages(version.pages.count)
                Text(version.beforeRestore == true ? "\(length), לפני שחזור" : length)
                    .font(.app(.note))
                    .foregroundStyle(Color.text2)
                    .padding(.horizontal, Space.nudge)
            }
            .padding(.horizontal, Space.s4)
            .frame(maxWidth: .infinity, minHeight: Size.toast, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("history.version")
    }

    // MARK: The pages

    @ViewBuilder private var pages: some View {
        if let version {
            let now = versions?.first?.pages ?? []
            ScrollView {
                LazyVStack(spacing: Space.s8) {
                    ForEach(Array(version.pages.enumerated()), id: \.element.id) { index, leaf in
                        VStack(spacing: Space.s2) {
                            VersionPage(leaf: leaf, folder: store.folder(notebookID), number: index + 1)
                                .overlay { if picking { PartPicker(page: leaf.page.size) { copy($0, of: leaf) } } }
                                // Who cannot draw round a part copies the page.
                                .accessibilityAction(named: "העתקת הכתב שבעמוד") { copy(PartPicker.all(leaf.page.size), of: leaf) }
                            HStack {
                                Text("עמוד \(index + 1)").font(.app(.note)).foregroundStyle(Color.text2).monospacedDigit()
                                Spacer()
                                // Only a page that is not in the notebook as it is here can come back.
                                if !isNow, !now.contains(where: { $0.id == leaf.id && $0.shows(leaf) }) {
                                    Button { bring(version, page: leaf.id) } label: { Text("החזרת הדף הזה").modifier(LinkLook()) }
                                        .accessibilityLabel("החזרת עמוד \(index + 1) מהגרסה הזאת")
                                        .accessibilityIdentifier("history.page")
                                }
                            }
                            .frame(minHeight: Size.control)
                        }
                        .frame(maxWidth: 720)
                    }
                }
                .padding(Space.s6)
                .frame(maxWidth: .infinity)
            }
            .scrollDisabled(picking)
            .background(Color.desk)
            .id(version.id)
            .overlay(alignment: .bottom) {
                if let said {
                    Text(said)
                        .font(.app(.label, .medium))
                        .foregroundStyle(Color.text)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, Space.s6)
                        .padding(.vertical, Space.s4)
                        .background(Color.box, in: RoundedRectangle(cornerRadius: Radius.surface))
                        .modifier(Lifted())
                        .padding(Space.s6)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("history.said")
                        .task(id: said) {
                            AccessibilityNotification.Announcement(said).post()
                            guard !picking, (try? await Task.sleep(for: .seconds(8))) != nil else { return }
                            self.said = nil
                        }
                }
            }
        }
    }

    /// The part goes on the clipboard as the lasso puts it there, so it comes out on a page the
    /// same way: strokes as strokes, text as text.
    private func copy(_ loop: [CGPoint], of leaf: Version.Leaf) {
        guard let part = VersionPart(in: loop, of: leaf, folder: store.folder(notebookID)) else {
            said = "אין כתב בתוך הקו. אפשר להקיף שוב"
            return
        }
        UIPasteboard.general.setItems([part.item])
        (picking, said) = (false, "הועתק. במחברת, לחיצה ארוכה על הדף ואז „הדבקה”")
    }

    // MARK: Bringing back

    private func restoring(_ version: Version) -> some View {
        Menu {
            Button("שחזור במקום המחברת", systemImage: "arrow.counterclockwise") { bring(version) }
            Button("פתיחה כמחברת נפרדת", systemImage: "doc.on.doc") {
                work {
                    guard let made = try await store.takeOut(version, of: notebookID) else { return }
                    dismiss()
                    open(made)
                }
            }
            Section { Text("מה שכתוב עכשיו נשמר גם הוא כגרסה") }
        } label: { Text("שחזור").modifier(LinkLook()) }
            .accessibilityIdentifier("history.restore")
    }

    private func bring(_ version: Version, page: UUID? = nil) {
        work {
            try await store.putBack(version, page: page, in: notebookID)
            dismiss()
        }
    }

    private func work(_ body: @escaping () async throws -> Void) {
        working = true
        Task {
            do { try await body() } catch { failure = error.localizedDescription }
            working = false
        }
    }
}

/// A page of a version, drawn from the version's own files.
struct VersionPage: View {
    let leaf: Version.Leaf
    /// The notebook's folder.
    let folder: URL
    let number: Int
    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?

    var body: some View {
        Color(.systemBackground)
            .aspectRatio(leaf.page.size.width / leaf.page.size.height, contentMode: .fit)
            .overlay { if let image { Image(uiImage: image).resizable() } }
            .clipShape(RoundedRectangle(cornerRadius: Radius.small))
            .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(Color.edge) }
            .accessibilityElement()
            .accessibilityLabel("עמוד \(number)")
            .accessibilityAddTraits(.isImage)
            .task(id: leaf) { image = await Self.draw(leaf, in: folder, scale: scale) }
    }

    @concurrent nonisolated private static func draw(_ leaf: Version.Leaf, in folder: URL, scale: CGFloat) async -> UIImage? {
        guard !Task.isCancelled else { return nil }
        let files = History.files(folder)
        func data(_ part: PageFiles.Part) -> Data? { leaf.files[part.rawValue].flatMap { try? Data(contentsOf: files.appending(path: $0)) } }
        let ink = data(.ink).flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()
        let source = leaf.page.background.flatMap { PDFDocument(url: files.appending(path: $0.source)) }
        return PageImage.image(leaf.page, ink: ink, source: source, elements: data(.elements).flatMap(PageElements.decode) ?? [],
                               media: files, width: 720, scale: scale)
    }
}

/// The line that is drawn round a part of a page.
private struct PartPicker: View {
    /// The size of the page, in its own points.
    let page: CGSize
    let done: ([CGPoint]) -> Void
    @State private var line: [CGPoint] = []

    static func all(_ page: CGSize) -> [CGPoint] {
        [.zero, CGPoint(x: page.width, y: 0), CGPoint(x: page.width, y: page.height), CGPoint(x: 0, y: page.height)]
    }

    var body: some View {
        GeometryReader { space in
            Path { $0.addLines(line) }
                .stroke(Color.link, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [6, 5]))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { line.append($0.location) }
                    .onEnded { _ in
                        let scale = page.width / max(space.size.width, 1)
                        done(line.map { CGPoint(x: $0.x * scale, y: $0.y * scale) })
                        line = []
                    })
        }
        // A page is measured from its left edge in every language.
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

/// What a loop on a page of a version takes, ready for the clipboard. Nil: nothing is in it.
struct VersionPart {
    let item: [String: Any]

    init?(in loop: [CGPoint], of leaf: Version.Leaf, folder: URL) {
        let files = History.files(folder)
        func data(_ part: PageFiles.Part) -> Data? { leaf.files[part.rawValue].flatMap { try? Data(contentsOf: files.appending(path: $0)) } }
        let all = data(.ink).flatMap { try? PKDrawing(data: $0) } ?? PKDrawing(), laid = data(.elements).flatMap(PageElements.decode) ?? []
        // What is shown of a board is the part that is written on, wherever on the board that is.
        let size = leaf.page.size, part = PageImage.part(of: leaf.page, ink: all, elements: laid, sheet: size), strokes = all.strokes
        let loop = loop.map { CGPoint(x: part.minX + $0.x / size.width * part.width, y: part.minY + $0.y / size.height * part.height) }
        let ink = PKDrawing(strokes: InkPick.touched(by: loop, in: strokes).map { strokes[$0] })
        var media: [String: Data] = [:]
        let things = PageSelection.things(in: loop, of: laid).filter { thing in
            guard let file = thing.pictureFile else { return true }
            // Without its file a picture would come out empty.
            if media[file] == nil { media[file] = try? Data(contentsOf: files.appending(path: file)) }
            return media[file] != nil
        }
        let boxes = things.map { ElementGeometry.bounds(of: $0).insetBy(dx: -Thing.turnStem, dy: -Thing.turnStem) }
            + (ink.strokes.isEmpty ? [] : [ink.bounds.insetBy(dx: -2, dy: -2)])
        guard let first = boxes.first, let elements = try? PageElements.encode(things),
              let copied = try? PropertyListEncoder().encode(LassoLayer.Copied(ink: ink.dataRepresentation(), things: elements, media: media)) else { return nil }
        var item: [String: Any] = [LassoLayer.Copied.type: copied]
        let bounds = boxes.dropFirst().reduce(first) { $0.union($1) }.integral
        let look = LassoLayer.Look(ink: ink, things: things, paper: leaf.page.paperColor, media: files, bounds: bounds, scale: 2,
                                   traits: UITraitCollection(userInterfaceStyle: .light))
        if let png = look.image().pngData() { item[UTType.png.identifier] = png }
        let words = PageElements.pile(things).compactMap { $0.letters?.string }.filter { !ElementLayer.isBlank($0) }
        if !words.isEmpty { item[UTType.utf8PlainText.identifier] = words.joined(separator: "\n") }
        self.item = item
    }
}

/// Keeps versions of the notebook that is open: as it opens, every ten minutes, when the app
/// leaves the screen and as the notebook closes. A moment at which nothing had changed adds none.
struct KeepsHistory: ViewModifier {
    @Environment(NotebookStore.self) private var store
    @Environment(\.scenePhase) private var phase
    let notebookID: UUID
    /// What is on the canvas goes to disk.
    let flush: () -> Void

    func body(content: Content) -> some View {
        content
            .task(id: notebookID) {
                repeat {
                    flush()
                    // A version that could not be kept is not a loss of anything written, and the
                    // screen of the versions says why. The next moment tries again.
                    _ = try? await store.keepVersion(of: notebookID)
                } while (try? await Task.sleep(for: .seconds(600))) != nil
            }
            .onChange(of: phase) { if phase == .background { keep() } }
            .onDisappear { keep() }
    }

    private func keep() {
        flush()
        let id = notebookID, store = store
        beforeLeaving("history") { _ = try? await store.keepVersion(of: id) }
    }
}

/// Asks the system for the time some work takes, since the app may be on its way out.
func beforeLeaving(_ reason: String, _ work: @escaping @MainActor () async -> Void) {
    ProcessInfo.processInfo.performExpiringActivity(withReason: reason) { expired in
        guard !expired else { return }
        let done = DispatchSemaphore(value: 0)
        Task { @MainActor in
            await work()
            done.signal()
        }
        done.wait()
    }
}
