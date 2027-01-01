import SwiftUI

/// Looks for questions chosen on the platform, while this window is in front.
struct AsksCome: ViewModifier {
    let desk: SederDesk?
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content.task(id: phase) {
            guard let desk, phase == .active else { return }
            desk.wakeAsks()
            while !Task.isCancelled {
                let wait = await desk.lookForAsks()
                try? await Task.sleep(for: .seconds(wait))
            }
        }
    }
}

/// Over the notebooks: the newest question that waits to be solved by hand, and the key that makes
/// its page. The next one takes its place when it was opened.
struct AskRow: View {
    let desk: SederDesk
    let open: (NotebookLink) -> Void
    @Environment(\.dynamicTypeSize) private var letters

    var body: some View {
        let waiting = desk.waiting
        VStack(spacing: 0) {
            if let ask = waiting.first {
                let file = desk.file(of: ask)
                let comes = file.map { desk.coming[$0] != nil } ?? false, failed = file.map { desk.failed[$0] != nil } ?? false
                let row = letters.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s1)) : AnyLayout(HStackLayout(spacing: Space.s3))
                row {
                    VStack(alignment: .leading, spacing: Space.s1) {
                        Text(waiting.count == 1 ? "שאלה מחכה לך" : "שאלה מחכה לך, ועוד \(waiting.count - 1)")
                            .font(.app(.note)).foregroundStyle(Color.text2)
                        Text(ask.title).font(.app(.body, .medium)).foregroundStyle(Color.text).lineLimit(2)
                        if failed {
                            Text("עמוד המקור לא הגיע. אפשר לפתוח את השאלה בלעדיו.").font(.app(.note)).foregroundStyle(Color.caution)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: Space.s2)
                    Button { Task { if let place = await desk.open(ask) { open(place) } } } label: {
                        Text(comes ? "רגע, מביא…" : "לפתור").modifier(LinkLook())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(comes ? "השאלה בדרך" : "לפתור: \(ask.title)")
                    .accessibilityIdentifier("library.ask")
                }
                .padding(.vertical, Space.s2)
                .padding(.leading, Space.s4)
                .padding(.trailing, Space.s2)
                .frame(maxWidth: .infinity, minHeight: Size.control, alignment: .leading)
                .overlay { RoundedRectangle(cornerRadius: Radius.key).strokeBorder(Color.edge) }
                .padding(.horizontal, LibraryView.margin)
                .padding(.bottom, Space.s5)
                .transition(.opacity)
            }
        }
        .animation(Motion.calm, value: waiting)
    }
}

/// In a notebook: that a question waits in the library, and no more. It takes no touch. It also
/// tells the desk when the pencil of this notebook is down. A view of its own, so that a question
/// that comes draws nothing else again.
struct AskMark: View {
    let desk: SederDesk
    let canvas: CanvasHandle
    let isHidden: Bool
    /// The question of the page on screen. Where its key shows there is no mark: the two would cover the question's words.
    let ask: UUID?

    var body: some View {
        VStack(spacing: 0) {
            if !isHidden, !desk.waiting.isEmpty, desk.handState(ask) == nil {
                Label("שאלה מחכה לך", systemImage: "tray")
                    .font(.app(.note))
                    .foregroundStyle(Color.text2)
                    .padding(.horizontal, Space.s3)
                    .padding(.vertical, Space.s1)
                    .background(Color.box, in: RoundedRectangle(cornerRadius: Radius.key, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: Radius.key, style: .continuous).strokeBorder(Color.edge) }
                    .accessibilityLabel("שאלה מחכה לך, בספרייה")
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(Motion.calm, value: desk.waiting.isEmpty)
        .onAppear {
            desk.pens[ObjectIdentifier(canvas)] = { [weak canvas] in
                canvas.map { $0.view?.pencilDown == true || $0.writing.isOpen && $0.writing.strip.writing } ?? false
            }
        }
        .onDisappear { desk.pens[ObjectIdentifier(canvas)] = nil }
    }
}

/// On a page of a question from the platform: the key that hands it back, and what became of it.
/// Only the question's pages leave, and only when it is pressed.
struct HandKey: View {
    let desk: SederDesk
    let canvas: CanvasHandle
    let ask: UUID?
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var letters
    /// The key was pressed here: only then does the page of consent open.
    @State private var wasPressed = false

    var body: some View {
        let state = desk.handState(ask)
        VStack(spacing: 0) {
            if let ask, let state {
                let line = Self.line(state), key = Self.key(state)
                let row = letters.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: Space.s1))
                row {
                    if let line {
                        Text(line)
                            .font(.app(.label))
                            .foregroundStyle(Color.text)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, Space.s1)
                            .padding(.horizontal, Space.s2)
                            .accessibilityIdentifier("notebook.handed")
                    }
                    if let key {
                        Button { press(ask, state) } label: { Text(key).modifier(LinkLook()) }
                            .buttonStyle(PressStyle())
                            .accessibilityIdentifier("notebook.hand")
                    }
                }
                .padding(.horizontal, Space.s2)
                .frame(minHeight: Size.control)
                .modifier(FloatBox(corner: Radius.key))
                .frame(maxWidth: Size.sentence)
                .padding(.horizontal, Space.s4)
                .transition(.opacity)
            }
        }
        .animation(Motion.calm, value: state)
        .onChange(of: state) {
            guard wasPressed, state != .sending else { return }
            wasPressed = false
            if state == .waits(.consent) { consent() }
        }
    }

    private func press(_ ask: UUID, _ state: HandState) {
        if state == .waits(.consent) { return consent() }
        wasPressed = true
        desk.handBack(ask)
        canvas.view?.flush() // the pages are read from the disk, after this turn
    }

    private func consent() { openURL(desk.connection.address.appending(path: "privacy")) }

    static func key(_ state: HandState) -> String? {
        switch state {
        case .ready: "להחזיר לאתר"
        case .sending, .sent, .waits(.signIn), .failed(.tooMany): nil
        case .waits(.consent): "לאישור"
        case .waits: "לנסות עכשיו"
        case .changed: "להחזיר שוב"
        case .failed(.newerThere): "להחליף את מה שבאתר"
        case .failed: "לנסות שוב"
        }
    }

    static func line(_ state: HandState) -> String? {
        switch state {
        case .ready: nil
        case .sending: "בדרך לאתר…"
        case .sent(let date): "הוחזר לאתר \(Words.moment(date))"
        case .changed(let date): "הדף השתנה מאז שהוחזר, \(Words.moment(date))"
        case .waits(let trouble): words(trouble ?? .later)
        case .failed(let trouble): words(trouble)
        }
    }

    private static func words(_ trouble: HandTrouble) -> String {
        switch trouble {
        case .offline: "אין רשת. יישלח לבד כשתהיה."
        case .later: "עוד לא הגיע לאתר. יישלח לבד."
        case .signIn: "יישלח אחרי חיבור מחדש, בהגדרות."
        case .consent: "כדי להחזיר צריך אישור באתר."
        case .closed: "לא נשלח. ההחזרה לאתר סגורה כרגע."
        case .gone: "לא נשלח. השאלה כבר לא מחכה באתר."
        case .refused: "לא נשלח. האתר לא קיבל את הדפים."
        case .newerThere: "לא נשלח. באתר יש גרסה אחרת של הדף. הדף כאן לא השתנה."
        case .notArrived: "לא נשלח. הדף לא הגיע לאתר."
        case .tooMany: "אפשר להחזיר עד \(SederDesk.pagesAtMost) דפים, וכאן יש יותר."
        case .locked: "לא נשלח. דף אחד במחברת נעולה. צריך לפתוח אותה קודם."
        case .tooLarge: "לא נשלח. דף אחד גדול מדי."
        case .unreadable: "לא נשלח. דף אחד לא נקרא."
        case .unsaved: "לא נשלח. הכתב האחרון עוד לא נשמר באייפד."
        case .noRoom: "לא נשלח. אין מספיק מקום באייפד."
        }
    }
}
