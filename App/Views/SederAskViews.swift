import SwiftUI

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
                        Text(waiting.count == 1 ? "מחכה לך מסדר" : "מחכה לך מסדר, ועוד \(waiting.count - 1)")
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
                Label("מחכה לך מסדר", systemImage: "tray")
                    .font(.app(.note))
                    .foregroundStyle(Color.text2)
                    .padding(.horizontal, Space.s3)
                    .padding(.vertical, Space.s1)
                    .background(Color.box, in: RoundedRectangle(cornerRadius: Radius.key, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: Radius.key, style: .continuous).strokeBorder(Color.edge) }
                    .accessibilityLabel("מחכה לך שאלה מסדר, בספרייה")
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
    @State private var asks = Launch.sample == "platform-hand-first"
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
        .alert("להחזיר את השאלה לסדר?", isPresented: $asks) {
            Button("להחזיר") { if let ask { hand(ask) } }
            Button("לא עכשיו", role: .cancel) {}
        } message: {
            Text("יישלחו רק הדפים של השאלה הזו: הכתב, תמונה של כל דף ושם המחברת. שום דבר אחר לא נשלח.")
        }
    }

    private func press(_ ask: UUID, _ state: HandState) {
        if state == .waits(.consent) { consent() } else if desk.handed.told == true { hand(ask) } else { asks = true }
    }

    private func hand(_ ask: UUID) {
        canvas.view?.flush() // the pages are read from the disk
        wasPressed = true
        desk.handBack(ask)
    }

    private func consent() { openURL(desk.connection.address.appending(path: "privacy")) }

    static func key(_ state: HandState) -> String? {
        switch state {
        case .ready: "להחזיר למטלה"
        case .sending, .sent, .waits(.signIn): nil
        case .waits(.consent): "לאישור"
        case .waits: "לנסות עכשיו"
        case .changed: "להחזיר שוב"
        case .failed: "לנסות שוב"
        }
    }

    static func line(_ state: HandState) -> String? {
        switch state {
        case .ready: nil
        case .sending: "בדרך לסדר…"
        case .sent(let date): "הוחזר לסדר \(Words.moment(date))"
        case .changed(let date): "הדף השתנה מאז שהוחזר, \(Words.moment(date))"
        case .waits(let trouble): words(trouble ?? .later)
        case .failed(let trouble): words(trouble)
        }
    }

    private static func words(_ trouble: HandTrouble) -> String {
        switch trouble {
        case .offline: "אין רשת. יישלח לבד כשתהיה."
        case .later: "עוד לא הגיע לסדר. יישלח לבד."
        case .signIn: "יישלח אחרי חיבור מחדש לסדר, בהגדרות."
        case .consent: "כדי להחזיר צריך אישור באתר של סדר."
        case .closed: "לא נשלח. ההחזרה סגורה במוסד שלך."
        case .gone: "לא נשלח. השאלה כבר לא מחכה בסדר."
        case .refused: "לא נשלח. סדר לא קיבל את הדפים."
        case .newerThere: "לא נשלח. בסדר יש גרסה חדשה יותר של הדף. הדף כאן לא השתנה."
        case .tooLarge: "לא נשלח. דף אחד גדול מדי."
        case .unreadable: "לא נשלח. דף אחד לא נקרא."
        case .unsaved: "לא נשלח. הכתב האחרון עוד לא נשמר באייפד."
        case .noRoom: "לא נשלח. אין מספיק מקום באייפד."
        }
    }
}
