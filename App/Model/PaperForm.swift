import CoreGraphics
import Foundation

/// A sheet beyond the five papers of `Paper`: another ruling, or a form with headings to write
/// under. A page keeps its name as a string (`Page.form`), beside the nearest of the five in
/// `Page.paper`: a build that does not know the name shows that one, and still reads the index.
nonisolated enum PaperForm: String, CaseIterable, Identifiable, Sendable {
    // Rulings
    case college, narrowRule, engineering, hexagons, isometric, columns2, columns3, letters, mizige, tianzige, staves
    case cornellGrid, cornellDots
    // Study
    case timetable, lecture, reading, exam, assignments, mindMap, semester, studyWeek, studySession, course, teamwork
    case mathSheet, labSheet, words, essay
    // Planning
    case day, week, month, route, trip, goals, meals, budget, story4, story6, recipe
    // Personal
    case todo, habits, journal, myGoals, gratitude, selfCare, sleep, wellness

    var id: Self { self }

    enum Group: String, CaseIterable, Identifiable, Sendable {
        case basic, study, planning, personal
        var id: Self { self }

        var title: String {
            switch self {
            case .basic: "בסיסי"
            case .study: "לימודים"
            case .planning: "תכנון"
            case .personal: "אישי"
            }
        }

        var forms: [PaperForm] { PaperForm.allCases.filter { $0.group == self } }
    }

    var group: Group {
        switch self {
        case .college, .narrowRule, .engineering, .hexagons, .isometric, .columns2, .columns3, .letters, .mizige, .tianzige, .staves,
             .cornellGrid, .cornellDots: .basic
        case .timetable, .lecture, .reading, .exam, .assignments, .mindMap, .semester, .studyWeek, .studySession, .course, .teamwork,
             .mathSheet, .labSheet, .words, .essay: .study
        case .day, .week, .month, .route, .trip, .goals, .meals, .budget, .story4, .story6, .recipe: .planning
        case .todo, .habits, .journal, .myGoals, .gratitude, .selfCare, .sleep, .wellness: .personal
        }
    }

    /// Whether it is lines alone, whose distance the student chooses, and not a form with words.
    var isRuling: Bool { group == .basic }

    var title: String {
        switch self {
        case .college: "שורות עם שוליים"
        case .narrowRule: "שורות צפופות"
        case .engineering: "משבצות הנדסה"
        case .hexagons: "משושים"
        case .isometric: "איזומטרי"
        case .columns2: "שני טורים"
        case .columns3: "שלושה טורים"
        case .letters: "תרגול כתב"
        case .mizige: "תרגול סינית, אלכסונים"
        case .tianzige: "תרגול סינית, צלב"
        case .staves: "חמשות"
        case .cornellGrid: "קורנל משבצות"
        case .cornellDots: "קורנל נקודות"
        case .timetable: "מערכת שעות"
        case .lecture: "סיכום הרצאה"
        case .reading: "סיכום מאמר"
        case .exam: "תוכנית לבחינה"
        case .assignments: "מעקב מטלות"
        case .mindMap: "מפת חשיבה"
        case .semester: "מבט על הסמסטר"
        case .studyWeek: "שבוע לימודים"
        case .studySession: "מפגש לימוד"
        case .course: "דף קורס"
        case .teamwork: "עבודה בקבוצה"
        case .mathSheet: "דף תרגילים"
        case .labSheet: "דוח מעבדה"
        case .words: "מונחים והגדרות"
        case .essay: "תכנון עבודה כתובה"
        case .day: "יום"
        case .week: "שבוע"
        case .month: "חודש"
        case .route: "מסלול היום"
        case .trip: "תכנון נסיעה"
        case .goals: "יעדים"
        case .meals: "ארוחות לשבוע"
        case .budget: "תקציב"
        case .story4: "לוח סיפור, 4"
        case .story6: "לוח סיפור, 6"
        case .recipe: "מתכון"
        case .todo: "משימות"
        case .habits: "מעקב הרגלים"
        case .journal: "יומן אישי"
        case .myGoals: "יעדים אישיים"
        case .gratitude: "תודות"
        case .selfCare: "זמן לעצמי"
        case .sleep: "שינה"
        case .wellness: "איך עבר השבוע"
        }
    }

    /// The nearest of the five papers: what a build that does not know this one shows.
    var paper: Paper {
        switch self {
        case .college, .narrowRule, .columns2, .columns3, .letters: .lined
        case .engineering, .hexagons, .isometric, .mizige, .tianzige: .grid
        case .cornellGrid, .cornellDots: .cornell
        default: .blank
        }
    }

    /// The distance between its lines, squares or cells when none was chosen, in canvas points.
    var spacing: CGFloat {
        switch self {
        case .college: 26 // 7.1 mm on an A4
        case .narrowRule: 23 // 6.4 mm
        case .engineering: 18 // 5 mm
        case .hexagons, .isometric, .cornellGrid, .cornellDots: 24
        case .letters: 20
        case .mizige, .tianzige: 88
        case .staves: 9
        default: 32
        }
    }
}

/// A colour of paper beyond the five of `PaperColor`, some with a texture. A page keeps its
/// name, or a colour of the student's own as "#RRGGBB" (`Page.tint`), beside the white or the
/// dark paper it is nearest to: that one says how ink shows on it, and is what a build that
/// does not know the name shows.
nonisolated enum PaperTint: String, CaseIterable, Identifiable, Sendable {
    case sky, sand, purple, green, pink, blue, navy, grey, brown
    case smooth, beach, speckle, denim, sticky
    var id: Self { self }

    /// The two that stand beside the five; the rest are behind "more".
    static let first: [PaperTint] = [.sky, .sand]
    static let more: [PaperTint] = allCases.filter { !first.contains($0) }

    var title: String {
        switch self {
        case .sky: "תכלת"
        case .sand: "חום בהיר"
        case .purple: "סגול"
        case .green: "ירוק"
        case .pink: "ורוד"
        case .blue: "כחול"
        case .navy: "כחול כהה"
        case .grey: "אפור כהה"
        case .brown: "חום"
        case .smooth: "נייר חלק"
        case .beach: "חול"
        case .speckle: "נייר מנוקד"
        case .denim: "ג׳ינס"
        case .sticky: "פתק"
        }
    }

    var rgb: UInt32 {
        switch self {
        case .sky: 0xE4F0FA
        case .sand: 0xF1E6D6
        case .purple: 0xE6DDF5
        case .green: 0xDCEEDD
        case .pink: 0xFADFE6
        case .blue: 0xB9D3F2
        case .navy: 0x1C2A45
        case .grey: 0xC9CCD2
        case .brown: 0xCDB193
        case .smooth: 0xF6F2EA
        case .beach: 0xEBDDBE
        case .speckle: 0xF3EFE6
        case .denim: 0x33507A
        case .sticky: 0xFFF1A6
        }
    }

    enum Texture: Sendable { case grain, coarse, flecks, weave }

    var texture: Texture? {
        switch self {
        case .smooth: .grain
        case .beach: .coarse
        case .speckle: .flecks
        case .denim: .weave
        default: nil
        }
    }

    // MARK: A name as a page keeps it

    /// The colour behind a name, or nil for none and for one this build does not know.
    static func rgb(of name: String?) -> UInt32? {
        guard let name else { return nil }
        if let tint = PaperTint(rawValue: name) { return tint.rgb }
        guard name.count == 7, name.first == "#" else { return nil }
        return UInt32(name.dropFirst(), radix: 16)
    }

    static func name(red: CGFloat, green: CGFloat, blue: CGFloat) -> String {
        let part = { (value: CGFloat) in UInt32((min(1, max(0, value)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", part(red), part(green), part(blue))
    }

    /// How light a colour is to the eye, from 0 to 1.
    static func lightness(_ rgb: UInt32) -> CGFloat {
        let part = { (shift: UInt32) in CGFloat((rgb >> shift) & 0xFF) / 255 }
        return 0.299 * part(16) + 0.587 * part(8) + 0.114 * part(0)
    }

    /// The paper ink is shown on as it is on this colour.
    static func base(of name: String) -> PaperColor {
        rgb(of: name).map { lightness($0) < 0.45 ? .dark : .white } ?? .white
    }
}

nonisolated extension Page {
    /// The ruling or form this build knows by the page's name for it.
    var known: PaperForm? { form.flatMap(PaperForm.init) }

    /// The sheet it is printed on, when that is not the one its size says.
    var named: PaperSize? { sheet.flatMap(PaperSize.init) }

    /// Where the first line of a ruling lies.
    var topMargin: CGFloat { narrow == true ? 40 : 96 }

    /// The distance the student chose for its lines, else the paper's `own`.
    func distance(own: CGFloat) -> CGFloat { lineSpacing.points(own: own, on: size, sheet: named) }

    /// What the name in `form` of a page that shows a template of the student's own begins with.
    /// After it comes the hash of the template, a PDF of one page, kept as a slide is (`background`).
    static let own = "own."

    var isOwn: Bool { form?.hasPrefix(Self.own) ?? false }
    var isCover: Bool { form?.hasPrefix("cover.") ?? false }
    var isDiary: Bool { form?.hasPrefix("diary.") ?? false }

    /// All that can be chosen for its paper, as it is now.
    var style: PageStyle {
        let place = background == nil ? PaperSize.of(size, named: named) : nil
        return PageStyle(paper: paper, color: paperColor, spacing: lineSpacing, size: place?.sheet ?? .a4, sideways: place?.sideways ?? false,
                         form: form, tint: tint, narrow: narrow)
    }

    /// Takes the paper of `style`: ruling, colour, distance and margins, all but the sheet. A
    /// cover stays the cover it is and a diary's page keeps its days: they take the colour,
    /// which says how the ink on them is shown. A page of a file keeps the file's page, whatever
    /// template is chosen for it. The store gives a page with a template of the student's own the
    /// file it shows (`NotebookStore.keepTemplate`).
    mutating func wear(_ style: PageStyle) {
        paperColor = style.color
        guard !isCover else { return }
        tint = style.tint
        spacing = style.spacing == .regular ? nil : style.spacing
        narrow = style.narrow == true ? true : nil
        guard !isDiary else { return }
        let own = style.form?.hasPrefix(Self.own) ?? false
        if own, !isOwn, background != nil { return }
        if isOwn, style.form != form { background = nil }
        (paper, form) = (style.paper, style.form)
    }

    /// Whether the page can be given another sheet: a page of a file has the file's size, and a
    /// diary's page the places of its days.
    var takesSheet: Bool { !isDiary && (background == nil || isOwn) }

    /// This page on another sheet, with what lies behind it as large as fits there.
    func on(_ size: PaperSize, sideways: Bool) -> Page {
        var page = self
        (page.size, page.sheet) = (size.points(sideways: sideways), size.isNamed ? size.rawValue : nil)
        if page.size != self.size { page.background = background?.fitting(page.size) }
        return page
    }

    /// Looks again as `other`, which is this page as it was.
    mutating func putBack(_ other: Page) {
        (paper, paperColor, form, tint) = (other.paper, other.paperColor, other.form, other.tint)
        (spacing, narrow, background) = (other.spacing, other.narrow, other.background)
        (size, sheet) = (other.size, other.sheet)
    }
}

nonisolated extension PageStyle {
    /// One of the five papers.
    mutating func choose(_ paper: Paper) { (self.paper, form) = (paper, nil) }

    /// Another ruling, or a form.
    mutating func choose(_ form: PaperForm) { (paper, self.form) = (form.paper, form.rawValue) }

    /// One of the five colours.
    mutating func choose(_ color: PaperColor) { (self.color, tint) = (color, nil) }

    /// Another colour, by its name.
    mutating func choose(tint: String) { (color, self.tint) = (PaperTint.base(of: tint), tint) }

    var known: PaperForm? { form.flatMap(PaperForm.init) }

    /// What it is called: "שורות", "מערכת שעות".
    var title: String { known?.title ?? paper.title }

    var colorTitle: String { tint.map { PaperTint(rawValue: $0)?.title ?? "צבע משלך" } ?? color.title }

    /// Whether it has lines whose distance can be chosen.
    var hasSpacing: Bool { known?.isRuling ?? (paper != .blank) }
}
