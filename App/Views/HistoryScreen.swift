import PDFKit
import PencilKit
import SwiftUI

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

    private var version: Version? { versions?.first { $0.id == chosen } }
    /// The newest version is the notebook as it is now: one is kept as the screen opens.
    private var isNow: Bool { chosen == versions?.first?.id }

    var body: some View {
        VStack(spacing: 0) {
            SheetBar(title: "היסטוריה") {
                Button { dismiss() } label: { Text("סיום").modifier(LinkLook()) }
                    .accessibilityIdentifier("history.done")
            } trailing: {
                if let version, !isNow { restoring(version) }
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
            .background(Color.desk)
            .id(version.id)
        }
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
