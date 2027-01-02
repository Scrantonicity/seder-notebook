import SwiftUI

/// What the opening leads to.
enum OpeningEnd { case library, notebook(UUID) }

/// The first opening: a picture of what this is, up to three short questions, and the notebooks
/// that come of the answers. It stands over the library, which is ready under it when it goes.
struct OpeningView: View {
    /// The learning platform; nil in a build that was given no address, where nothing speaks of it.
    let desk: SederDesk?
    /// Shown once more, from the settings. Nothing of it is kept, and nothing is made but what is chosen.
    let isAgain: Bool
    let end: (OpeningEnd) -> Void

    @Environment(NotebookStore.self) private var store
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var answers: OpeningAnswers
    /// The picture of the first screen was seen to settle: it does so once.
    @State private var settled = Motion.isStill
    /// Which way the last step went, for the side the next one comes from.
    @State private var isBack = false
    /// The first answer, on its way to the next question.
    @State private var turning: Task<Void, Never>?
    @State private var ended = false
    /// What is typed in the question that is open.
    @State private var typing: Typing?
    @State private var typed = ""
    @State private var sheet = SignInSheet()
    @State private var isConnecting = false
    /// The student signed in, and what came of it is on the screen.
    @State private var isConnected = Launch.sample == "platform-opened"
    @State private var isOpeningLesson = false
    @State private var trouble: String?

    /// A name that is not in the list.
    private enum Typing { case field, course }

    init(desk: SederDesk?, isAgain: Bool, end: @escaping (OpeningEnd) -> Void) {
        (self.desk, self.isAgain, self.end) = (desk, isAgain, end)
        _answers = State(initialValue: Launch.openingAnswers ?? (isAgain ? OpeningAnswers() : .kept(in: Launch.toolDefaults)))
    }

    var body: some View {
        GeometryReader { box in
            let size = CGSize(width: box.size.width + box.safeAreaInsets.leading + box.safeAreaInsets.trailing,
                              height: box.size.height + box.safeAreaInsets.top + box.safeAreaInsets.bottom)
            let fit = OpeningFit(window: size, insets: box.safeAreaInsets, isLarge: textSize.isAccessibilitySize)
            ZStack {
                if isConnected, let desk {
                    OpeningConnected(fit: fit, desk: desk) { open($0) } library: { finish(.library) }.transition(slide)
                } else { step(fit) }
            }
                .frame(width: size.width, height: size.height)
                .ignoresSafeArea(.container)
        }
        // The field for a name brings the keyboard, and nothing makes room for it.
        .ignoresSafeArea(.keyboard)
        .background { Color.ground.ignoresSafeArea() }
        .felt(.selection, answers.touched)
        .onChange(of: answers) { if !isAgain, !ended { answers.keep(in: Launch.toolDefaults) } }
        .onChange(of: answers.step) { AccessibilityNotification.ScreenChanged().post() }
        .alert(typing == .field ? "תחום אחר" : answers.anotherCourse, isPresented: Binding(get: { typing != nil }, set: { if !$0 { typing = nil } })) { [typing] in
            TextField("שם", text: $typed)
            Button("להוסיף") {
                withAnimation(Motion.land) { if typing == .field { answers.add(field: typed) } else { answers.add(course: typed) } }
            }
            Button("ביטול", role: .cancel) {}
        }
        .accessibilityAddTraits(.isModal)
    }

    @ViewBuilder private func step(_ fit: OpeningFit) -> some View {
        switch answers.step {
        case .start:
            OpeningStart(fit: fit, canConnect: desk != nil, isConnecting: isConnecting, trouble: trouble, isAgain: isAgain, settled: $settled) { connect() } begin: {
                go { $0.begin() }
            } write: {
                skip()
            } restored: {
                // Notebooks came back: there is nothing to open any more.
                if !isAgain, !store.liveNotebooks.isEmpty { finish(.library) }
            }
            .transition(slide)
        case .place: OpeningPlaces(fit: fit, chosen: answers.place, head: head(.place, fit), foot: foot(.place, fit)) { choose($0) }.transition(slide)
        case .fields:
            OpeningFields(fit: fit, answers: answers, head: head(.fields, fit), foot: foot(.fields, fit)) { name in
                withAnimation(Motion.land) { answers.toggle(field: name) }
            } another: { ask(.field) }
            .transition(slide)
        case .courses:
            OpeningCourses(fit: fit, answers: answers, head: head(.courses, fit), foot: foot(.courses, fit)) { name in
                withAnimation(Motion.land) { answers.toggle(course: name) }
            } another: { ask(.course) }
            .transition(slide)
        case .ready:
            OpeningReady(fit: fit, made: answers.made, canWrite: !isAgain || !answers.made.isEmpty, signUp: signUp) { write() } library: {
                _ = store.make(answers.made)
                finish(.library)
            } back: { go(back: true) { $0.back(from: .ready) } }
            .transition(slide)
        }
    }

    /// The next question comes from the left, where the next page of a Hebrew notebook is, a short way.
    private var slide: AnyTransition {
        let way = Motion.isStill ? 0 : Space.steps(16) * (isBack ? 1 : -1)
        return .asymmetric(insertion: .offset(x: way).combined(with: .opacity), removal: .offset(x: -way).combined(with: .opacity).lettingGo)
    }

    private func go(back: Bool = false, _ change: @escaping (inout OpeningAnswers) -> Void) {
        turning?.cancel()
        isBack = back
        withAnimation(Motion.move) { change(&answers) }
    }

    private func head(_ step: OpeningAnswers.Step, _ fit: OpeningFit) -> OpeningHead {
        let (title, line) = answers.words(of: step)
        return OpeningHead(fit: fit, count: answers.count(of: step), title: title, line: line)
    }

    private func foot(_ step: OpeningAnswers.Step, _ fit: OpeningFit) -> OpeningFoot {
        OpeningFoot(fit: fit, key: step == .place ? nil : step == .fields ? "להמשיך" : answers.goingOn) {
            go { $0.next(from: step) }
        } back: { go(back: true) { $0.back(from: step) } } skip: { skip() }
    }

    /// One touch answers, and the next question comes by itself once the tick was seen.
    private func choose(_ place: OpeningAnswers.Place) {
        guard answers.step == .place, !ended else { return }
        turning?.cancel()
        withAnimation(Motion.land) { answers.choose(place) }
        turning = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, answers.step == .place else { return }
            if place == .nowhere { skip() } else { go { $0.next(from: .place) } }
        }
    }

    private func ask(_ what: Typing) { (typed, typing) = ("", what) }

    /// Straight to a page. What was chosen until now is made too.
    private func skip() {
        guard !ended else { return }
        let first = store.make(answers.made).first?.id
        finish(isAgain ? first.map(OpeningEnd.notebook) ?? .library : .notebook(store.createForToday().id))
    }

    private func write() {
        guard !ended else { return }
        let first = store.make(answers.made).first?.id
        finish(first.map(OpeningEnd.notebook) ?? (isAgain ? .library : .notebook(store.createForToday().id)))
    }

    private func finish(_ way: OpeningEnd) {
        guard !ended else { return }
        ended = true
        turning?.cancel()
        if !isAgain { answers.finish(in: Launch.toolDefaults) }
        Tries.start(in: Launch.toolDefaults)
        end(way)
    }

    /// The courses are here: the opening is behind the student, also if the app closes now.
    private func showConnected() {
        guard !ended else { return }
        if !isAgain { answers.finish(in: Launch.toolDefaults) }
        isBack = false
        withAnimation(Motion.move) { isConnected = true }
        AccessibilityNotification.ScreenChanged().post()
    }

    /// The notebook of a lesson, on the slides that are here; a tap does not wait for a network.
    private func open(_ lesson: PenToday.Lesson) {
        guard let desk, !isOpeningLesson, !ended else { return }
        isOpeningLesson = true
        Task {
            let id = await desk.open(lesson, blank: PageStyle(), waits: false)
            finish(id.map(OpeningEnd.notebook) ?? .library)
        }
    }

    /// The way to an account: for a degree, where there is a platform and the student is not in it.
    private var signUp: (() -> Void)? {
        guard let desk, desk.connection.state == .signedOut, answers.place?.isDegree == true else { return nil }
        return { desk.showSignUp(in: sheet) }
    }

    private func connect() {
        guard let desk, !isConnecting else { return }
        // Shown again to a student who is connected: they do not sign in a second time.
        guard desk.connection.state != .connected else { return showConnected() }
        (isConnecting, trouble) = (true, nil)
        Task {
            do {
                try await desk.connect(device: UIDevice.current.name) { [sheet] page in
                    guard let browser = Launch.browser else { return try await sheet.open(page) }
                    return try await browser(page)
                }
                showConnected()
            } catch is CancellationError { // chosen on the platform's page, or the page was closed
                trouble = "לא התחברת. אפשר לנסות שוב, או להתחיל בלי חשבון."
            } catch is SederConnection.NothingToConnect { // said on that page, and here the other way goes on
                go { $0.begin() }
            } catch { trouble = Words.connecting(error) }
            isConnecting = false
            if let trouble { AccessibilityNotification.Announcement(trouble).post() }
        }
    }
}

extension OpeningAnswers {
    /// The question and the line under it.
    func words(of step: Step) -> (title: String, line: String) {
        switch step {
        case .fields: ("מה לומדים?", "אפשר לבחור יותר מתחום אחד.")
        case .courses where place?.isSchool == true: ("אילו מקצועות יש השנה?", "לכל מקצוע תחכה מחברת. אפשר לשנות בכל זמן.")
        case .courses where place == .course: ("איזה קורס?", "לכל קורס תחכה מחברת. אפשר לשנות בכל זמן.")
        case .courses: ("אילו קורסים יש הסמסטר?", "לכל קורס תחכה מחברת. אפשר לשנות בכל זמן.")
        default: ("איפה לומדים?", "לפי זה נציע קורסים או מקצועות, ודפים שמתאימים.")
        }
    }

    var anotherCourse: String { place?.isSchool == true ? "מקצוע אחר" : "קורס אחר" }

    /// The key under the courses: how many notebooks will wait.
    var goingOn: String {
        let school = place?.isSchool == true
        return switch chosen.count {
        case 0: "להמשיך"
        case 1: school ? "להמשיך עם מקצוע אחד" : "להמשיך עם קורס אחד"
        case 2: school ? "להמשיך עם שני מקצועות" : "להמשיך עם שני קורסים"
        case let count: school ? "להמשיך עם \(count) מקצועות" : "להמשיך עם \(count) קורסים"
        }
    }

    /// Everything a touch changes, for the tick that is felt with it.
    var touched: [String] { [place?.rawValue ?? ""] + fields + chosen }
}

// MARK: - The first screen

/// A page in the middle of a lesson, with the covers of other courses behind it, and the ways to begin.
private struct OpeningStart: View {
    let fit: OpeningFit
    let canConnect: Bool
    let isConnecting: Bool
    let trouble: String?
    /// Shown once more, over notebooks that are here: there is no first page to go to.
    let isAgain: Bool
    @Binding var settled: Bool
    let connect: () -> Void
    let begin: () -> Void
    let write: () -> Void
    let restored: () -> Void

    var body: some View {
        Group {
            if fit.isAcross {
                HStack(spacing: 0) {
                    ScrollView { words.frame(minHeight: fit.window.height) }.scrollBounceBehavior(.basedOnSize)
                    OpeningPicture(isAcross: true, settled: settled).frame(width: fit.window.width / 2)
                }
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        OpeningPicture(isAcross: false, settled: settled).frame(height: fit.window.height * (fit.isLarge ? 0.24 : fit.isNarrow ? 0.38 : 0.47))
                        words.frame(maxHeight: .infinity)
                    }
                    .frame(minHeight: fit.window.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .onAppear { settled = true }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            if fit.isAcross { Spacer(minLength: fit.top) }
            title
                .padding(.top, fit.isAcross ? 0 : fit.at(44))
                .padding(.bottom, fit.at(72))
            VStack(spacing: fit.at(18)) {
                if let trouble {
                    Text(trouble)
                        .font(fit.type(.name))
                        .foregroundStyle(Color.caution)
                        .openingWords()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("opening.trouble")
                }
                if canConnect {
                    way("יש לי חשבון ב-Seder", "הקורסים, השיעורים והמצגות כבר יהיו בפנים.", filled: true, "opening.connect", connect)
                        .disabled(isConnecting)
                }
                way(canConnect ? "להתחיל בלי חשבון" : "להתחיל", "שלוש שאלות קצרות, והמחברות מוכנות.", filled: !canConnect, "opening.begin", begin)
                if !isAgain {
                    Button(action: write) { Text("ישר לדף ריק").modifier(OpeningLink(fit: fit)) }
                        .buttonStyle(PressStyle())
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("opening.write.now")
                }
            }
            Spacer(minLength: Space.s6)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s4) {
                    unseen.fixedSize()
                    if canConnect { Spacer(minLength: 0) }
                    RestoreLink(fit: fit, closed: restored).fixedSize()
                }
                VStack(alignment: .leading, spacing: Space.s2) {
                    unseen
                    RestoreLink(fit: fit, closed: restored)
                }
            }
        }
        .padding(.horizontal, fit.isAcross ? fit.at(72) : fit.margin)
        .padding(.bottom, fit.bottom)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var unseen: some View {
        if canConnect { Text(Words.unseen).font(fit.type(.note)).foregroundStyle(Color.text2).openingWords() }
    }

    private var title: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: fit.at(24)) { first; second }
            VStack(alignment: .leading, spacing: 0) { first; second }
        }
        .font(fit.type(.first, .bold))
        .foregroundStyle(Color.text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("פותחים מחברת")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("opening.title")
    }

    private var first: some View { Text("פותחים").fixedSize() }
    private var second: some View {
        Text("מחברת").fixedSize().overlay {
            GeometryReader { word in
                OpeningLine()
                    .trim(from: 0, to: settled ? 1 : 0)
                    .stroke(Color.accent, style: StrokeStyle(lineWidth: max(fit.at(5.5), 3), lineCap: .round, lineJoin: .round))
                    .frame(width: word.size.width * 1.05, height: word.size.width * 0.13)
                    .offset(x: -word.size.width * 0.06, y: word.size.height * 0.9)
                    .animation(Motion.isStill ? nil : .timingCurve(0.45, 0, 0.3, 1, duration: 0.6).delay(0.35), value: settled)
            }
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func way(_ title: String, _ line: String, filled: Bool, _ key: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: Space.s3) {
                VStack(alignment: .leading, spacing: Space.s1) {
                    Text(title).font(fit.type(.key, .bold))
                    Text(line).font(fit.type(.name)).opacity(0.78)
                }
                .openingWords()
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if filled, isConnecting { ProgressView().tint(.white).accessibilityLabel("מתחברים") }
            }
            .foregroundStyle(filled ? .white : Color.text)
            .padding(.horizontal, fit.at(36))
            .padding(.vertical, Space.s4)
            .frame(maxWidth: .infinity, minHeight: fit.at(128), alignment: .leading)
            .background(filled ? Color.keyFill : Color.field, in: RoundedRectangle(cornerRadius: Radius.surface + Space.s1, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .accessibilityIdentifier(key)
    }
}

/// The picture: a slide with writing under it, and four covers that come out from behind it.
private struct OpeningPicture: View {
    let isAcross: Bool
    let settled: Bool

    /// Where each cover comes to, in a picture 1024 points wide.
    private struct Behind { let art, colour: String; let width, x, y, turn: CGFloat }
    private static let behind = [
        Behind(art: "calc", colour: "purple", width: 210, x: 34, y: 220, turn: -13), Behind(art: "law", colour: "orange", width: 210, x: 780, y: 220, turn: 13),
        Behind(art: "micro", colour: "green", width: 230, x: 134, y: 108, turn: -6), Behind(art: "mind", colour: "pink", width: 230, x: 660, y: 108, turn: 6),
    ]

    var body: some View {
        GeometryReader { box in
            // It fills a wide window, and in a narrow one the covers go over the edges.
            let scale = isAcross ? box.size.width * 1.25 / 1024 : max(box.size.width / 1024, 0.52)
            let down = isAcross ? max((box.size.height / scale - 900) / 2 - 84, 0) : 0
            ZStack(alignment: .topLeading) {
                Color.openingSky
                ZStack(alignment: .topLeading) {
                    ForEach(Array(Self.behind.enumerated()), id: \.offset) { at, cover in
                        let height = cover.width * CourseArt.cover.height / CourseArt.cover.width
                        CourseCover(family: cover.art, tones: CourseTones(colour: cover.colour, shade: nil))
                            .frame(width: cover.width * scale, height: height * scale)
                            .clipShape(RoundedRectangle(cornerRadius: 14 * scale, style: .continuous))
                            .modifier(Lifted())
                            .rotationEffect(.degrees(settled ? cover.turn : 0))
                            .offset(x: (settled ? cover.x : 512 - cover.width / 2) * scale, y: ((settled ? cover.y : 140) + down) * scale)
                            .animation(Motion.isStill ? nil : .spring(response: 0.6, dampingFraction: 0.8).delay(0.05 + Double(at) * Motion.step), value: settled)
                    }
                    page(scale: scale, height: max(box.size.height / scale - 84 - down, 0) + 40)
                        .offset(x: 252 * scale, y: (84 + down) * scale)
                }
                .offset(x: (box.size.width - 1024 * scale) / 2)
            }
            .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
            .clipped()
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    /// Paper stays white in the dark too. It goes on down for as long as the picture does.
    private func page(scale: CGFloat, height: CGFloat) -> some View {
        Canvas { context, size in
            context.scaleBy(x: scale, y: scale)
            for mark in CourseArt.marks(opening: "page") { mark.draw(in: &context, .plain) }
            for y in stride(from: 332 + 36 * 16, through: size.height / scale, by: 36) {
                context.fill(Path(CGRect(x: 0, y: y, width: 520, height: 1)), with: .color(Color(UIColor.hex(0xCBD5E6))))
            }
        }
        .frame(width: 520 * scale, height: height * scale)
        .background(.white)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 18 * scale, topTrailingRadius: 18 * scale, style: .continuous))
        .modifier(Lifted())
    }
}

// MARK: - The questions

/// Which question this is, the question, and what the answer is for.
struct OpeningHead: View {
    let fit: OpeningFit
    let count: (at: Int, of: Int?)?
    let title: String
    let line: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let count {
                HStack(spacing: Space.s2) {
                    Text(count.of.map { "שאלה \(count.at) מתוך \($0)" } ?? "שאלה \(count.at)")
                        .font(fit.type(.note, .medium))
                        .foregroundStyle(Color.text2)
                        .accessibilityIdentifier("opening.count")
                    Spacer()
                    if let of = count.of {
                        ForEach(1...of, id: \.self) { at in
                            Capsule().fill(at <= count.at ? Color.accent : Color.iconBody).frame(width: at == count.at ? fit.at(36) : fit.at(12), height: fit.at(12))
                        }
                        .accessibilityHidden(true)
                    }
                }
                .padding(.bottom, fit.at(12))
            }
            Text(title)
                .font(fit.type(.title, .bold))
                .foregroundStyle(Color.text)
                .openingWords()
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("opening.question")
            Text(line).font(fit.type(.line)).foregroundStyle(Color.text2).openingWords().padding(.top, Space.s1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, fit.top)
        .padding(.bottom, fit.at(48))
    }
}

/// The key that goes on, the way back, and the way past all of it.
struct OpeningFoot: View {
    let fit: OpeningFit
    /// Nil where an answer goes on by itself.
    let key: String?
    let next: () -> Void
    let back: () -> Void
    let skip: () -> Void

    var body: some View {
        Group {
            if fit.isNarrow || fit.isLarge {
                VStack(spacing: Space.s2) {
                    if key != nil { going }
                    HStack(spacing: Space.s2) { backLink; Spacer(minLength: 0); skipLink }
                }
            } else {
                HStack(spacing: Space.s4) {
                    if key != nil {
                        going.frame(maxWidth: fit.at(400))
                        Spacer(minLength: 0)
                        // Two ways that are not the same one stand apart.
                        backLink.padding(.trailing, fit.at(64))
                    } else {
                        backLink
                        Spacer(minLength: 0)
                    }
                    skipLink
                }
            }
        }
        .padding(.horizontal, fit.margin)
        .padding(.top, Space.s4)
        .padding(.bottom, fit.bottom)
        .background { Color.ground }
    }

    private var going: some View {
        Button(action: next) { Text(key ?? "").contentTransition(Motion.isStill ? .identity : .numericText()) }
            .buttonStyle(OpeningKeyStyle(fit: fit))
            .accessibilityIdentifier("opening.next")
    }
    private var backLink: some View { OpeningBack(act: back) }
    private var skipLink: some View { link("לדלג, ישר לדף", "opening.skip", skip) }

    private func link(_ title: String, _ key: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(title).modifier(OpeningLink(fit: fit)) }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier(key)
    }
}

/// One screen back: an arrow, the way this language goes back.
private struct OpeningBack: View {
    let act: () -> Void

    var body: some View { BarKey("חזרה", "chevron.right", action: act).accessibilityIdentifier("opening.back") }
}

/// Words that are a key, at the size of the opening.
struct OpeningLink: ViewModifier {
    let fit: OpeningFit

    func body(content: Content) -> some View {
        content
            .font(fit.type(.name, .medium))
            .foregroundStyle(Color.link)
            .padding(.horizontal, Space.s2)
            .modifier(TapTarget())
            .padding(.horizontal, -Space.s2)
    }
}

/// A question: its head and its answers go up and down together, and the keys stay.
private struct OpeningQuestion<Answers: View>: View {
    let fit: OpeningFit
    let head: OpeningHead
    let foot: OpeningFoot
    @ViewBuilder let answers: Answers

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    head
                    answers
                }
                .padding(.horizontal, fit.margin)
                .padding(.bottom, Space.s4)
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilitySortPriority(1)
            // Read out after the answers: what scrolls is a container, and would come last.
            foot.accessibilityElement(children: .contain).accessibilitySortPriority(0)
        }
        .accessibilityElement(children: .contain)
    }
}

private struct OpeningPlaces: View {
    let fit: OpeningFit
    let chosen: OpeningAnswers.Place?
    let head: OpeningHead
    let foot: OpeningFoot
    let choose: (OpeningAnswers.Place) -> Void

    private static let cards: [(place: OpeningAnswers.Place, title: String, line: String, colour: String)] = [
        (.middle, "חטיבת ביניים", "כיתות ז׳ עד ט׳", "blue"), (.high, "תיכון", "כיתות י׳ עד י״ב, בגרויות", "orange"),
        (.degree, "תואר ראשון", "אוניברסיטה או מכללה", "purple"), (.further, "תואר שני ומעלה", "גם דוקטורט", "green"),
        (.course, "קורס או הכנה למבחן", "פסיכומטרי, מכינה, תעודה", "teal"), (.nowhere, "לא בלימודים", "עבודה, יומן, כל דבר אחר", "pink"),
    ]

    var body: some View {
        OpeningQuestion(fit: fit, head: head, foot: foot) {
            let gap = max(fit.at(16), Space.s3)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: fit.isLarge ? 1 : fit.isAcross ? 3 : 2), spacing: gap) {
                ForEach(Self.cards, id: \.place) { card in
                    Button { choose(card.place) } label: { face(card) }
                        .buttonStyle(PressStyle())
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(chosen == card.place ? [.isButton, .isSelected] : .isButton)
                        .accessibilityIdentifier("opening.place.\(card.place.rawValue)")
                }
            }
        }
    }

    private func face(_ card: (place: OpeningAnswers.Place, title: String, line: String, colour: String)) -> some View {
        let tones = CourseTones(colour: card.colour, shade: nil)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                if chosen == card.place { OpeningTick(size: max(fit.at(38), 26)) }
                Spacer(minLength: 0)
                OpeningArt(name: card.place.rawValue, tones: tones).frame(width: fit.at(196), height: fit.at(164))
            }
            Spacer(minLength: Space.s1)
            Text(card.title).font(fit.type(.key, .bold)).openingWords()
            Text(card.line).font(fit.type(.note)).openingWords()
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(tones.cardWords)
        .padding(fit.isNarrow ? Space.s3 : fit.at(26))
        .frame(maxWidth: .infinity, minHeight: fit.at(284), maxHeight: .infinity, alignment: .topLeading)
        .background(tones.card, in: RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous))
        .openingRing(chosen == card.place, corner: Radius.sheet)
    }
}

private struct OpeningFields: View {
    let fit: OpeningFit
    let answers: OpeningAnswers
    let head: OpeningHead
    let foot: OpeningFoot
    let toggle: (String) -> Void
    let another: () -> Void

    var body: some View {
        OpeningQuestion(fit: fit, head: head, foot: foot) {
            let gap = max(fit.at(16), Space.s3)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: fit.isLarge || fit.isNarrow ? 1 : fit.isAcross ? 3 : 2), spacing: gap) {
                ForEach(CourseLists.fields) { row($0.name, art: $0.art, colour: $0.colour) }
                ForEach(Array(answers.ownFields.enumerated()), id: \.element) { at, name in
                    row(name, art: CourseArt.family(of: name), colour: OpeningAnswers.colour(at: at))
                }
            }
            Button(action: another) { Text("תחום אחר").modifier(OpeningLink(fit: fit)) }
                .buttonStyle(PressStyle())
                .padding(.top, Space.s2)
                .accessibilityIdentifier("opening.another")
        }
    }

    private func row(_ name: String, art: String, colour: String) -> some View {
        let on = answers.fields.contains(name)
        return Button { toggle(name) } label: {
            HStack(spacing: Space.s4) {
                CourseCover(family: art, tones: CourseTones(colour: colour, shade: nil)).frame(width: max(fit.at(112), 72))
                Text(name).font(fit.type(.name, .medium)).foregroundStyle(Color.text).multilineTextAlignment(.leading).openingWords()
                Spacer(minLength: 0)
                if on { OpeningTick(size: max(fit.at(34), 26)).padding(.trailing, Space.s4) }
            }
            .frame(maxWidth: .infinity, minHeight: max(fit.at(132), 76), maxHeight: .infinity)
            .background(Color.box)
            .clipShape(RoundedRectangle(cornerRadius: Radius.surface, style: .continuous))
            .modifier(Lifted(high: false))
            .openingRing(on, corner: Radius.surface)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("opening.field")
    }
}

private struct OpeningCourses: View {
    let fit: OpeningFit
    let answers: OpeningAnswers
    let head: OpeningHead
    let foot: OpeningFoot
    let toggle: (String) -> Void
    let another: () -> Void

    var body: some View {
        OpeningQuestion(fit: fit, head: head, foot: foot) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: max(fit.at(24), Space.s4), alignment: .top), count: fit.isLarge ? 2 : fit.isNarrow ? 3 : fit.isAcross ? 8 : 5),
                      spacing: max(fit.at(40), Space.s5)) {
                ForEach(Array(answers.offered.enumerated()), id: \.element) { at, name in cell(name, at: at) }
                Button(action: another) {
                    VStack(alignment: .leading, spacing: Space.s2) {
                        RoundedRectangle(cornerRadius: Radius.key, style: .continuous).fill(Color.field)
                            .aspectRatio(OpeningCover.shape, contentMode: .fit)
                            .overlay { Image(icon: "plus").font(.iconLarge).foregroundStyle(Color.text2) }
                        Text(answers.anotherCourse).font(fit.type(.note, .medium)).foregroundStyle(Color.text2).openingWords()
                    }
                }
                .buttonStyle(PressStyle())
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("opening.another")
            }
            // Room for the ring of the first row.
            .padding(.top, Space.s2)
        }
    }

    private func cell(_ name: String, at: Int) -> some View {
        let on = answers.chosen.contains(name)
        return Button { toggle(name) } label: {
            OpeningCover(fit: fit, name: name, colour: OpeningAnswers.colour(at: at), isOn: on)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("opening.course")
    }
}

/// The cover of a course, and its name.
struct OpeningCover: View {
    /// A cover here is lower than a folder's: many of them stand on one screen.
    static let shape: CGFloat = 144 / 173

    let fit: OpeningFit
    let name: String
    let colour: String?
    var shade: Int?
    var isOn = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Color.clear
                .aspectRatio(Self.shape, contentMode: .fit)
                .overlay { CourseCover(family: CourseArt.family(of: name), tones: CourseTones(colour: colour, shade: shade)) }
                .clipShape(RoundedRectangle(cornerRadius: Radius.key, style: .continuous))
                .overlay(alignment: .topTrailing) { if isOn { OpeningTick(size: max(fit.at(34), 24)).padding(Space.s2) } }
                .modifier(Lifted(high: false))
                .openingRing(isOn, corner: Radius.key)
            Text(name)
                .font(fit.type(.note, .medium))
                .foregroundStyle(Color.text)
                .lineLimit(fit.isLarge ? 4 : 2)
                .multilineTextAlignment(.leading)
                .openingWords()
        }
    }
}

// MARK: - The end

/// The notebooks that wait, and the way to the first page.
private struct OpeningReady: View {
    let fit: OpeningFit
    let made: [OpeningAnswers.Made]
    /// False when nothing was chosen and nothing is to be made: there is no page to go to.
    let canWrite: Bool
    let signUp: (() -> Void)?
    let write: () -> Void
    let library: () -> Void
    let back: () -> Void

    var body: some View {
        OpeningEndScreen(fit: fit) {
            Text(made.isEmpty ? "הכול מוכן" : made.count == 1 ? "המחברת שלך מוכנה" : "המחברות שלך מוכנות").modifier(OpeningTitle(fit: fit))
            if !made.isEmpty { OpeningCoverRow(fit: fit, covers: made.map { .init(name: $0.name, colour: $0.colour, shade: nil) }).padding(.top, fit.at(32)) }
        } card: {
            OpeningCard(fit: fit, tones: CourseTones(colour: made.first?.colour ?? "blue", shade: nil), key: canWrite ? "להתחיל לכתוב" : "לכל המחברות",
                        page: OpeningPage(title: made.first?.name, squared: made.first?.squared == true), act: canWrite ? write : library) {
                Text("נשאר רק לכתוב").font(fit.type(.card, .bold)).openingWords()
                Text(line).font(fit.type(.line)).lineLimit(3).openingWords()
            }
        } under: {
            HStack(spacing: Space.s6) {
                OpeningBack(act: back)
                if canWrite { Button(action: library) { Text("לכל המחברות").modifier(OpeningLink(fit: fit)) }.buttonStyle(PressStyle()).accessibilityIdentifier("opening.library") }
            }
            if let signUp { SignUpStrip(fit: fit, act: signUp) }
        }
    }

    private var line: String {
        guard canWrite else { return "המחברות שלך מחכות." }
        return made.first.map { "פותחים את \($0.name), בדף הראשון." } ?? "פותחים מחברת ריקה, בדף הראשון."
    }
}

struct OpeningTitle: ViewModifier {
    let fit: OpeningFit

    func body(content: Content) -> some View {
        content.font(fit.type(.title, .bold)).foregroundStyle(Color.text).openingWords().accessibilityAddTraits(.isHeader).accessibilityIdentifier("opening.end")
    }
}

/// The words and covers of the last screen, the card with its key, and what is under it. On its
/// side the iPad shows the card beside the words.
struct OpeningEndScreen<Top: View, Card: View, Under: View>: View {
    let fit: OpeningFit
    @ViewBuilder let top: Top
    @ViewBuilder let card: Card
    @ViewBuilder let under: Under

    var body: some View {
        ScrollView {
            Group {
                if fit.isAcross {
                    HStack(alignment: .top, spacing: fit.at(56)) {
                        VStack(alignment: .leading, spacing: 0) {
                            top
                            Spacer(minLength: Space.s6)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(spacing: Space.s3) { card; under }.frame(width: fit.window.width * 0.44)
                    }
                    .padding(.horizontal, fit.at(72))
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        top
                        card.padding(.top, fit.at(40))
                        VStack(spacing: Space.s4) { under }.frame(maxWidth: .infinity).padding(.top, Space.s3)
                    }
                    .padding(.horizontal, fit.margin)
                }
            }
            .padding(.top, fit.top)
            .padding(.bottom, fit.bottom)
            .frame(minHeight: fit.window.height, alignment: .top)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// The covers in one row that goes on past the edge, landing one after another. The key under them
/// does not wait.
struct OpeningCoverRow: View {
    struct Cover: Equatable { let name: String; let colour: String?; let shade: Int? }
    let fit: OpeningFit
    let covers: [Cover]
    @State private var landed = 0

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: max(fit.at(24), Space.s4)) {
                ForEach(Array(covers.enumerated()), id: \.offset) { at, cover in
                    OpeningCover(fit: fit, name: cover.name, colour: cover.colour, shade: cover.shade)
                        .frame(width: max(fit.at(covers.count > 4 ? 140 : 186), 96))
                        .opacity(at < landed ? 1 : 0)
                        .offset(y: at < landed ? 0 : -Space.s6)
                }
            }
            .padding(.vertical, Space.s2)
        }
        .scrollClipDisabled()
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .felt(.selection, landed)
        .task(id: covers.count) {
            guard !Motion.isStill, landed < covers.count else { return landed = covers.count }
            while landed < covers.count, !Task.isCancelled {
                withAnimation(Motion.land) { landed += 1 }
                try? await Task.sleep(for: .milliseconds(40))
            }
        }
    }
}

/// A large card in the colour of a course, with the first page already on it, and the key over its edge.
struct OpeningCard<Words: View>: View {
    @Environment(\.colorScheme) private var scheme
    let fit: OpeningFit
    let tones: CourseTones
    let key: String
    let page: OpeningPage
    let act: () -> Void
    @ViewBuilder let words: Words

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.s1) { words }
                .foregroundStyle(Color.text)
                .multilineTextAlignment(.leading)
                .padding([.top, .horizontal], fit.isNarrow ? Space.s6 : fit.at(44))
                .accessibilityElement(children: .combine)
            GeometryReader { box in
                let scale = max(box.size.width / 816, 0.5)
                ZStack(alignment: .topLeading) {
                    sheet(OpeningPage(title: nil, squared: page.squared), scale).rotationEffect(.degrees(3.2)).offset(x: 176 * scale, y: 62 * scale)
                    sheet(page, scale).rotationEffect(.degrees(-3.6)).offset(x: 140 * scale, y: 50 * scale)
                }
                .offset(x: (box.size.width - 816 * scale) / 2)
            }
            .environment(\.layoutDirection, .leftToRight)
            .frame(minHeight: fit.at(fit.isLarge ? 140 : 260))
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(tones.stage)
        .clipShape(RoundedRectangle(cornerRadius: Radius.sheet + Space.s1, style: .continuous))
        .padding(.bottom, max(fit.at(34), Size.field / 2))
        .overlay(alignment: .bottom) {
            Button(action: act) { Text(key) }
                .buttonStyle(OpeningKeyStyle(fit: fit))
                .frame(maxWidth: max(fit.at(320), 240))
                .padding(.horizontal, Space.s5)
                .accessibilityIdentifier("opening.write")
        }
    }

    private func sheet(_ page: OpeningPage, _ scale: CGFloat) -> some View {
        page.frame(width: 520, height: 900, alignment: .top)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: 520 * scale, height: 900 * scale, alignment: .topLeading)
            .background(.white, in: RoundedRectangle(cornerRadius: 16 * scale, style: .continuous))
            // Where the ground is dark there is no shadow, and two white pages would be one.
            .overlay { RoundedRectangle(cornerRadius: 16 * scale, style: .continuous).strokeBorder(Color(UIColor.hex(0xCBD5E6)), lineWidth: 1).opacity(scheme == .dark ? 1 : 0) }
            .modifier(Lifted())
    }
}

/// A first page as it will be: ruled or squared, with the name of its course and the day.
struct OpeningPage: View {
    let title: String?
    let squared: Bool
    /// The first of the lecturer's slides, over the lines.
    var slide: UIImage?

    var body: some View {
        Canvas { context, size in
            let line = GraphicsContext.Shading.color(Color(UIColor.hex(0xCBD5E6)))
            for y in stride(from: CGFloat(118), to: size.height, by: 36) { context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: line) }
            if squared { for x in stride(from: CGFloat(26), to: size.width, by: 36) { context.fill(Path(CGRect(x: x, y: 118, width: 1, height: size.height)), with: line) } }
        }
        .overlay(alignment: .topLeading) {
            if let slide {
                Image(uiImage: slide).resizable().scaledToFit().frame(maxWidth: .infinity)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16))
            } else if let title {
                HStack(alignment: .firstTextBaseline, spacing: 24) {
                    Text(Date.now, format: .dateTime.day().month(.wide).locale(Locale(identifier: "he")))
                        .font(.custom("Assistant-Regular", fixedSize: 18)).foregroundStyle(Color(UIColor.hex(0x556072))).fixedSize()
                    Spacer(minLength: 0)
                    Text(title).font(.custom("Assistant-Bold", fixedSize: 30)).foregroundStyle(Color.ink).lineLimit(1)
                }
                .padding(.horizontal, 32)
                .padding(.top, 42)
            }
        }
    }
}
