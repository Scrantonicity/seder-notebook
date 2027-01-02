import PDFKit
import PencilKit
import UIKit

/// What a launch by a UI test or by the screenshot script asks for. Neither can be reached
/// from the app's own screens.
enum Launch {
    /// `-uiTestDir`: the notebooks live in a new, empty folder, a finger draws, and the canvas
    /// tells its number of strokes to the test. With a name after it the folder is that one, so
    /// a test can close the app and find its notebooks at the next launch. The folder's name has
    /// a space, as the folder the notebooks are kept under on a device has.
    static let isUITest = ProcessInfo.processInfo.arguments.contains("-uiTestDir")
    /// How long a message stands over the page. A slow simulator needs more than five seconds to reach it with a finger.
    static let messageStands: Duration = .seconds(isUITest && ProcessInfo.processInfo.arguments.contains("-uiTestLongMessages") ? 120 : 5)

    /// `-uiTestWindows`: the window shows again what it showed when the app was closed, as for a
    /// student. The other UI tests start from the library.
    static let putsWindowsBack = ProcessInfo.processInfo.arguments.contains("-uiTestWindows")

    /// `SEDER_SAMPLE` (ci/screenshot.sh): sample notebooks, and the screen to show them on:
    /// "library", "new", "trash", "notebook", "strip", "manager", "paper", "focus", "settings" or "import";
    /// "subjects" puts the sample notebooks under subjects first, and shows one of them; "search"
    /// shows a search in progress, and "chosen" the library with two notebooks chosen;
    /// "bookmarks" opens the lecture with its pages beside it, two of them marked.
    /// "list" shows the library as a list, and "search-subject" a search that finds by a subject's
    /// name; "export" opens the choices for a notebook on its way out, and "import-several",
    /// "import-locked", "import-some" and "import-into" what is asked of files on their way in:
    /// two at once, one with a password, some of the pages, and into a notebook that is there.
    /// "import-files" asks about the files whose paths are in `SEDER_FILES`, with colons between.
    /// "import-refused" brings a file closed with a password to the library, "import-refused-here" to
    /// the open lecture, and "import-refused-sent" from another app while the lecture is open.
    /// In the notebook made of slides: "find" and "find-none" look for a word that is there and for
    /// one that is not, "find-kinds" for one that is also typed and said, "find-heard" only where it
    /// was said (`LaunchLessons.swift`), "contents" opens its contents, and "one-page" shows one page at a time.
    /// The first opening (`LaunchOpening.swift`), over an empty library: "opening-start", "opening-place",
    /// "opening-fields", "opening-courses" and "opening-ready" its screens, "opening-school" the
    /// courses of a school, "opening-long" long names among them and "opening-many" a full last screen;
    /// "opening-home" the first screen of whoever went by the questions;
    /// "platform-opening" the first screen where there is a platform, and "platform-opened" what comes of signing in;
    /// "try" and "try-done" the second of the things to try on the first page, before and after it was done.
    /// The bar of tools, on the lecture's page: "tools-top" docks it over the page, "tools-pens"
    /// shows it with saved pens, "tools-half" in a window half an iPad wide and "tools-more"
    /// there with what is behind its last key; "tools-ballPen", "tools-fountainPen",
    /// "tools-pencil", "tools-highlighter" and "tools-eraser" open that tool's choices
    /// ("hand-eraser", "hand-lasso" and the like only take the tool), and
    /// "tools-palette" the arc a squeeze of the pencil opens, and with "-width", "-kinds", "-slider",
    /// "-marker", "-row", "-colours", "-eraser", "-lasso" and "-corner" what stands open in it (`ArcState`);
    /// "tray" shows the page with Apple's tray asked for in the settings.
    /// "tools-shapes", "tools-tape" and "tools-laser" open the choices of those three, and "order"
    /// the list the bar is arranged in.
    /// "figures" opens a page with figures, lines that hold on to them, and strips of tape;
    /// "figures-chosen" and "figures-half" (half an iPad wide) show a figure chosen,
    /// "figures-line" a line, "figures-tape" a strip, "figures-open" every strip open and
    /// "figures-strip" the page strip.
    /// "things" opens a page with typed text, a picture and a note among the writing;
    /// "things-picture", "things-note" and "things-half" (half an iPad wide) show one of them
    /// chosen, "things-crop" the picture while it is cropped, "things-text" the list while it is
    /// typed, "things-mode" the page while it is arranged, and "things-strip" the page strip.
    /// The lecture with two recordings: "sound-record" while one is made, "sound-player" with
    /// the player in the middle of one, "sound-half" the same in a window half an iPad wide,
    /// "sound-list" the recordings, "sound-clip" one that is trimmed, "sound-words" its words.
    /// The writing window: "window", "window-half" on half an iPad's width, "window-right" for
    /// writing from left to right, and "window-on" moved on along the second line.
    /// What keeps the notebooks: "history" opens the lecture's earlier versions, "copies" the copy
    /// of everything, "locked" the lecture behind its password, "storage" what takes room and
    /// "low-room" the library when little of it is left and "low-room-page" a page then, "backup" the
    /// library while nothing is copied out of it, "backup-behind" while the copy has not kept up, "backup-cloud" once it began in iCloud by itself ("copies-cloud" is its screen), "crashed" after the app
    /// stopped in the middle, "report" the screen that tells of it, "about" what the app says of itself and of what it sends, "details" what is known of the lecture.
    /// "inner" shows a subject with subjects inside it, "subject-sheet" its colour and picture,
    /// "many" the library full, with the longest names it is given, and "none" with nothing in it,
    /// "new-subject" the small sheet of a new one, "settings-writing" the choices behind a line of the settings,
    /// "settings-typing" how a new text looks, "move-in" how notebooks come from another app, "calendar-offered" the first screen offering the calendar,
    /// "dates" the first screen with exams that are near and "syllabus" what was found in a syllabus,
    /// "lessons" the library with a made-up day of lessons and "lessons-settings" their settings,
    /// "lesson-new" one that is added by hand and "lessons-link" a link that held no timetable,
    /// "copying" the library while a copy is made, "fresh" a notebook that nothing is in yet,
    /// "pressure" the pen's line under a light hand, a firm one, and one that grows firm, and "pens" letters by such hands and the lines the app makes.
    /// Typed text (`LaunchWords.swift`): "words" is a page of its styles and formulas, "words-text"
    /// the same while it is typed, "words-half" in a window half an iPad wide, "words-blocks" a
    /// table, code and a graph, "words-cell" and "words-code" two of them while they are typed;
    /// "words-graph", "words-formula", "words-table" and "words-hand" open the screen of each.
    /// "lasso-" and "figures-lasso": the loop, a choice of many things, a figure's points, a fill, the eraser's ring.
    /// "board" and what begins with it: a board (`LaunchBoards.swift`); "board-library" is the library that holds it.
    /// Pictures (`LaunchMedia.swift`): "media" is a page of them; "media-chosen" and "media-half" one
    /// chosen, "media-look" how it looks, "media-ink" it as ink, "media-order" several on their way,
    /// "media-flow" text round one, "media-link" the sheet of a link, "media-stickers" and "media-stickers-half" the panel, and
    /// "media-sticker" a picture on its way to be one. "sound-tone" tunes the recording's sound.
    /// More than one notebook (`LaunchView.swift`): "split", "split-same", "split-column", "tabs",
    /// "switcher", "beside" and "beside-half".
    /// The ruler turned on the page, "ruler-on", and measuring an angle, "ruler-angle"; measuring to
    /// scale, "ruler-measure" and "ruler-measure-half"; the arc around the pencil's tip, "ruler-arc";
    /// what the eraser would take under a pencil that hovers, "ruler-hover"; the bar with two pens at
    /// a side, "ruler-bar-right" and "ruler-bar-left-half", its second page, "ruler-bar-page", and
    /// the list of its tools with the two pens, "ruler-order".
    /// The learning platform (`LaunchPlatform.swift`): "platform-off", "platform-on" and
    /// "platform-again" the screen of connecting before, after and when it is to be done again;
    /// "platform-account", "-ready" and "-again" the same for an account of the notebook alone, "-row" the list that leads there,
    /// and "-leaving" and "-deleting" the questions before it goes; "platform-delete" the way to delete the platform's account, "-asking" its question, and "platform-erased" the day it is erased on;
    /// "platform-home" and "platform-half" the first screen with a day of lessons and dates,
    /// "platform-quiet" with none, "platform-evening" after the last one of the day; "platform-course" a course and its files, "platform-files" all
    /// of them, and "platform-bare" a course that has none. With `SEDER_FAILED` some of the files did not open.
    /// "platform-ask", "platform-ask-half" and "platform-ask-failed" a question that waits to be solved,
    /// "platform-ask-page" the page of one, and "platform-ask-mark" a notebook while one waits;
    /// "platform-hand" the key that hands its page back, and "-sending", "-sent", "-changed",
    /// "-offline", "-consent", "-newer" and "-many" what became of it.
    /// Typing (`LaunchTyping.swift`): "typed-start" an empty page with the caret on it, "typed-over"
    /// a text that went over the page's end, "typed-lists" and "typed-half" titles, tasks and
    /// bullets, "typed-lasso" two of its lines in a loop, "typed-box" a box with marks, "typed-night"
    /// it on dark paper, and "typed-table" a cell with the handles of its row and column.
    /// The study timer: "timer-setup" its sheet, "timer-card" the card over the page, "timer-open"
    /// the card with its rounds, and "timer-break" when a round has just ended.
    static let sample = ProcessInfo.processInfo.environment["SEDER_SAMPLE"].flatMap { $0.isEmpty ? nil : $0 }

    /// Where the writing tools keep what the student chose. A launch that asks for sample
    /// notebooks gets tools of its own, as new each time, so that what one picture sets is not
    /// in the next.
    static let toolDefaults: UserDefaults = {
        let name = "sample.tools"
        guard sample != nil, let scratch = UserDefaults(suiteName: name) else { return .standard }
        scratch.removePersistentDomain(forName: name)
        return scratch
    }()

    /// Where the study timer is kept. A test and a picture begin with none.
    static let studyDefaults: UserDefaults = {
        let name = "made up.study"
        guard !isOrdinary, let scratch = UserDefaults(suiteName: name) else { return .standard }
        scratch.removePersistentDomain(forName: name)
        return scratch
    }()

    /// The app's place in the student's iCloud. A test has none, and a picture of it has a folder instead.
    static func cloudPlace() -> CloudPlace? {
        if isOrdinary { return .ofDevice() }
        guard sample == "backup-cloud" || sample == "copies-cloud" else { return nil }
        return CloudPlace(mine: "iPad") { FileManager.default.temporaryDirectory.appending(path: "cloud", directoryHint: .isDirectory) }
    }

    /// Where today's lessons come from: the iPad's own calendar for a student, and a made-up day
    /// for a test and for a picture, which never ask for a calendar.
    static func lessonSource() -> LessonSource {
        guard !isOrdinary else { return .ofDevice() }
        let made: [(String, Double, String)] = [("סטטיסטיקה א", -40, "אולם 101"), ("מיקרו כלכלה", 10, "אולם 204"), ("חדו״א ב", 130, "")]
        return LessonSource(isAllowed: { true }, ask: { true },
                            calendars: { [LessonCalendar(id: "sample", title: "לימודים", account: "")] },
                            lessons: { _, _ in
                                made.map { title, minutes, place in
                                    let start = Date.now.addingTimeInterval(minutes * 60)
                                    return Lesson(id: title, title: title, start: start, end: start.addingTimeInterval(90 * 60), place: place)
                                }
                            })
    }

    /// A timer that runs for so many minutes already.
    private static func seedTimer(_ plan: StudyPlan, minutes: Double) {
        let timer = StudyTimer(plan, at: Date().addingTimeInterval(-minutes * 60))
        studyDefaults.set(try? JSONEncoder().encode(timer), forKey: StudyClock.timerKey)
    }

    /// What a picture of the tools needs set before the first screen: where the bar is docked,
    /// Apple's tray, saved pens. For this launch only: none of it is kept on the iPad.
    static func prepareSample() {
        prepareOpening()
        guard let sample else { return }
        switch sample {
        case "tools-top": UserDefaults.standard.register(defaults: [ToolBarDock.key: ToolBarDock.top.rawValue])
        case "ruler-bar-right": UserDefaults.standard.register(defaults: [ToolBarDock.key: ToolBarDock.right.rawValue])
        case "ruler-bar-left-half": UserDefaults.standard.register(defaults: [ToolBarDock.key: ToolBarDock.left.rawValue])
        case "list": UserDefaults.standard.register(defaults: [Library.layoutKey: Library.Layout.list.rawValue])
        case "lessons", "lessons-settings": toolDefaults.set(true, forKey: "lessons.on")
        case "timer-card": seedTimer(StudyPlan(), minutes: 20)
        case "timer-open": seedTimer(StudyPlan(study: 45, rest: 15, rounds: 4), minutes: 80)
        // The round ends once the page is on the screen.
        case "timer-break": seedTimer(StudyPlan(study: 45, rest: 15, rounds: 4), minutes: 44.94)
        case "import-cut": toolDefaults.set([12, 44], forKey: CutImport.key)
        case "lesson-new", "lessons-link", "dates": seedTimetable()
        case _ where isPlatform || isOpening: try? FileManager.default.removeItem(at: platformLibrary)
        case "one-page": UserDefaults.standard.register(defaults: [InputSettings.onePage: true])
        case "tray": UserDefaults.standard.register(defaults: [InputSettings.systemTools: true])
        case "tools-pens", "tools-half", "tools-more":
            let pen = PKInkingTool.InkType.pen.rawValue
            Favourites.save([
                FavouritePen(inkType: pen, colour: ToolKind.penColours[0], width: 2.7),
                FavouritePen(inkType: pen, colour: ToolKind.penColours[1], width: 2.7),
                FavouritePen(inkType: pen, colour: ToolKind.penColours[2], width: 1.3),
                FavouritePen(inkType: PKInkingTool.InkType.fountainPen.rawValue, colour: ToolKind.penColours[6], width: 4),
                FavouritePen(inkType: PKInkingTool.InkType.marker.rawValue, colour: ToolKind.highlighterColours[0], width: 20),
            ], to: toolDefaults)
        default: break
        }
    }

    /// An ordinary launch, by whoever uses the app: not a UI test's, not the screenshot script's, and not the app started to host unit tests.
    static let isOrdinary = !isUITest && sample == nil && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil

    static var directory: URL {
        guard isUITest else { return isPlatform || isOpening ? platformLibrary : NotebookStore.defaultDirectory }
        return FileManager.default.temporaryDirectory.appending(path: "ui test-\(value(after: "-uiTestDir") ?? UUID().uuidString)",
                                                                directoryHint: .isDirectory)
    }

    /// The argument after `flag`, unless it is another flag.
    static func value(after flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let at = arguments.firstIndex(of: flag), at + 1 < arguments.count, !arguments[at + 1].hasPrefix("-") else { return nil }
        return arguments[at + 1]
    }

    /// `-uiTestImport 40`, in a UI test: a file of that many slides starts coming in as the app
    /// opens, a few slides every half second, so that the test can close the app in
    /// the middle of it.
    static func importForTest(into store: NotebookStore) {
        guard isUITest, let slides = value(after: "-uiTestImport").flatMap({ Int($0) }), slides > 0 else { return }
        let url = FileManager.default.temporaryDirectory.appending(path: "ui-test-\(slides)-slides.pdf")
        let bounds = CGRect(x: 0, y: 0, width: 960, height: 540)
        try? UIGraphicsPDFRenderer(bounds: bounds).writePDF(to: url) { context in
            for slide in 1...slides {
                context.beginPage()
                ("\(slide)" as NSString).draw(at: CGPoint(x: 60, y: 60), withAttributes: [.font: UIFont.systemFont(ofSize: 120, weight: .bold)])
            }
        }
        PDFImportJob.pause = .milliseconds(500)
        _ = try? store.importPDF(at: url, options: ImportOptions(title: "\(slides) שקפים", margin: .side, blankAfterEach: false))
    }

    /// The recorder and the player. A UI test and the screenshot script get a made-up microphone
    /// and a silent player: nothing asks for permission, and no sound is made.
    static func soundDesk(store: NotebookStore) -> SoundDesk {
        sample == nil && !isUITest ? .ofDevice(store: store) : SoundDesk(store: store, microphone: .madeUp(), speaker: .silent(), dictation: .madeUp(), settings: toolDefaults)
    }

    /// Two recordings in the lecture, and its ink as if it was written while the first ran, a
    /// stroke every two seconds.
    static func seedRecordings(_ desk: SoundDesk, in notebook: UUID) {
        desk.shelf.open(notebook)
        guard desk.shelf.book(notebook).recordings.isEmpty, let pages = desk.shelf.store.notebook(notebook)?.livePages else { return }
        let began = Date.now.addingTimeInterval(-7200)
        var second = 4.0
        for page in pages {
            let written = desk.shelf.store.drawing(notebook: notebook, page: page.id).strokes.map { stroke in
                second += 2
                return PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: Array(stroke.path), creationDate: began.addingTimeInterval(second)))
            }
            desk.shelf.store.save(PKDrawing(strokes: written), notebook: notebook, page: page.id)
        }
        let sounds = [UUID(), UUID()]
        desk.shelf.change(notebook) { book in
            for (i, (sound, length)) in zip(sounds, [second + 20, 754]).enumerated() {
                book.sounds.append(.init(id: sound, file: "\(sound.uuidString).aac", seconds: length))
                book.spans.append(.init(sound: sound, at: began.addingTimeInterval(Double(i) * 3600), seconds: length))
                book.recordings.append(.init(title: i == 0 ? "ההרצאה" : "שאלות אחרי ההרצאה", made: began.addingTimeInterval(Double(i) * 3600),
                                             clips: [.init(sound: sound, from: 0, to: length)]))
            }
        }
    }

    /// One of the "sound-*" screens, on the notebook that is open.
    static func showSound(_ screen: String, _ desk: SoundDesk?, in notebook: UUID) async -> RecordingOpen {
        guard let desk else { return RecordingOpen() }
        seedRecordings(desk, in: notebook)
        guard let first = desk.shelf.book(notebook).live.first else { return RecordingOpen() }
        switch screen {
        // With its words beside it as they are said, and on an iPad that makes none.
        case "sound-record", "sound-wordless": await desk.record(in: notebook)
        case "sound-list", "sound-clip": return RecordingOpen(list: true)
        case "sound-words":
            let said = ["נתחיל מהחזרה על השיעור הקודם", "ממוצע המדגם הוא אומד חסר הטיה לתוחלת", "כלומר, בממוצע על פני כל המדגמים נקבל את התוחלת עצמה",
                        "מה קורה כשהמדגם גדול? השונות של הממוצע קטנה", "זה משפט הגבול המרכזי, ה־central limit theorem", "עכשיו דוגמה עם נתונים אמיתיים"]
            var words = SoundWords(language: "he-IL", upTo: first.seconds)
            words.lines = said.enumerated().map { .init(from: Double($0) * 6, to: Double($0) * 6 + 5, text: $1) }
            if let sound = first.clips.first?.sound {
                try? JSONEncoder().encode(words).write(to: desk.transcriber.file(sound, in: notebook))
            }
            fallthrough
        default: await desk.play(first.id, in: notebook, at: first.seconds / 3)
        }
        return RecordingOpen(words: screen == "sound-words")
    }

    static let sampleTitle = "סטטיסטיקה א · הרצאה 3"

    /// Three notebooks that look used: a lecture in handwriting, a deck of slides with notes
    /// beside the first, and a summary on yellow dotted paper; a page and a draft in the trash.
    /// Made once, in a library that holds nothing but the notebook the first launch made;
    /// returns the lecture, which opens on its second page.
    static func seedSample(_ store: NotebookStore) -> UUID? {
        // The made-up platform comes with notebooks of its own.
        if isPlatform, let first = store.liveNotebooks.first { return first.id }
        let lecture = seedLecture(store)
        if sample?.hasPrefix("things") == true { return seedThings(store) }
        if sample?.hasPrefix("words") == true { return seedWords(store) }
        if let sample, sample.hasPrefix("board") { return seedBoard(store, for: sample) }
        if sample?.hasPrefix("media") == true { return seedMedia(store) }
        if sample?.hasPrefix("ruler-measure") == true { return seedRuler(store) }
        if let sample, sample.hasPrefix("typed") { return seedTyping(store, for: sample) }
        if sample == "pens" { return seedPens(store) }
        return sample?.hasPrefix("figures") == true ? seedFigures(store) : lecture
    }

    private static func seedLecture(_ store: NotebookStore) -> UUID? {
        if let made = store.liveNotebooks.first(where: { $0.title == sampleTitle }) {
            // What the picture of a fill put on the second page is not in the pictures after it.
            if !isUITest, made.livePages.count > 1, case let page = made.livePages[1].id, !store.elements(notebook: made.id, page: page).isEmpty {
                store.save([PageElement](), notebook: made.id, page: page)
            }
            return made.id
        }
        guard store.notebooks.allSatisfy(\.isSample) else { return nil }

        let summary = store.create(title: "מאקרו · סיכום לבחינה", paper: .dotted, paperColor: .yellow)
        store.addPage(to: summary.id)
        store.save(PKDrawing(strokes: heading(at: 150) + lines(from: 230, count: 7) + highlight(row: 2, from: 230)),
                   notebook: summary.id, page: summary.pages[0].id)

        if let deck = try? slides(), let job = try? store.importPDF(
            at: deck, options: ImportOptions(title: "מבוא לכלכלה · הרצאה 4", margin: .side, blankAfterEach: false)),
           let first = store.notebook(job.notebookID)?.pages.first {
            // Notes in the writing room, to the left of the slide.
            let notes = [70, 110, 150].flatMap { scribble(from: CGPoint(x: 270, y: $0), length: 210, height: 9) }
            store.save(PKDrawing(strokes: notes), notebook: job.notebookID, page: first.id)
        }

        let lecture = store.create(title: sampleTitle)
        let pages = [lecture.pages[0].id] + (1...3).compactMap { _ in store.addPage(to: lecture.id) }
        store.save(PKDrawing(strokes: heading(at: 320) + lines(from: 520, count: 4, length: 260)), notebook: lecture.id, page: pages[0])
        store.save(PKDrawing(strokes: heading(at: 150) + lines(from: 250, count: 9) + highlight(row: 4, from: 250) + box(row: 7, from: 250)),
                   notebook: lecture.id, page: pages[1])
        store.save(PKDrawing(strokes: lines(from: 122, count: 5) + bell(at: CGPoint(x: 250, y: 620))), notebook: lecture.id, page: pages[2])
        store.setLastPage(pages[1], in: lecture.id)

        if let extra = store.addPage(to: lecture.id) { store.trashPages([extra], in: lecture.id) }
        let draft = store.create(title: "שיטות מחקר · טיוטה", paperColor: .cream)
        store.save(PKDrawing(strokes: lines(from: 122, count: 3)), notebook: draft.id, page: draft.pages[0].id)
        store.trashNotebook(draft.id)
        store.lastTrashed = nil // no line offering to undo what the sample did
        return lecture.id
    }

    /// Three subjects over the sample notebooks, one of them still empty; the summary stays
    /// under none, and the deck of slides is pinned. Made once; returns the first subject.
    static func seedSubjects(_ store: NotebookStore) -> UUID? {
        if let made = store.subjects.first { return made.id }
        let subjects: [(name: String, colour: String, titles: [String])] = [
            ("סטטיסטיקה", "blue", [sampleTitle]),
            ("כלכלה", "green", ["מבוא לכלכלה · הרצאה 4"]),
            ("שיטות מחקר", "orange", []),
        ]
        for subject in subjects {
            let made = store.createSubject(name: subject.name, colour: subject.colour)
            store.setSubject(made.id, notebooks: store.liveNotebooks.filter { subject.titles.contains($0.title) }.map(\.id))
        }
        if let deck = store.liveNotebooks.first(where: { $0.title == subjects[1].titles[0] }) { store.setPinned(true, notebook: deck.id) }
        return store.subjects.first?.id
    }

    /// Sixty notebooks under subjects, some with names as long, as short and as mixed as names are.
    static func seedMany(_ store: NotebookStore) {
        guard seedSubjects(store) != nil, store.liveNotebooks.count < 60 else { return }
        let titles = ["מבוא לסטטיסטיקה לפסיכולוגים ולמדעי ההתנהגות · הרצאה 11", "מבוא לסטטיסטיקה לפסיכולוגים ולמדעי ההתנהגות · הרצאה 12",
                      "סיכום של Introduction to Microeconomics, chapters 1–4", "א", "Neurobiology of Learning and Memory", "תרגיל 3"]
        let long = store.createSubject(name: "שיטות מחקר כמותיות ואיכותניות במדעי החברה א", colour: "purple")
        for count in store.liveNotebooks.count..<60 {
            let made = store.create(title: titles[count % titles.count])
            if count % 3 == 0 { store.setSubject(long.id, notebooks: [made.id]) }
        }
    }

    /// Two subjects inside the first one, one of them with a picture. Made once; returns the first.
    static func seedInnerSubjects(_ store: NotebookStore) -> UUID? {
        guard let first = seedSubjects(store) else { return nil }
        if !store.subjects.contains(where: { $0.parent != nil }) {
            let lectures = store.createSubject(name: "הרצאות", in: first)
            store.setSubjectColour(nil, emoji: "🧮", subject: lectures.id)
            _ = store.createSubject(name: "תרגולים", in: first)
        }
        return first
    }

    /// A password on one notebook, for the picture of what stands in front of it.
    static func seedLock(_ store: NotebookStore, on notebook: UUID) {
        try? store.locks.setPassword("1234", hint: "ארבע הספרות הראשונות", face: false)
        try? store.locks.lock(notebooks: [notebook])
        store.locks.closeAll()
    }

    /// Versions of a notebook from the last days, each with a page more than the one before.
    static func seedVersions(_ store: NotebookStore, of notebook: UUID) async {
        guard let made = store.notebook(notebook) else { return }
        for (pages, hours) in [(1, 52.0), (2, 27), (3, 3)] {
            _ = try? await History.shared.keep(title: made.title, pages: Array(made.livePages.prefix(pages)),
                                               in: store.folder(notebook), at: .now.addingTimeInterval(-hours * 3600))
        }
    }

    /// The first and the third page of a notebook marked to find again.
    static func seedBookmarks(_ store: NotebookStore, in notebook: UUID) {
        let pages = store.notebook(notebook)?.livePages ?? []
        for page in pages.indices where page == 0 || page == 2 { store.setBookmark(true, page: pages[page].id, in: notebook) }
    }

    /// The notebook made of slides, with one bookmark that has a name.
    static func seedDeck(_ store: NotebookStore) -> UUID? {
        guard let deck = store.liveNotebooks.first(where: { $0.title == "מבוא לכלכלה · הרצאה 4" }) else { return nil }
        if let last = deck.livePages.last {
            store.setBookmark(true, page: last.id, in: deck.id)
            store.nameBookmark("לחזור לפני הבחינה", page: last.id, in: deck.id)
        }
        return deck.id
    }

    /// The page of the diary a picture is about.
    static func diaryPage(_ screen: String) -> DiaryPage? {
        let year = Diary(year: 2027)
        return switch screen {
        case "diary-year": year.page(.year, year.start)
        case "diary-month": year.page(.month, Day(2027, 4, 1))
        case "diary-week": year.page(.week, Day(2027, 4, 18))
        case "diary-day": year.page(.day, Day(2027, 4, 22))
        default: nil
        }
    }

    /// A diary with writing on one of its days, and with a cover. Made once.
    static func seedDiary(_ store: NotebookStore) -> UUID {
        let title = "יומן 2027"
        if let made = store.liveNotebooks.first(where: { $0.title == title }) { return made.id }
        let pages = Diary(year: 2027).sheets(), diary = store.create(title: title, pages: pages)
        if let day = pages.first(where: { $0.form == diaryPage("diary-day")?.form }) {
            store.save(PKDrawing(strokes: [300, 420, 540].flatMap { scribble(from: CGPoint(x: 640, y: $0), length: 220, height: 9) }), notebook: diary.id, page: day.id)
        }
        store.setCover(.design(.sun, tint: "#2A8C7E"), in: diary.id)
        store.lastTrashed = nil
        return diary.id
    }

    /// A notebook with a page of each of these forms. Made once.
    static func seedForms(_ store: NotebookStore) -> UUID {
        let title = "דפי תכנון"
        if let made = store.liveNotebooks.first(where: { $0.title == title }) { return made.id }
        let forms: [PaperForm] = [.timetable, .lecture, .reading, .exam, .habits, .todo]
        return store.create(title: title, pages: forms.map { Page(id: UUID(), paper: $0.paper, paperColor: .white, form: $0.rawValue) }).id
    }

    /// Covers on the sample notebooks.
    static func seedCovers(_ store: NotebookStore) {
        _ = seedDiary(store)
        for (notebook, cover) in zip(store.liveNotebooks.filter { $0.livePages.first?.isCover == false }, [(Cover.waves, "#2F5D8C"), (.hills, "#E07A4F"), (.label, "#7A5C9E")]) {
            store.setCover(.design(cover.0, tint: cover.1), in: notebook.id)
        }
        store.lastTrashed = nil
    }

    /// The files of a picture of the import sheet: the deck of slides, a second one beside it,
    /// the deck locked with a password, or a document that is.
    static func files(for screen: String) -> [URL] {
        guard let deck = try? slides() else { return [] }
        let folder = FileManager.default.temporaryDirectory
        switch screen {
        case "import-several":
            let second = folder.appending(path: "Problem set 3 - supply and demand.pdf")
            try? FileManager.default.removeItem(at: second)
            try? FileManager.default.copyItem(at: deck, to: second)
            return [deck, second]
        case "import-locked":
            let locked = folder.appending(path: "מבחן לדוגמה 2025.pdf")
            PDFDocument(url: deck)?.write(to: locked, withOptions: [.userPasswordOption: "1234", .ownerPasswordOption: "1234"])
            return [locked]
        case "import-refused", "import-refused-here", "import-refused-sent":
            // As far as it is looked at: the header of the old form, and the name of the stream that is closed.
            let closed = folder.appending(path: "מבחן.docx")
            let name = Data("EncryptedPackage\0".utf16.flatMap { [UInt8($0), 0] })
            try? (Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) + Data(count: 504) + name).write(to: closed)
            return [closed]
        case "import-folder", "import-going": return [folderOfFiles(deck)]
        case "import-files":
            // Real files, copied as another app would hand them over.
            return (ProcessInfo.processInfo.environment["SEDER_FILES"] ?? "").split(separator: ":").compactMap { path in
                let file = URL(filePath: String(path)), copy = folder.appending(path: file.lastPathComponent)
                try? FileManager.default.removeItem(at: copy)
                return (try? FileManager.default.copyItem(at: file, to: copy)).map { copy }
            }
        default: return [deck]
        }
    }

    /// A page with typed text, a picture and a note among the writing, and a blank one after it. Made once.
    static func seedThings(_ store: NotebookStore) -> UUID? {
        let title = "ביולוגיה · התא"
        if let made = store.liveNotebooks.first(where: { $0.title == title }) { return made.id }
        let notebook = store.create(title: title)
        let page = notebook.pages[0].id
        store.addPage(to: notebook.id)
        var heading = TextBody(string: "מבנה התא (The Cell)", size: 32)
        heading.bold = [TextBody.Span(start: 0, length: 8)]
        let list = TextBody(string: "☑ לקרוא פרק 3\n☐ לפתור תרגילים 1 עד 12, ולבדוק מול הפתרונות\n☐ לשאול על Golgi", size: 18)
        let note = TextBody(string: "למבחן: תפקיד כל אברון, ודוגמה", note: .yellow)
        var things = [
            PageElement(frame: CGRect(x: 340, y: 66, width: 376, height: 44), kind: .text(heading)),
            PageElement(frame: CGRect(x: 416, y: 520, width: 300, height: 130), kind: .text(list), z: 1),
            PageElement(frame: CGRect(x: 70, y: 520, width: 200, height: 200), kind: .text(note), z: 2, angle: -4),
        ]
        if let picture = cell().pngData(), let file = try? store.addPicture(picture, notebook: notebook.id) {
            things.append(PageElement(frame: CGRect(x: 60, y: 180, width: 400, height: 280), kind: .picture(PictureBody(file: file)), z: 3))
        }
        store.save(things, notebook: notebook.id, page: page)
        let arrow = [CGPoint(x: 520, y: 330), CGPoint(x: 440, y: 322), CGPoint(x: 340, y: 316)]
        store.save(PKDrawing(strokes: (0..<5).flatMap { scribble(from: CGPoint(x: 700, y: 218 + CGFloat($0) * 32), length: 150) }
                             + [stroke(arrow, PKInk(.pen, color: red), width: 2.6)] + lines(from: 794, count: 4)),
                   notebook: notebook.id, page: page)
        return notebook.id
    }

    /// A page of the ball pen's three widths, each written by a light hand, by one that presses
    /// more and more, and by a firm one.
    static func seedPressure(_ store: NotebookStore) -> UUID {
        let notebook = store.create(title: "הרצאה 5")
        let hands: [(CGFloat) -> CGFloat] = [{ 0.48 + 0.04 * $0 }, { 0.5 + 1.5 * $0 }, { 1.96 + 0.04 * $0 }]
        var ink: [PKStroke] = []
        for (row, pen) in ToolKind.ballPen.widths.enumerated() {
            for (column, force) in hands.enumerated() {
                let x = 700 - CGFloat(column) * 220, y = 110 + CGFloat(row) * 160
                let line = (0...40).map { CGPoint(x: x - CGFloat($0) * 4.5, y: y + 6 * sin(CGFloat($0) / 6)) }
                for points in [line] + scribble(from: CGPoint(x: x, y: y + 64), length: 150, height: 26).map({ $0.path.map(\.location) }) {
                    let marks = points.enumerated().map { i, place in
                        PKStrokePoint(location: place, timeOffset: Double(i) / 60, size: CGSize(width: 3, height: 3), opacity: 1,
                                      force: force(CGFloat(i) / CGFloat(points.count - 1)), azimuth: 0, altitude: 1)
                    }
                    let drawn = PKStroke(ink: PKInk(.pen, color: blue), path: PKStrokePath(controlPoints: marks, creationDate: .now))
                    ink.append(PenPressure.shaped(drawn, pen: pen) ?? drawn)
                }
            }
        }
        store.save(PKDrawing(strokes: ink), notebook: notebook.id, page: notebook.pages[0].id)
        return notebook.id
    }

    /// A page with figures of every kind, lines that hold on to them, and strips of tape over
    /// some of the writing; and a blank one after it. Made once.
    static func seedFigures(_ store: NotebookStore) -> UUID? {
        let title = "מערכות מידע · תהליך"
        if let made = store.liveNotebooks.first(where: { $0.title == title }) { return made.id }
        let notebook = store.create(title: title)
        let page = notebook.pages[0].id
        store.addPage(to: notebook.id)
        let (blue, green, red) = (ToolKind.penColours[1], ToolKind.penColours[3], ToolKind.penColours[2])
        func figure(_ form: ShapeBody.Form, _ frame: CGRect, _ colour: [CGFloat], line: LineStyle = .solid, filled: Bool = false, z: Int) -> PageElement {
            let fill: [CGFloat]? = filled ? Array(colour.prefix(3)) + [0.3] : nil
            return PageElement(frame: frame, kind: .shape(ShapeBody(form: form, colour: colour, width: 2.5, line: line, fill: fill)), z: z)
        }
        var box = figure(.rectangle, CGRect(x: 520, y: 90, width: 170, height: 90), blue, filled: true, z: 0)
        var choice = figure(.diamond, CGRect(x: 290, y: 200, width: 170, height: 130), red, z: 1)
        let round = figure(.ellipse, CGRect(x: 80, y: 90, width: 160, height: 100), green, filled: true, z: 2)
        let last = figure(.polygon, CGRect(x: 80, y: 390, width: 150, height: 130), blue, line: .dashed, z: 3)
        func words(_ string: String) -> TextBody {
            var text = TextBody(string: string, size: 18)
            text.alignment = .middle
            return text
        }
        (box.letters, choice.letters) = (words("קליטת הזמנה"), words("יש במלאי?"))
        func line(_ from: (PageElement, ShapeBody.Side), _ to: (PageElement, ShapeBody.Side), _ route: ShapeBody.Route, z: Int) -> PageElement {
            var body = ShapeBody(form: .line, colour: TextBody.black, width: 2)
            body.route = route
            body.end.head = .arrow
            (body.start.hold, body.end.hold) = (PageElements.hold(from.1, of: from.0), PageElements.hold(to.1, of: to.0))
            let laid = body.laid(from: PageElements.holdPoint(from.1, of: from.0), to: PageElements.holdPoint(to.1, of: to.0))
            return PageElement(frame: laid.frame, kind: .shape(laid.body), z: z)
        }
        var no = line((choice, .bottom), (last, .right), .curved, z: 6)
        no.letters = words("לא")
        let things: [PageElement?] = [
            box, choice, round, last,
            line((box, .bottom), (choice, .right), .elbow, z: 4),
            line((choice, .left), (round, .bottom), .elbow, z: 5),
            no,
            figure(.star, CGRect(x: 580, y: 400, width: 110, height: 105), red, filled: true, z: 7),
            figure(.triangle, CGRect(x: 430, y: 400, width: 110, height: 100), green, z: 8),
            TapeBody.laid(along: [CGPoint(x: 700, y: 615), CGPoint(x: 430, y: 615)], width: 26, colour: ToolKind.tapeColours[0], pattern: .stripes),
            TapeBody.laid(along: [CGPoint(x: 380, y: 647), CGPoint(x: 160, y: 647)], width: 26, colour: ToolKind.tapeColours[1], pattern: .dots),
        ]
        store.save(things.compactMap(\.self), notebook: notebook.id, page: page)
        store.save(PKDrawing(strokes: lines(from: 618, count: 5)), notebook: notebook.id, page: page)
        return notebook.id
    }

    /// The element of that page a picture of the screen is about.
    static func thing(_ screen: String, among elements: [PageElement]) -> PageElement? {
        switch screen {
        case "figures-chosen", "figures-half": elements.first { $0.shape?.form == .diamond }
        case "figures-line": elements.first { $0.shape?.isLine == true }
        case "figures-tape": elements.first { $0.tape != nil }
        case "things-note": elements.first { $0.text?.note != nil }
        case "things-text": elements.first { $0.text?.string.hasPrefix("☑") == true }
        default: elements.first { $0.text == nil }
        }
    }

    /// A drawing of a cell, as a picture taken from a book.
    static func cell() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 1000, height: 700)).image { context in
            UIColor(red: 0.93, green: 0.95, blue: 0.96, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1000, height: 700))
            func oval(_ box: CGRect, _ fill: UIColor) {
                let path = UIBezierPath(ovalIn: box)
                path.lineWidth = 8
                fill.setFill()
                path.fill()
                UIColor(red: 0.24, green: 0.36, blue: 0.4, alpha: 1).setStroke()
                path.stroke()
            }
            oval(CGRect(x: 110, y: 70, width: 780, height: 560), UIColor(red: 0.84, green: 0.91, blue: 0.86, alpha: 1))
            oval(CGRect(x: 400, y: 220, width: 270, height: 240), UIColor(red: 0.72, green: 0.78, blue: 0.86, alpha: 1))
            oval(CGRect(x: 490, y: 300, width: 90, height: 80), UIColor(red: 0.45, green: 0.52, blue: 0.68, alpha: 1))
            for at in [CGPoint(x: 220, y: 240), CGPoint(x: 260, y: 440), CGPoint(x: 700, y: 170), CGPoint(x: 710, y: 440)] {
                oval(CGRect(origin: at, size: CGSize(width: 120, height: 62)), UIColor(red: 0.91, green: 0.77, blue: 0.66, alpha: 1))
            }
        }
    }

    // MARK: Ink that stands in for handwriting

    static let blue = UIColor(red: 0.11, green: 0.2, blue: 0.55, alpha: 1)
    private static let red = UIColor(red: 0.75, green: 0.2, blue: 0.15, alpha: 1)

    static func stroke(_ points: [CGPoint], _ ink: PKInk, width: CGFloat) -> PKStroke {
        let path = points.enumerated().map { i, point in
            PKStrokePoint(location: point, timeOffset: Double(i) / 60, size: CGSize(width: width, height: width),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: ink, path: PKStrokePath(controlPoints: path, creationDate: .now))
    }

    /// Words of joined-up loops from `start` leftwards, as a right-to-left line is written.
    static func scribble(from start: CGPoint, length: CGFloat, height: CGFloat = 13,
                         color: UIColor = blue, width: CGFloat = 2.2) -> [PKStroke] {
        var strokes: [PKStroke] = [], x = start.x, word = 0
        while start.x - x < length {
            // Word lengths that repeat only after a while, so the lines do not look ruled.
            let letters = 4 + abs(word * 7 + Int(start.y)) % 6
            let points = (0...(letters * 6)).map { i -> CGPoint in
                let t = CGFloat(i) / 6
                return CGPoint(x: x - t * height * 0.9 + sin(t * 5) * 2,
                               y: start.y - abs(sin(t * .pi)) * height * (0.55 + 0.45 * abs(sin(t * 1.7 + CGFloat(word)))))
            }
            strokes.append(stroke(points, PKInk(.pen, color: color), width: width))
            x -= CGFloat(letters) * height * 0.9 + height * 1.2
            word += 1
        }
        return strokes
    }

    /// A title: larger writing with a line under it.
    private static func heading(at y: CGFloat) -> [PKStroke] {
        scribble(from: CGPoint(x: 560, y: y), length: 250, height: 30, width: 3.4)
            + [stroke([CGPoint(x: 580, y: y + 18), CGPoint(x: 420, y: y + 22), CGPoint(x: 270, y: y + 17)], PKInk(.pen, color: blue), width: 3)]
    }

    /// Lines of writing on the ruling (a line every 32 points), of uneven length.
    private static func lines(from y: CGFloat, count: Int, length: CGFloat = 420) -> [PKStroke] {
        (0..<count).flatMap { row in
            scribble(from: CGPoint(x: 700, y: y + CGFloat(row) * 32), length: length * (0.55 + 0.45 * abs(sin(CGFloat(row) * 2.3 + 1))))
        }
    }

    private static func highlight(row: Int, from y: CGFloat) -> [PKStroke] {
        let line = y + CGFloat(row) * 32 - 7
        return [stroke([CGPoint(x: 705, y: line), CGPoint(x: 600, y: line + 1), CGPoint(x: 520, y: line)],
                       PKInk(.marker, color: UIColor(red: 0.85, green: 0.98, blue: 0.3, alpha: 1)), width: 20)]
    }

    private static func box(row: Int, from y: CGFloat) -> [PKStroke] {
        let line = y + CGFloat(row) * 32
        let corners = [CGPoint(x: 712, y: line - 22), CGPoint(x: 470, y: line - 23), CGPoint(x: 468, y: line + 7),
                       CGPoint(x: 713, y: line + 8), CGPoint(x: 712, y: line - 22)]
        return corners.indices.dropLast().map { stroke([corners[$0], corners[$0 + 1]], PKInk(.pen, color: red), width: 2.2) }
    }

    /// A bell curve over its axis, as in a statistics lecture.
    private static func bell(at centre: CGPoint) -> [PKStroke] {
        let curve = stride(from: -180.0, through: 180.0, by: 6).map { x in
            CGPoint(x: centre.x + x, y: centre.y - 150 * exp(-x * x / 6500))
        }
        return [stroke(curve, PKInk(.pen, color: blue), width: 2.4),
                stroke([CGPoint(x: centre.x - 200, y: centre.y + 2), CGPoint(x: centre.x + 200, y: centre.y)], PKInk(.pen, color: blue), width: 2.4)]
    }

    /// Three slides, as a lecturer's deck: a title slide and two with a heading and points, and
    /// a table of contents.
    static func slides() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "sample-slides.pdf")
        let bounds = CGRect(x: 0, y: 0, width: 960, height: 540)
        let navy = UIColor(red: 0.06, green: 0.23, blue: 0.36, alpha: 1)
        let right = NSMutableParagraphStyle()
        right.alignment = .right
        right.baseWritingDirection = .rightToLeft
        func write(_ text: String, size: CGFloat, color: UIColor, y: CGFloat) {
            (text as NSString).draw(in: CGRect(x: 60, y: y, width: 840, height: size * 1.6), withAttributes: [
                .font: UIFont.systemFont(ofSize: size, weight: size > 40 ? .bold : .regular),
                .foregroundColor: color, .paragraphStyle: right])
        }
        let decks: [(String, [String])] = [
            ("שיווי משקל", ["המחיר שבו הכמות המבוקשת שווה לכמות המוצעת", "מחיר גבוה ממנו: עודף היצע", "מחיר נמוך ממנו: עודף ביקוש"]),
            ("מחיר מקסימום", ["הממשלה קובעת מחיר שאסור לעבור", "מתחת לשיווי המשקל נוצר מחסור", "דוגמה: פיקוח על שכר דירה"]),
        ]
        let table = decks.enumerated().map { [kCGPDFOutlineTitle: $1.0, kCGPDFOutlineDestination: $0 + 2] as [CFString: Any] }
        try UIGraphicsPDFRenderer(bounds: bounds).writePDF(to: url) { context in
            CGPDFContextSetOutline(context.cgContext, [kCGPDFOutlineChildren: [
                [kCGPDFOutlineTitle: "היצע וביקוש", kCGPDFOutlineDestination: 1, kCGPDFOutlineChildren: table] as [CFString: Any]]] as CFDictionary)
            context.beginPage()
            navy.setFill()
            context.fill(bounds)
            write("מבוא לכלכלה", size: 64, color: .white, y: 190)
            write("הרצאה 4: היצע וביקוש", size: 32, color: .white, y: 290)
            for (title, points) in decks {
                context.beginPage()
                navy.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 960, height: 110))
                write(title, size: 48, color: .white, y: 24)
                for (i, point) in points.enumerated() {
                    write("• " + point, size: 30, color: .darkText, y: 170 + CGFloat(i) * 70)
                }
            }
        }
        return url
    }
}

// MARK: Everything out

extension Launch {
    /// SEDER_TAKE_OUT, for the screenshot script: how the screen that saves everything stands, over the
    /// settings: "start", "narrow", "going", or "done" with what did not go out.
    static let takeOut = sample == "settings" ? ProcessInfo.processInfo.environment["SEDER_TAKE_OUT"] : nil

    /// Subjects, a locked notebook, a page that does not read and a recording whose sound is gone. For
    /// "going" and "done" it is saved for real, into a folder of its own.
    static func seedTakeOut(_ copies: CopyDesk, _ state: String) {
        let store = copies.store
        _ = seedInnerSubjects(store)
        let titles = ["נוסחאות", "אבחון", "תרגיל 5"]
        if !store.liveNotebooks.contains(where: { $0.title == titles[0] }) {
            let made = titles.map { store.create(title: $0) }
            store.setSubject(store.subjects.first { $0.parent != nil }?.id, notebooks: [made[0].id])
            try? FileManager.default.createDirectory(at: store.folder(made[0].id), withIntermediateDirectories: true)
            try? Data("not ink".utf8).write(to: store.files(notebook: made[0].id, page: made[0].pages[0].id).url(.ink))
            seedLock(store, on: made[1].id)
            var book = RecordingBook()
            let sound = UUID(), audio = store.audioFolder(made[2].id)
            book.sounds = [.init(id: sound, file: "\(sound.uuidString).aac", seconds: 600)]
            book.recordings = [.init(title: "ההרצאה", made: .now, clips: [.init(sound: sound, from: 0, to: 600)])]
            try? FileManager.default.createDirectory(at: audio, withIntermediateDirectories: true)
            try? JSONEncoder().encode(book).write(to: audio.appending(path: "recordings.json"))
        }
        guard ["going", "done"].contains(state) else { return }
        if state == "going" {
            // It stays in the middle for as long as the picture takes.
            let make = copies.takeOut.pdf
            copies.takeOut.pdf = { [unowned out = copies.takeOut] notebook, wrote in
                if (out.progress?.saved ?? 0) == 3 { try await Task.sleep(for: .seconds(600)) }
                return try await make(notebook, wrote)
            }
        }
        let going = copies.going(locked: false)
        copies.takeOut.start(going, locked: store.liveNotebooks.count - going.count, to: FileManager.default.temporaryDirectory)
    }
}

/// An empty library and the end of an import, for the pictures and the tests: "none-820" and
/// "none-590" an empty library in a window that wide, "import-folder" asks about a folder with two
/// decks, one of them twice, and a closed document, "import-going" is the same sheet while they come in,
/// "import-end" shows what came of many files and "import-end-one" of files that all came in, and
/// "import-cut" is a library that opens after the app was closed in the middle.
extension Launch {
    /// The library's width in a picture of a narrow window. Nil: all there is.
    static let windowWidth: CGFloat? = switch sample {
    case "home-half": 410
    case "platform-half", "platform-ask-half", "none-590": 590
    case "none-820": 820
    default: nil
    }

    static let importEnd: ImportEnd? = switch sample {
    case "import-end":
        ImportEnd(made: (0..<44).map { _ in UUID() }, subjects: Set((0..<5).map { _ in UUID() }),
                  here: [ImportNote("מבוא לכלכלה", ""), ImportNote("Lecture 3", ""), ImportNote("הרצאה 1", Words.pickedTwice)],
                  out: [ImportNote("מבחן 2025.docx", ImportError.locked), ImportNote("Lecture 7 - final.pdf", ImportError.unreadable)])
    case "import-end-one": ImportEnd(made: (0..<12).map { _ in UUID() }, subjects: [UUID()])
    default: nil
    }

    private static func folderOfFiles(_ deck: URL) -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "כלכלה")
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let first = folder.appending(path: "הרצאה 1.pdf")
        // Neither is the deck itself, which is among the sample notebooks.
        for (file, page) in [(first, 2), (folder.appending(path: "הרצאה 2.pdf"), 0)] {
            let deck = PDFDocument(url: deck)
            deck?.removePage(at: page)
            deck?.write(to: file)
        }
        try? FileManager.default.copyItem(at: first, to: folder.appending(path: "הרצאה 1 עותק.pdf"))
        if let closed = files(for: "import-refused").first { try? FileManager.default.moveItem(at: closed, to: folder.appending(path: "מבחן.docx")) }
        return folder
    }
}

// MARK: Letters

extension Launch {
    /// Each letter as the strokes of a hand: places in a box one high, with the line it stands on at 1.
    private static let letters: [Character: [[(CGFloat, CGFloat)]]] = [
        "ש": [[(1, 0), (0.95, 0.65), (0.6, 1), (0.15, 0.8), (0, 0)], [(0.52, 0), (0.5, 0.35), (0.3, 0.6)]],
        "ל": [[(0.25, -0.6), (0.22, -0.02), (0.75, 0), (0.7, 0.45), (0.3, 1)]],
        "ו": [[(0.1, 0.02), (0.35, 0), (0.36, 0.5), (0.34, 1)]],
        "ם": [[(0, 0.05), (0.75, 0), (0.8, 0.95), (0.1, 1), (0.08, 0.08)]],
        "י": [[(0.1, 0), (0.35, 0.04), (0.3, 0.42)]],
        "3": [[(0, 0.1), (0.35, -0.02), (0.55, 0.2), (0.2, 0.46), (0.6, 0.7), (0.35, 1), (0, 0.9)]],
        ".": [[(0.1, 0.98), (0.12, 1)]],
        "1": [[(0, 0.25), (0.3, 0), (0.3, 0.5), (0.3, 1)]],
        "4": [[(0.4, 0), (0, 0.65), (0.7, 0.65)], [(0.5, 0.4), (0.5, 1)]],
        "s": [[(0.5, 0.42), (0.2, 0.35), (0.05, 0.52), (0.45, 0.75), (0.4, 0.97), (0, 0.95)]],
        "i": [[(0.1, 0.4), (0.1, 0.7), (0.12, 1)], [(0.1, 0.1), (0.12, 0.12)]],
        "z": [[(0, 0.4), (0.5, 0.4), (0, 1), (0.55, 1)]],
        "e": [[(0.05, 0.7), (0.55, 0.65), (0.35, 0.38), (0.02, 0.65), (0.15, 0.97), (0.55, 0.9)]],
    ]

    /// A stroke through `corners`, round at each, by a hand whose force goes from `thin` to `thick` and back: 120 places a second.
    static func hand(_ corners: [CGPoint], thin: CGFloat, thick: CGFloat) -> PKStroke {
        var places = [corners[0]]
        for i in 1..<corners.count {
            let (a, b) = (corners[i - 1], corners[i]), before = corners[max(i - 2, 0)], after = corners[min(i + 1, corners.count - 1)]
            let count = max(2, Int(hypot(b.x - a.x, b.y - a.y) / 1.2))
            func at(_ t: CGFloat, _ p: CGFloat, _ a: CGFloat, _ b: CGFloat, _ n: CGFloat) -> CGFloat {
                0.5 * (2 * a + (b - p) * t + (2 * p - 5 * a + 4 * b - n) * t * t + (3 * a - p - 3 * b + n) * t * t * t)
            }
            for step in 1...count {
                let t = CGFloat(step) / CGFloat(count)
                places.append(CGPoint(x: at(t, before.x, a.x, b.x, after.x), y: at(t, before.y, a.y, b.y, after.y)))
            }
        }
        let points = places.enumerated().map { i, place in
            PKStrokePoint(location: place, timeOffset: Double(i) / 120, size: CGSize(width: 3, height: 3), opacity: 1,
                          force: thin + (thick - thin) * sin(.pi * CGFloat(i) / CGFloat(places.count - 1)), azimuth: 0, altitude: 1)
        }
        return PKStroke(ink: PKInk(.pen, color: blue), path: PKStrokePath(controlPoints: points, creationDate: .now))
    }

    /// Words of `letters`, in the order they stand on the page from the left.
    static func written(_ words: String, at start: CGPoint, size: CGFloat, pen: CGFloat, thin: CGFloat, thick: CGFloat) -> [PKStroke] {
        var (ink, x) = ([PKStroke](), start.x)
        for letter in words {
            guard let strokes = letters[letter] else { x += 0.6 * size; continue }
            for stroke in strokes {
                let drawn = hand(stroke.map { CGPoint(x: x + $0.0 * size, y: start.y + ($0.1 - 1) * size) }, thin: thin, thick: thick)
                ink.append(PenPressure.shaped(drawn, pen: pen) ?? drawn)
            }
            x += ((strokes.joined().map(\.0).max() ?? 0) + 0.3) * size
        }
        return ink
    }

    /// The same words in three pens, each by a light hand, a usual one and a firm one; large ones; a line in dashes and one in dots;
    /// and of every other ink the line the app makes, across the page and down it.
    static func seedPens(_ store: NotebookStore) -> UUID {
        let notebook = store.create(title: "הרצאה 6")
        let hands: [(thin: CGFloat, thick: CGFloat)] = [(0.45, 1), (0.7, 1.6), (1.1, 2.4)]
        var ink: [PKStroke] = []
        for (row, pen) in ([1.3, 3, 5] as [CGFloat]).enumerated() {
            for (column, hand) in hands.enumerated() {
                ink += written("3.14 size םולש", at: CGPoint(x: 60 + 220 * CGFloat(column), y: 130 + 60 * CGFloat(row)), size: 18, pen: pen, thin: hand.thin, thick: hand.thick)
            }
        }
        ink += written("םולש", at: CGPoint(x: 80, y: 400), size: 60, pen: 5, thin: 0.7, thick: 1.6)
        ink += written("3.14", at: CGPoint(x: 420, y: 400), size: 60, pen: 5, thin: 0.7, thick: 1.6)
        for (row, line) in [LineStyle.dashed, .dotted].enumerated() {
            let y = 470 + 40 * CGFloat(row), pen = Nib(PKInkingTool(.pen, color: blue, width: 3), width: 3, line: line)
            let drawn = hand([CGPoint(x: 60, y: y), CGPoint(x: 260, y: y - 8), CGPoint(x: 460, y: y + 8), CGPoint(x: 700, y: y)], thin: 0.5, thick: 2)
            ink += pen.cut(PenPressure.shaped(drawn, pen: pen.width) ?? drawn)
        }
        for (row, kind) in [ToolKind.fountainPen, .calligraphy, .pencil, .highlighter].enumerated() {
            for (column, width) in kind.widths.enumerated() {
                guard let type = kind.inkType else { continue }
                let nib = Nib(PKInkingTool(type, color: blue, width: width), width: width), at = CGPoint(x: 60 + 220 * CGFloat(column), y: 560 + 75 * CGFloat(row))
                for way in [CGVector(dx: 3, dy: 0), CGVector(dx: 0, dy: 1)] {
                    let from = CGPoint(x: at.x + (way.dx == 0 ? 160 : 0), y: at.y + (way.dx == 0 ? 0 : 25))
                    let steps = (0...45).map { HeldFigure.Step(place: CGPoint(x: from.x + way.dx * CGFloat($0), y: from.y + way.dy * CGFloat($0)), time: Double($0) / 60) }
                    if let made = HeldFigure.stroke(steps, tool: nib) { ink.append(made) }
                }
            }
        }
        store.save(PKDrawing(strokes: ink), notebook: notebook.id, page: notebook.pages[0].id)
        return notebook.id
    }
}
