/// The words of the ruler and of measuring, in one place, so a test reads the same ones.
enum RulerWords {
    static func degrees(_ count: Int) -> String { count == 1 ? "מעלה אחת" : "\(count) מעלות" }
    static let choices = "אפשרויות הסרגל"
    static let units = "יחידות"
    static let unitsTitle = "היחידות של הסרגל"
    static let unitsText = "מה סופרים הסימנים שלאורך הסרגל."
    static func name(of units: RulerUnits) -> String {
        switch units {
        case .auto: "לפי הגדרות האייפד"
        case .metric: "סנטימטרים"
        case .imperial: "אינצ׳ים"
        }
    }
    static let scale = "קנה מידה של הסרגל"
    static let otherScale = "אחר…"
    static let otherScaleHint = "כמה ס״מ במציאות הם ס״מ אחד בדף. למשל 1:50"
    static let angle = "מדידת זווית"
    static let angleHint = "הקשה על המצפן מציגה את הזווית מהצד השני. הקשה כפולה מתחילה מכאן. לחיצה ארוכה מסיימת."
    static let complement = "הזווית מהצד השני"
    static let fromHere = "מדידה מכאן"
    static let stamp = "ציור קו לאורך הסרגל"
    static let close = "סגירת הסרגל"
    static let done = "אישור"
    static let cancel = "ביטול"
}

/// The words of measuring to scale.
enum MeasureWords {
    static let title = "מדידה לפי קנה מידה"
    static let setScale = "קביעת קנה מידה"
    static let drawKnown = "מותחים קו לאורך משהו שהאורך שלו ידוע. לפיו יימדד כל השאר במחברת."
    static let howLong = "מה האורך של מה שסימנת?"
    static let length = "אורך"
    static let back = "חזרה"
    static let go = "המשך"
    static let drawLine = "מותחים קו כדי לדעת את האורך."
    static let drawBox = "מותחים מלבן כדי לדעת את השטח."
    static let copy = "העתקת המספר"
    static let newScale = "קנה מידה חדש"
    static let hide = "הסתרת כל המדידות"
    static let show = "הצגת כל המדידות"
    static let close = "סיום המדידה"
    static func name(of what: Measuring) -> String { what == .area ? "שטח" : "אורך" }
}
