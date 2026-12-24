import SwiftUI
import UIKit

/// The words of the recording that is open, beside the page: a line plays its moment, the one
/// that is heard is marked, and they can be searched, copied, put right and put on pages.
struct TranscriptPanel: View {
    let desk: SoundDesk
    let notebookID: UUID
    let canvas: CanvasHandle
    /// The page the student is on: the words are put on new pages after it.
    let page: UUID?
    let close: () -> Void
    @Environment(NotebookStore.self) private var store
    @AppStorage(Transcriber.languageKey) private var language = Dictation.languages[0]
    @State private var query = ""
    /// The line that is heard now.
    @State private var heard: String?
    @State private var fixing: SpokenLine?
    @State private var text = ""

    private var words: Transcriber { desk.transcriber }

    var body: some View {
        VStack(spacing: 0) {
            if let recording = running {
                top(recording, [])
                Color.hair.frame(height: Size.hair)
                live(recording)
            } else if let recording = desk.player.recording.flatMap({ desk.shelf.book(notebookID).recording($0) }) {
                let lines = words.lines(of: recording)
                top(recording, lines)
                Color.hair.frame(height: Size.hair)
                if !lines.isEmpty { search(lines) }
                if let problem = words.problem {
                    Text(problem)
                        .font(.app(.label))
                        .foregroundStyle(Color.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(Space.s4)
                        .accessibilityIdentifier("words.problem")
                }
                if words.recording == recording.id { working } else if !words.isDone(recording) { asking(recording, begun: !lines.isEmpty) }
                if lines.isEmpty {
                    if words.isDone(recording) { note("לא נשמע דיבור בהקלטה.") }
                    Spacer(minLength: 0)
                } else {
                    list(found(in: lines))
                        .background { HeardLine(player: desk.player, lines: lines, heard: $heard) }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(.systemBackground).ignoresSafeArea(edges: .bottom))
        .onChange(of: desk.player.recording, initial: true) { _, id in
            query = ""
            words.problem = nil
            if let id { words.open(id, in: notebookID) }
        }
        .alert("תיקון השורה", isPresented: Binding(get: { fixing != nil }, set: { if !$0 { fixing = nil } }), presenting: fixing) { line in
            TextField("השורה", text: $text)
            Button("שמירה") { words.fix(line, in: notebookID, to: text) }
            Button("ביטול", role: .cancel) {}
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("words")
    }

    // MARK: While it is made

    private var running: RecordingBook.Recording? {
        guard desk.recorder.notebook == notebookID else { return nil }
        return desk.recorder.recording.flatMap { desk.shelf.book(notebookID).recording($0) }
    }

    /// The words as they are said, the last at the bottom. It follows them for as long as the
    /// student is at the bottom, and stays where they went when they are not.
    @ViewBuilder private func live(_ recording: RecordingBook.Recording) -> some View {
        let (lines, now) = (words.lines(of: recording), desk.live.now)
        if !lines.isEmpty || !now.isEmpty {
            GeometryReader { room in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(lines) { heardLine(soundTime($0.second), $0.text, Color.text) }
                        ForEach(Array(now.enumerated()), id: \.offset) { heardLine(nil, $0.element, Color.text2) }
                    }
                    .padding(.vertical, Space.s2)
                    .frame(maxWidth: .infinity, minHeight: room.size.height, alignment: .topLeading)
                }
                .defaultScrollAnchor(.bottom)
            }
        } else if let since = desk.live.since {
            TimelineView(.periodic(from: since, by: 1)) { note(LiveWords.waiting($0.date.timeIntervalSince(since))) }
            Spacer(minLength: 0)
        } else {
            note("אפשר לתמלל אחרי שההקלטה נגמרת.")
            Spacer(minLength: 0)
        }
    }

    private func heardLine(_ time: String?, _ text: String, _ colour: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
            if let time { Text(time).font(.app(.small)).monospacedDigit().foregroundStyle(Color.text3) }
            Text(text).font(.app(.label)).foregroundStyle(colour).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Space.s4)
        .padding(.vertical, Space.s2)
        .accessibilityElement(children: .combine)
    }

    // MARK: Above the lines

    private func top(_ recording: RecordingBook.Recording, _ lines: [SpokenLine]) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Space.nudge) {
                Text(recording.title).font(.app(.label, .medium)).foregroundStyle(Color.text).lineLimit(1)
                Text(recording.made.formatted(.dateTime.day().month().year().hour().minute().locale(Locale(identifier: "he"))))
                    .font(.app(.small)).foregroundStyle(Color.text2).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !lines.isEmpty {
                Menu {
                    Button("העתקת הכול", systemImage: "doc.on.doc") { copy(lines) }
                    Button("הוספה למחברת כטקסט", systemImage: "text.badge.plus") { put(lines) }
                    ForEach(Dictation.languages, id: \.self) { other in
                        Button("תמלול מחדש ב\(Transcriber.name(other))", systemImage: "arrow.clockwise") {
                            language = other
                            words.start(recording.id, in: notebookID, language: other, again: true)
                        }
                    }
                    .disabled(words.recording != nil)
                } label: {
                    Image(systemName: "ellipsis").modifier(BarKeyLook())
                }
                .accessibilityLabel("עוד פעולות בתמלול")
                .accessibilityIdentifier("words.more")
            }
            BarKey("סגירת התמלול", "xmark", action: close).accessibilityIdentifier("words.close")
        }
        .padding(.leading, Space.s4)
        .padding(.vertical, Space.s1)
    }

    private func search(_ lines: [SpokenLine]) -> some View {
        HStack(spacing: Space.s2) {
            Image(systemName: "magnifyingglass").font(.iconRow).foregroundStyle(Color.text3)
            TextField("", text: $query)
                .font(.app(.label))
                .foregroundStyle(Color.text)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .background(alignment: .leading) {
                    if query.isEmpty { Text("חיפוש בתמלול").font(.app(.label)).foregroundStyle(Color.text3).accessibilityHidden(true) }
                }
                .accessibilityLabel("חיפוש בתמלול")
                .accessibilityIdentifier("words.search")
            if !query.isEmpty {
                Text("\(found(in: lines).count)")
                    .font(.app(.small))
                    .monospacedDigit()
                    .foregroundStyle(Color.text2)
                    .accessibilityLabel("\(found(in: lines).count) שורות נמצאו")
            }
        }
        .padding(.horizontal, Space.s3)
        .frame(minHeight: Size.control)
        .background(Color.field, in: RoundedRectangle(cornerRadius: Radius.key))
        .padding(.horizontal, Space.s4)
        .padding(.top, Space.s3)
    }

    private var working: some View {
        HStack(spacing: Space.s3) {
            ProgressView(value: words.done)
                .accessibilityLabel("התמלול מתקדם")
            Button { words.stop() } label: { Text("עצירה").modifier(LinkLook()) }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("words.stop")
        }
        .padding(.leading, Space.s4)
        .padding(.trailing, Space.s2)
        .padding(.vertical, Space.s2)
    }

    private func asking(_ recording: RecordingBook.Recording, begun: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            if !begun {
                Text("התמלול נעשה באייפד עצמו. ההקלטה לא נשלחת לשום מקום.")
                    .font(.app(.label))
                    .foregroundStyle(Color.text2)
                    .fixedSize(horizontal: false, vertical: true)
                Picker("שפת ההקלטה", selection: $language) {
                    ForEach(Dictation.languages, id: \.self) { Text(Transcriber.name($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("words.language")
            }
            Button(begun ? "המשך התמלול" : "תמלול ההקלטה") { words.start(recording.id, in: notebookID, language: language) }
                .buttonStyle(KeyStyle(filled: !begun, wide: true))
                .disabled(words.recording != nil)
                .accessibilityIdentifier("words.start")
        }
        .padding(Space.s4)
    }

    private func note(_ words: String) -> some View {
        Text(words).font(.app(.label)).foregroundStyle(Color.text2).padding(Space.s4).frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: The lines

    private func found(in lines: [SpokenLine]) -> [SpokenLine] {
        let query = query.trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? lines : lines.filter { $0.text.localizedStandardContains(query) }
    }

    private func list(_ lines: [SpokenLine]) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(lines) { line in row(line).id(line.id) }
                }
                .padding(.vertical, Space.s2)
            }
            .onChange(of: heard) { _, line in
                // It follows what is heard, and not while the student looks for something.
                guard let line, query.isEmpty, desk.player.isPlaying else { return }
                withAnimation(Motion.calm) { reader.scrollTo(line, anchor: .center) }
            }
        }
    }

    private func row(_ line: SpokenLine) -> some View {
        Button {
            Task {
                await desk.player.seek(to: line.second)
                desk.player.play()
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Space.s3) {
                Text(soundTime(line.second)).font(.app(.small)).monospacedDigit().foregroundStyle(Color.text3)
                Text(line.text)
                    .font(.app(.label))
                    .foregroundStyle(Color.text)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, Space.s4)
            .padding(.vertical, Space.s2)
            .frame(minHeight: Size.control)
            .background(line.id == heard ? Color.field : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("\(line.text), \(spokenTime(line.second))")
        .accessibilityHint("ניגון מהשורה הזאת")
        .accessibilityAddTraits(line.id == heard ? .isSelected : [])
        .contextMenu {
            Button("העתקה", systemImage: "doc.on.doc") { copy([line]) }
            Button("תיקון", systemImage: "pencil") { (fixing, text) = (line, line.text) }
        }
    }

    // MARK: What is done with them

    private func copy(_ lines: [SpokenLine]) { UIPasteboard.general.string = lines.map(\.text).joined(separator: "\n") }

    private func put(_ lines: [SpokenLine]) {
        canvas.view?.flush() // the ink goes to disk in the layout it was drawn in
        if let first = store.addText(SpokenPages.fill(lines.map(\.text)), to: notebookID, after: page) {
            canvas.view?.scroll(to: first, animated: true)
        }
    }
}

/// Finds the line that is heard. Apart from the panel, so that the lines are not drawn anew
/// with every moment that passes.
private struct HeardLine: View {
    let player: Player
    let lines: [SpokenLine]
    @Binding var heard: String?

    var body: some View {
        let now = lines.last { $0.second <= player.second + 0.05 }?.id
        Color.clear.onChange(of: now, initial: true) { heard = now }
    }
}

/// Long words shared out between pages.
enum SpokenPages {
    /// Where a text sits on a page, in the page's own points.
    static let box = CGRect(origin: .zero, size: PageGeometry.size).insetBy(dx: 72, dy: 88)
    static let size: CGFloat = 12

    /// Each line begins a line of the page, so their heights add up.
    static func fill(_ lines: [String]) -> [TextBody] {
        var pages: [[String]] = []
        var left: CGFloat = 0
        for line in lines {
            let height = TextLayout(TextBody(string: line, size: size), width: box.width).height
            if pages.isEmpty || height > left {
                pages.append([])
                left = box.height
            }
            pages[pages.count - 1].append(line)
            left -= height
        }
        return pages.map { TextBody(string: $0.joined(separator: "\n"), size: size) }
    }
}

extension NotebookStore {
    /// New pages after `page`, a text on each. The first of them, or nil when none was made.
    func addText(_ texts: [TextBody], to notebook: UUID, after page: UUID?) -> UUID? {
        var (first, last) = (UUID?.none, page)
        for text in texts {
            guard let added = addPage(to: notebook, after: last) else { break }
            let height = TextLayout(text, width: SpokenPages.box.width).height
            save([PageElement(frame: CGRect(x: SpokenPages.box.minX, y: SpokenPages.box.minY, width: SpokenPages.box.width, height: height), kind: .text(text))],
                 notebook: notebook, page: added)
            (first, last) = (first ?? added, added)
        }
        return first
    }
}
