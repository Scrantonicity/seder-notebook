/// The words of the ruler and of measuring, in one place, so a test reads the same ones.
enum RulerWords {
    static func degrees(_ count: Int) -> String { count == 1 ? "מעלה אחת" : "\(count) מעלות" }
    static let choices = "אפשרויות הסרגל"
    static let units = "יחידות"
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
    static let angleHint = "הקשה על המצפן מציגה את הזווית המשלימה. הקשה כפולה מתחילה מכאן. לחיצה ארוכה מסיימת."
    static let complement = "הזווית המשלימה"
    static let fromHere = "מדידה מכאן"
    static let stamp = "ציור קו לאורך הסרגל"
    static let close = "סגירת הסרגל"
    static let done = "אישור"
    static let cancel = "ביטול"
}
