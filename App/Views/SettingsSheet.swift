import SwiftUI

/// Every choice the app has: a short list that is seen whole, and behind each of its lines who
/// writes and with which tools, what the pencil's own gestures do (as chosen in the iPad's
/// settings, shown here and never changed), what fingers do, how a notebook is shown, and what a
/// new one begins with.
struct SettingsSheet: View {
    /// The writing tools, for what holding the pencil still does.
    @Bindable var tools: ToolState
    /// Shows the trash in the library. Nil in a notebook: there it opens inside the settings.
    var openTrash: (() -> Void)?
    /// Asks for files to bring in, once the settings are gone. Nil in a notebook: files come into the library.
    var bringFiles: (() -> Void)?
    /// Shows the first opening once more, once the settings are gone. Nil in a notebook: it stands over the library.
    var showOpening: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(InputSettings.fingerDraws) private var fingerDraws = false
    @AppStorage(InputSettings.systemTools) private var systemTools = false
    @AppStorage(InputSettings.scribbleErases) private var scribbleErases = false
    @AppStorage(InputSettings.inkFills) private var inkFills = true
    @AppStorage("text.pencil") private var pencilTypes = true
    @AppStorage(InputSettings.pinchZoom) private var pinchZoom = true
    @AppStorage(InputSettings.twoFingerUndo) private var twoFingerUndo = true
    @AppStorage(InputSettings.threeFingerRedo) private var threeFingerRedo = true
    @AppStorage(InputSettings.tapsTwice) private var tapsTwice = false
    @AppStorage(InputSettings.restOpensWindow) private var restOpensWindow = false
    @AppStorage(InputSettings.fourFingerFocus) private var fourFingerFocus = true
    @AppStorage(InputSettings.onePage) private var onePage = false
    @AppStorage(InputSettings.turnAnimation) private var turnAnimation = true
    @AppStorage(InputSettings.stayAwake) private var stayAwake = false
    @AppStorage(InputSettings.statusBar) private var statusBar = false
    @AppStorage(InputSettings.switcher) private var switcher = true
    @AppStorage(InputSettings.tabs) private var tabs = false
    @AppStorage(InputSettings.pageCounter) private var pageCounter = true
    @AppStorage(InputSettings.focusHelp) private var focusHelp = true
    @AppStorage(AppLook.key) private var look = AppLook.system
    @AppStorage(AppLook.from) private var darkFrom = AppLook.usual.from
    @AppStorage(AppLook.to) private var darkTo = AppLook.usual.to
    @AppStorage(InputSettings.pageNight) private var pageNight = true
    /// Some of the tips were said already, and can be asked for again.
    @State private var told = Tip.anyTold()
    @AppStorage(Feel.key) private var feel = true
    @AppStorage(HoverChoice.key) private var hover = HoverChoice.system
    @AppStorage(RulerUnits.key) private var rulerUnits = RulerUnits.auto
    @AppStorage(PenPressure.Curve.key) private var penCurve = PenPressure.Curve.balanced
    @AppStorage(QuickInk.key) private var quickInk = ""
    @State private var arranging = ["order", "ruler-order"].contains(Launch.sample)
    /// What a new notebook begins with.
    @State private var fresh = NewNotebook.saved()
    @State private var startingOver = false
    /// The steadying of all the pens, and the one that was asked for while some have their own.
    @State private var steadying = Smoothing.off
    @State private var asksSteadying: Smoothing?
    /// The screen behind a row that the screenshot script asked for.
    @State private var behind: String?
    @Environment(NotebookStore.self) private var store
    @Environment(CopyDesk.self) private var copies: CopyDesk?
    @Environment(LessonDesk.self) private var lessons: LessonDesk?
    @Environment(SederDesk.self) private var seder: SederDesk?

    var body: some View {
        // The screens behind some of the rows have the system's own bar, with its way back.
        NavigationStack { list.toolbar(.hidden, for: .navigationBar) }
            .tint(switchTint)
            .modifier(WearsLook()) // the sheet changes with what is chosen in it
            // High enough for the whole list: what is under the edge is taken for missing.
            .frame(idealWidth: Space.steps(145), idealHeight: Space.steps(215))
            .onChange(of: fresh) { fresh.save() }
            .sheet(isPresented: $arranging) { ToolOrderSheet(tools: tools).environment(\.layoutDirection, .rightToLeft) }
            .fittedSheet()
    }

    private var list: some View {
        VStack(spacing: 0) {
            SheetBar(title: "הגדרות") {
                RoundKey("סגירה", "xmark", raised: true) { dismiss() }
                    .accessibilityIdentifier("settings.done")
            } trailing: { EmptyView() }
            Form {
                if let seder {
                    Section {
                        NavigationLink { SederScreen(desk: seder) } label: { SettingRow(icon: "link", title: SederScreen.title, value: SederScreen.brief(seder.connection.state)) }
                            .accessibilityIdentifier("settings.seder")
                    }
                }
                // What a newcomer looks for first, each with how it stands now.
                Section {
                    if let copies {
                        NavigationLink { CopyScreen(desk: copies) } label: { SettingRow(icon: "externaldrive", title: "גיבוי", value: copies.brief) }
                            .accessibilityIdentifier("settings.copies")
                        NavigationLink { TakeOutScreen(copies: copies) } label: { SettingRow(icon: "square.and.arrow.up", title: TakeOutScreen.title, value: copies.takeOut.brief) }
                            .accessibilityIdentifier("settings.takeOut")
                    }
                    if let lessons {
                        NavigationLink { LessonSettings(desk: lessons) } label: {
                            SettingRow(icon: "calendar", title: LessonSettings.title, value: lessons.isInUse ? "פועל" : "כבוי")
                        }
                        .accessibilityIdentifier("settings.lessons")
                    }
                    if let bringFiles {
                        NavigationLink {
                            MoveInScreen {
                                dismiss()
                                bringFiles()
                            }
                        } label: { SettingRow(icon: "square.and.arrow.down", title: MoveInScreen.title) }
                            .accessibilityIdentifier("settings.moveIn")
                    }
                }
                Section {
                    group("כתיבה", "pencil.tip", "writing") { writing }
                    if !systemTools {
                        NavigationLink { TypingSettings() } label: { SettingRow(icon: "textformat", title: "הקלדה") }
                            .accessibilityIdentifier("settings.typing")
                    }
                    group("Apple Pencil", "pencil", "pencil") { pencil }
                    group("מחוות", "hand.draw", "gestures") { gestures }
                    group("תצוגה", "circle.lefthalf.filled", "view") { view; night }
                    group("מחברת חדשה", "plus.square", "newNotebook") { newNotebook }
                }
                Section {
                    NavigationLink { LockSettings() } label: { SettingRow(icon: "lock", title: "נעילת מחברות", value: store.locks.hasPassword ? "פועל" : "כבוי") }
                        .accessibilityIdentifier("settings.locks")
                    NavigationLink { StorageScreen() } label: { SettingRow(icon: "internaldrive", title: "מקום באייפד") }
                        .accessibilityIdentifier("settings.storage")
                    let trash = SettingRow(icon: "trash", title: "סל מחזור", value: store.trashItems.isEmpty ? nil : "\(store.trashItems.count)")
                    if let openTrash {
                        Button {
                            dismiss()
                            openTrash()
                        } label: { trash }
                            .accessibilityIdentifier("settings.trash")
                    } else {
                        NavigationLink {
                            TrashView().padding(.top, Space.s4).background(Color.ground).navigationTitle("סל מחזור").navigationBarTitleDisplayMode(.inline)
                        } label: { trash }
                            .accessibilityIdentifier("settings.trash")
                    }
                }
                Section {
                    NavigationLink { ReportScreen() } label: { SettingRow(icon: "envelope", title: ReportScreen.title) }
                        .accessibilityIdentifier("settings.report")
                    group("טיפים ואיפוס", "lightbulb", "help") { help }
                    NavigationLink { AboutScreen() } label: { SettingRow(icon: "info.circle", title: "על האפליקציה", value: "גרסה \(Troubles.version)") }
                        .accessibilityIdentifier("settings.version")
                }
            }
            .formStyle(.grouped)
            .environment(\.defaultMinListRowHeight, Size.line)
            .listSectionSpacing(Space.s5)
            .contentMargins(.top, Space.s2, for: .scrollContent)
            .task { if ["copies", "copies-cloud", "lessons-settings", "settings-writing", "settings-typing", "move-in", "report", "about", "course-site", "platform-off", "platform-on", "platform-again"].contains(Launch.sample) { behind = Launch.sample } }
            .task {
                guard let state = Launch.takeOut, let copies else { return }
                Launch.seedTakeOut(copies, state)
                behind = "take-out"
            }
            .navigationDestination(item: $behind) { screen in
                if screen == "copies" || screen == "copies-cloud", let copies { CopyScreen(desk: copies) }
                if screen == "take-out", let copies { TakeOutScreen(copies: copies).frame(maxWidth: Launch.takeOut == "narrow" ? 375 : nil) }
                if screen == "lessons-settings", let lessons { LessonSettings(desk: lessons) }
                if screen == "settings-writing" { page("כתיבה") { writing } }
                if screen == "settings-typing" { TypingSettings() }
                if screen == "move-in" { MoveInScreen {} }
                if screen == "report" { ReportScreen() }
                if screen == "about" || screen == "course-site" { AboutScreen() }
                if screen.hasPrefix("platform"), let seder { SederScreen(desk: seder) }
            }
        }
        .background(Color.ground)
    }

    /// A line of the short list, and the choices behind it.
    private func group(_ title: String, _ icon: String, _ key: String, @ViewBuilder _ rows: () -> some View) -> some View {
        NavigationLink { page(title, rows) } label: { SettingRow(icon: icon, title: title) }
            .accessibilityIdentifier("settings.\(key)")
    }

    private func page(_ title: String, @ViewBuilder _ rows: () -> some View) -> some View {
        Form { rows() }
            .formStyle(.grouped)
            .listSectionSpacing(Space.s5)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var help: some View {
        Section {
            Button {
                Tip.startAgain()
                told = false
            } label: {
                SettingRow(icon: "lightbulb", title: "להציג שוב את הטיפים", text: "כל טיפ יופיע שוב במקום שלו.",
                           titleStyle: told ? AnyShapeStyle(Color.link) : AnyShapeStyle(Color.text), tick: !told)
            }
            .disabled(!told) // they are already on their way
            .accessibilityIdentifier("settings.showTips")
            if let showOpening {
                Button {
                    dismiss()
                    showOpening()
                } label: {
                    SettingRow(icon: "play.circle", title: "להצגת הפתיחה שוב", text: "המסכים של הפעם הראשונה. המחברות שלך נשארות כמו שהן.")
                }
                .accessibilityIdentifier("settings.showOpening")
            }
        }
        Section {
            Button("איפוס ההגדרות", role: .destructive) { startingOver = true }
                .accessibilityIdentifier("settings.startOver")
                .alert("לאפס את ההגדרות?", isPresented: $startingOver) {
                    Button("איפוס", role: .destructive) { startOver() }
                    Button("ביטול", role: .cancel) {}
                } message: {
                    Text("העטים השמורים, הצבעים, סרגל הכלים וכל הבחירות שבהגדרות יחזרו להיות כמו בהתחלה. המחברות, הסיסמה, הגיבוי והיומן נשארים כמו שהם.")
                }
        } footer: {
            Text("העטים והבחירות חוזרים להיות כמו בהתחלה. המחברות לא משתנות.")
        }
    }

    private func steady(_ level: Smoothing, resets: Bool) {
        tools.setSteadying(level, resets: resets)
        steadying = level
    }

    private func startOver() {
        StartOver.clear(.standard)
        if Launch.toolDefaults != .standard { StartOver.clear(Launch.toolDefaults) }
        tools.startOver()
        fresh = NewNotebook.saved()
        told = false
        steadying = tools.steadying
    }

    // MARK: Sections

    @ViewBuilder private var writing: some View {
        Section("מה כותב") {
            toggle($fingerDraws, "fingerDraws", "hand.raised", "כתיבה באצבע", fingerDraws
                ? "גם האצבע כותבת. גוללים ומגדילים בשתי אצבעות." : "רק העט כותב, והאצבע גוללת.")
            if !systemTools {
                toggle($pencilTypes, "pencilTypes", "textformat", "כתב יד הופך לטקסט", pencilTypes
                    ? "כשכלי הטקסט נבחר, האותיות שכותבים בעט הופכות למוקלדות. ה-iPad לא קורא כתב יד בעברית." : "כשכלי הטקסט נבחר, העט רק מציב תיבות.")
            }
        }
        if !systemTools {
            Section {
                Picker(selection: $penCurve) {
                    ForEach(PenPressure.Curve.allCases, id: \.self) { Text(PenChoiceWords.name(of: $0)).tag($0) }
                } label: { SettingRow(icon: "pencil.tip", title: PenChoiceWords.title, text: PenChoiceWords.text) }
                    .accessibilityIdentifier("settings.penChoice")
                if QuickInk.isAsked {
                    toggle(Binding(get: { quickInk == QuickInk.on }, set: { quickInk = $0 ? QuickInk.on : "" }), "quickInk", "hare",
                           QuickInkWords.title, QuickInkWords.text(quickInk, steps: QuickInk.steps))
                }
            }
            Section("קווים וצורות") {
                Picker(selection: Binding(get: { steadying }, set: { level in
                    if tools.hasOwnSteadying { asksSteadying = level } else { steady(level, resets: false) }
                })) {
                    ForEach(Smoothing.allCases, id: \.self) { Text($0.name).tag($0) }
                } label: { SettingRow(icon: "scribble.variable", title: ToolWords.smoothing, text: "מחליק רעידות של היד. לכל העטים, ואפשר גם לכל עט בנפרד.") }
                    .accessibilityIdentifier("settings.steadying")
                    .onAppear { steadying = tools.steadying }
                    .alert("לכמה עטים יש החלקה משלהם", isPresented: Binding(get: { asksSteadying != nil }, set: { if !$0 { asksSteadying = nil } }), presenting: asksSteadying) { level in
                        Button("לשנות את כולם") { steady(level, resets: true) }
                        Button("להשאיר אותם") { steady(level, resets: false) }
                        Button("ביטול", role: .cancel) {}
                    }
                toggle($tools.snapsOnHold, "snapsOnHold", "line.diagonal", "קו ישר וצורות בהחזקה", tools.snapsOnHold
                    ? "מציירים, מחזיקים את העט במקום, והציור מתיישר." : "הציור נשאר כמו שצויר.")
                toggle($inkFills, "inkFills", "paintbrush.pointed", "מילוי בהחזקה", inkFills
                    ? "מחזיקים את העט בתוך צורה סגורה, והיא מתמלאת בצבע." : "החזקה בתוך צורה סגורה לא צובעת אותה.")
                toggle($scribbleErases, "scribbleErases", "scribble", "קשקוש מוחק", scribbleErases
                    ? "מקשקשים עם העט על מה שכתוב, והוא נמחק." : "קשקוש נשאר על הדף כמו כל קו.")
            }
        }
        Section {
            if !systemTools {
                Button { arranging = true } label: {
                    SettingRow(icon: "slider.horizontal.3", title: ToolWords.arrange, text: "אילו כלים מופיעים בסרגל, ובאיזה סדר.")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings.toolOrder")
            }
            group(Self.rest, "ellipsis.circle", "writingRest") { writingRest }
        }
    }

    private static let rest = "עוד אפשרויות"

    /// What few change, a step behind the rest.
    private var writingRest: some View {
        Section {
            if !systemTools {
                if tools.snapsOnHold {
                    HStack(spacing: Space.s4) {
                        SettingRow(icon: "timer", title: "כמה זמן מחזיקים", text: "עד שהקו או הצורה מתיישרים: \(Words.seconds(tools.dwell))")
                        Slider(value: Binding(get: { tools.dwell }, set: { tools.setDwell($0) }), in: ToolState.dwellRange, step: 0.1)
                            .frame(width: 200)
                            .accessibilityLabel("כמה זמן מחזיקים")
                            .accessibilityIdentifier("settings.dwell")
                    }
                }
                Picker(selection: $rulerUnits) {
                    ForEach(RulerUnits.allCases, id: \.self) { Text(RulerWords.name(of: $0)).tag($0) }
                } label: { SettingRow(icon: "ruler", title: RulerWords.unitsTitle, text: RulerWords.unitsText) }
                    .accessibilityIdentifier("settings.rulerUnits")
            }
            toggle($systemTools, "systemTools", "pencil.and.outline", "סרגל הכלים של Apple", systemTools
                ? "הכלים של Apple מופיעים במקום סרגל הכלים של המחברת." : "כותבים עם סרגל הכלים של המחברת.")
        }
    }

    private var pencil: some View {
        Section {
            SettingRow(icon: "pencil", title: "הקשה כפולה על העט (דור 2 ו-Pro)", text: gesture(InputSettings.tapAsk), value: InputSettings.doubleTap)
            SettingRow(icon: "pencil", title: "לחיצה על העט (Pencil Pro)", text: gesture(InputSettings.squeezeAsk), value: InputSettings.squeeze)
            NavigationLink { ArcSettings(tools: tools) } label: { SettingRow(icon: "circle.dashed", title: ArcWords.title, text: ArcWords.text) }
                .accessibilityIdentifier("settings.arc")
            Picker(selection: $hover) {
                ForEach(HoverChoice.allCases, id: \.self) { Text(HoverWords.name(of: $0)).tag($0) }
            } label: { SettingRow(icon: "dot.circle", title: HoverWords.title, text: HoverWords.text) }
                .accessibilityIdentifier("settings.hover")
            toggle($feel, "feel", "waveform", "רטט בעט", "רק Apple Pencil Pro רוטט. האייפד עצמו לא רוטט, וגם לא עט אחר.")
                .felt(.success, feel) { $1 }
        } footer: {
            Text("בכל עט אחר, גם בעט פשוט: מניחים אצבע על הדף ובוחרים \"כלי הכתיבה\". הכלים נפתחים שם.")
        }
    }

    @ViewBuilder private var gestures: some View {
        Section {
            toggle($pinchZoom, "pinchZoom", "arrow.up.left.and.arrow.down.right", "הגדלה בצביטה", pinchZoom
                ? "שתי אצבעות מגדילות ומקטינות את הדף." : "הגודל לא משתנה באצבעות, רק בתפריט המחברת.")
            toggle($twoFingerUndo, "twoFingerUndo", "arrow.uturn.left", "הקשה בשתי אצבעות: ביטול", twoFingerUndo
                ? "הקשה מבטלת את הקו האחרון." : "ביטול רק בכפתור.")
            toggle($threeFingerRedo, "threeFingerRedo", "arrow.uturn.right", "הקשה בשלוש אצבעות: חזרה", threeFingerRedo
                ? "הקשה מחזירה את מה שבוטל." : "חזרה רק בכפתור.")
            toggle($restOpensWindow, "restOpensWindow", "rectangle.bottomhalf.inset.filled", "אצבע שנחה על הדף: חלון כתיבה", restOpensWindow
                ? "החלון נפתח במקום שבו האצבע נחה." : "אצבע שנחה פותחת תפריט, ובו גם חלון הכתיבה.")
            toggle($fourFingerFocus, "fourFingerFocus", "rectangle.expand.vertical", "הקשה בארבע אצבעות: רק הדף", fourFingerFocus
                ? "הקשה מסתירה את הסרגלים, ועוד הקשה מחזירה אותם." : "מסתירים את הסרגלים רק בתפריט המחברת.")
            toggle($switcher, "switcher", "rectangle.righthalf.inset.filled.arrow.right", "החלקה מהקצה: רשימת המחברות", switcher
                ? "אצבע שנכנסת מהקצה הימני פותחת את המחברות האחרונות." : "אצבע שנכנסת מהקצה הימני חוזרת לספרייה.")
        }
        Section {
            group(Self.rest, "ellipsis.circle", "gesturesRest") {
                Section {
                    toggle($tapsTwice, "tapsTwice", "hand.tap", "ביטול וחזרה בהקשה כפולה", tapsTwice
                        ? "צריך להקיש פעמיים, כך שהקשה בטעות לא מבטלת." : "הקשה אחת מספיקה.")
                    toggle($focusHelp, "focusHelp", "questionmark", "עזרה כשרואים רק את הדף", focusHelp
                        ? "כפתור קטן בפינה מראה מה עושות האצבעות." : "אין כפתור עזרה בפינה.")
                }
            }
        }
    }

    private var view: some View {
        Section {
            toggle($tabs, "tabs", "menubar.rectangle", "לשוניות", tabs
                ? "המחברות הפתוחות מופיעות מעל הדף, כשיש יותר מאחת." : "עוברים בין מחברות ברשימת המחברות.")
            toggle($onePage, "onePage", "rectangle.portrait", "דף אחד בכל פעם", onePage
                ? "מדפדפים הצידה, דף אחרי דף." : "כל הדפים בגלילה אחת.")
            toggle($pageCounter, "pageCounter", "number", "מספר הדף", pageCounter
                ? "מופיע מעל הדף, עם חצים לדף הקודם ולדף הבא." : "מופיע רק מתחת לשם המחברת.")
            toggle($turnAnimation, "turnAnimation", "book.pages", "תנועה בדפדוף", turnAnimation
                ? "הדף זז הצידה כשמדפדפים." : "הדף הבא מופיע מיד.")
            toggle($statusBar, "statusBar", "clock", "שעה וסוללה במחברת", statusBar
                ? "מוצגות למעלה גם כשמחברת פתוחה." : "מוסתרות כשמחברת פתוחה.")
            toggle($stayAwake, "stayAwake", "sun.max", "המסך נשאר דלוק", stayAwake
                ? "האייפד לא ננעל כשמחברת פתוחה." : "האייפד ננעל כמו שנקבע בהגדרות שלו.")
        }
    }

    /// The app's own look, and whether the pages go with it.
    private var night: some View {
        Section("כהה ובהיר") {
            Picker(selection: $look) {
                ForEach(AppLook.allCases, id: \.self) { Text($0.name).tag($0) }
            } label: {
                SettingRow(icon: "circle.lefthalf.filled", title: "מראה האפליקציה", text: "הסרגלים, הספרייה והתפריטים.")
            }
            .accessibilityIdentifier("settings.look")
            if look == .hours {
                DatePicker("כהה משעה", selection: hour($darkFrom), displayedComponents: .hourAndMinute)
                DatePicker("עד שעה", selection: hour($darkTo), displayedComponents: .hourAndMinute)
            }
            toggle($pageNight, "pageNight", "moon", "גם הדף כהה", pageNight
                ? "כשהאפליקציה כהה, דף בהיר מוצג כהה והדיו בהיר. בקובץ ובשיתוף שום צבע לא משתנה." : "הדף נשאר בצבע שלו גם כשהאפליקציה כהה.")
        }
    }

    private func hour(_ minute: Binding<Int>) -> Binding<Date> {
        Binding(get: { AppLook.date(at: minute.wrappedValue) }, set: { minute.wrappedValue = AppLook.minute(of: $0) })
    }

    @ViewBuilder private var newNotebook: some View {
        Section {
            LabeledContent("שם") {
                TextField(NewNotebook.plainWord, text: $fresh.word)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel("שם של מחברת חדשה")
                    .accessibilityIdentifier("settings.newName")
            }
            Picker("תאריך בשם", selection: $fresh.date) {
                ForEach(NewNotebook.DatePlace.allCases) { Text($0.title).tag($0) }
            }
            .accessibilityIdentifier("settings.newDate")
            Toggle("שעה בשם", isOn: $fresh.time)
                .accessibilityIdentifier("settings.newTime")
        } footer: {
            Text("למשל: \(fresh.title())")
        }
        Section {
            toggle(Binding(get: { fresh.page != nil }, set: { fresh.page = $0 ? Library.lastPaper(store.notebooks, shelf: store.templates) : nil }),
                   "newPaper", "doc.text", "נייר קבוע למחברות חדשות", fresh.page != nil
                       ? "כל מחברת חדשה מתחילה בנייר הזה." : "מחברת חדשה מתחילה בנייר של המחברת הקודמת.")
            if let page = fresh.page {
                let style = Binding(get: { fresh.page ?? page }, set: { fresh.page = $0 })
                PaperPicker(style: style)
                    .buttonStyle(.plain)
                SheetPicker(size: style.size, sideways: style.sideways)
            }
        }
    }

    /// A switch, with a line that says what happens as it stands now.
    private func toggle(_ on: Binding<Bool>, _ key: String, _ icon: String, _ title: String, _ text: String) -> some View {
        Toggle(isOn: on) { SettingRow(icon: icon, title: title, text: text) }
            .accessibilityIdentifier("settings.\(key)")
    }

    /// What a gesture of the pencil does here: the iPad's settings choose, and the tools in
    /// use carry it out.
    private func gesture(_ ask: PencilAsk) -> String {
        systemTools ? "לפי הגדרות האייפד, בכלים של Apple." : "לפי הגדרות האייפד: \(ask.does)."
    }

    /// A switch that is on is dark blue; on a dark screen the system's own colour reads better.
    private var switchTint: Color? { colorScheme == .dark ? nil : Color.mark }
}

/// One row: a picture, what it is about, a line that says why where it is needed, and at its end
/// what the iPad's settings say or a tick.
struct SettingRow: View {
    let icon: String
    let title: String
    var text: String?
    var value: String?
    var titleStyle = AnyShapeStyle(Color.text)
    var tick = false

    var body: some View {
        HStack(spacing: Space.s4) {
            Image(icon: icon)
                .font(.iconRow)
                .foregroundStyle(Color.icon)
                .frame(width: Size.iconColumn)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s1) {
                Text(title).font(.app(.body)).foregroundStyle(titleStyle)
                if let text { Text(text).font(.app(.note)).lineSpacing(2).foregroundStyle(Color.text2) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.s3)
            if let value {
                Text(value).font(.app(.label)).foregroundStyle(Color.text2)
            }
            if tick {
                Image(icon: "checkmark").font(.iconSmall).foregroundStyle(Color.text2).accessibilityLabel("פועל")
            }
        }
        .padding(.vertical, text == nil ? 0 : Space.s1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
