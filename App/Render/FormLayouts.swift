import CoreGraphics

private nonisolated let workDays = ["ראשון", "שני", "שלישי", "רביעי", "חמישי", "שישי"]
private nonisolated let allDays = workDays + ["שבת"]

nonisolated extension PaperForm {
    /// What the form is made of. The rulings have none.
    var layout: FormBlock {
        let head = FormBlock.Room.points(44), low = FormBlock.Room.points(34)
        switch self {
        // MARK: Study
        case .timetable:
            return .stack([(head, .head(title, ["סמסטר", "שנה"])),
                           (.share(1), .table([("שעה", 0.8)] + workDays.map { ($0, 1) }, rows: (8...20).map { "\($0):00" })),
                           (.points(120), .box("הערות", .lines))])
        case .lecture:
            return .stack([(head, .head(title, ["קורס", "תאריך"])), (low, .fields(["נושא", "מרצה", "מספר הרצאה"])),
                           (.share(5), .row([(.share(1), .box("מושגים ושאלות", .lines)), (.share(2.4), .box("מהלך ההרצאה", .lines))])),
                           (.share(1.4), .row([(.share(1), .box("במשפט אחד", .lines)), (.share(1), .checks("להמשך"))]))])
        case .reading:
            return .stack([(head, .head(title, ["קורס", "תאריך"])), (low, .fields(["שם המאמר"])), (low, .fields(["מחברים", "שנה", "עמודים"])),
                           (.share(1), .box("השאלה שהמאמר עונה עליה", .lines)), (.share(1), .box("השיטה", .lines)),
                           (.share(1.6), .box("הטענה והממצאים", .lines)),
                           (.share(1.4), .row([(.share(1), .box("ציטוטים, עם מספר עמוד", .lines)), (.share(1), .box("מה חסר או לא משכנע", .lines))]))])
        case .exam:
            return .stack([(head, .head(title, ["קורס", "תאריך הבחינה"])), (low, .fields(["שעה ומקום", "חומר עזר מותר", "משקל בציון"])),
                           (.share(3), .table([("נושא", 2.4), ("ללמוד עד", 1), ("ביטחון, 1 עד 5", 1), ("תרגלתי", 0.8), ("חזרה", 0.8)], rows: FormBlock.empty(10))),
                           (.share(1.6), .row([(.share(1), .checks("בחינות קודמות")), (.share(1), .box("שאלות לשעת קבלה", .lines))]))])
        case .assignments:
            return .stack([(head, .head(title, ["סמסטר"])),
                           (.share(1), .table([("קורס", 1.3), ("מטלה", 2.4), ("להגיש עד", 1), ("משקל", 0.7), ("הוגש", 0.6), ("ציון", 0.6)], rows: FormBlock.empty(20)))])
        case .mindMap: return .stack([(head, .head(title, ["קורס", "תאריך"])), (.share(1), .branches)])
        case .semester:
            return .stack([(head, .head(title, ["סמסטר", "שנה"])),
                           (.share(3), .table([("שבוע", 0.6), ("תאריך", 0.9), ("מה נלמד", 2.4), ("להגשה", 1.6), ("אירועים", 1.4)], rows: (1...14).map(String.init))),
                           (.share(1), .row([(.share(1), .box("קורסים ונקודות", .lines)), (.share(1), .box("תאריכי בחינות", .lines))]))])
        case .studyWeek:
            return .stack([(head, .head(title, ["שבוע של"])), (.points(150), .checks("הכי חשוב השבוע")),
                           (.share(1), .table([("יום", 0.8), ("בוקר", 1.5), ("צהריים", 1.5), ("ערב", 1.5), ("שעות", 0.6)], rows: allDays)),
                           (.points(110), .box("מה עבד ומה לשנות", .lines))])
        case .studySession:
            return .stack([(head, .head(title, ["קורס", "תאריך"])), (low, .fields(["מתחילים ב", "מסיימים ב", "איפה"])),
                           (.share(1), .checks("מה אספיק במפגש הזה")),
                           (.share(1.6), .table([("סבב", 0.6), ("על מה עבדתי", 3), ("דקות", 0.7), ("ריכוז, 1 עד 5", 1)], rows: (1...6).map(String.init))),
                           (.share(1.2), .row([(.share(1), .box("לא הבנתי עדיין", .lines)), (.share(1), .box("הצעד הבא", .lines))]))])
        case .course:
            return .stack([(head, .head(title, ["קורס"])), (low, .fields(["מרצה", "מתרגל", "נקודות"])), (low, .fields(["שעות", "כיתה", "שעת קבלה"])),
                           (.share(1.2), .row([(.share(1), .table([("רכיב בציון", 2), ("משקל", 1), ("ציון", 1)], rows: FormBlock.empty(6))), (.share(1), .box("דרישות ונוכחות", .lines))])),
                           (.share(1.6), .box("נושאי הקורס", .lines)), (.share(1), .row([(.share(1), .box("ספרים ומאמרים", .lines)), (.share(1), .box("אנשי קשר", .lines))]))])
        case .teamwork:
            return .stack([(head, .head(title, ["קורס", "הגשה"])), (.share(0.9), .table([("שם", 1.6), ("טלפון או מייל", 2), ("אחריות", 2)], rows: FormBlock.empty(5))),
                           (.share(1.8), .table([("משימה", 3), ("מי", 1), ("עד", 1), ("בוצע", 0.6)], rows: FormBlock.empty(10))),
                           (.share(1), .row([(.share(1), .box("החלטות", .lines)), (.share(1), .box("המפגש הבא", .lines))]))])
        case .mathSheet:
            return .stack([(head, .head(title, ["קורס", "תאריך"])), (.share(1), .row([(.share(2.4), .box("פתרון", .grid)), (.share(1), .box("נוסחאות ורמזים", .lines))])),
                           (.share(1), .row([(.share(2.4), .box("פתרון", .grid)), (.share(1), .box("איפה נתקעתי", .lines))]))])
        case .labSheet:
            return .stack([(head, .head(title, ["קורס", "תאריך"])), (low, .fields(["שם הניסוי", "שותפים"])), (.share(0.9), .row([(.share(1), .box("מטרה והשערה", .lines)), (.share(1), .box("חומרים וציוד", .lines))])),
                           (.share(1), .box("מהלך הניסוי", .lines)),
                           (.share(1.4), .row([(.share(1), .table([("מדידה", 1.4), ("1", 1), ("2", 1), ("3", 1), ("ממוצע", 1)], rows: FormBlock.empty(8))), (.share(1), .box("גרף", .grid))])),
                           (.share(0.9), .box("מסקנות", .lines))])
        case .words:
            return .stack([(head, .head(title, ["קורס", "נושא"])), (.share(1), .table([("מונח", 1.2), ("הגדרה", 3), ("דוגמה", 2)], rows: FormBlock.empty(16)))])
        case .essay:
            return .stack([(head, .head(title, ["קורס", "להגיש עד"])), (.points(110), .box("השאלה והטענה שלי", .lines)),
                           (.share(3), .table([("חלק", 1), ("מה כתוב בו", 3), ("מקורות", 1.6), ("מילים", 0.6)], rows: ["פתיחה", "טענה 1", "טענה 2", "טענה 3", "טענה נגדית", "סיכום"])),
                           (.share(1), .row([(.share(1), .checks("לפני ההגשה")), (.share(1), .box("מקורות לחפש", .lines))]))])
        // MARK: Planning
        case .day:
            return .stack([(head, .head(title, ["תאריך"])),
                           (.share(1), .row([(.share(1.3), .table([("שעה", 0.5), ("", 2)], rows: (7...22).map { "\($0):00" })),
                                             (.share(1), .stack([(.share(1), .box("שלושת הדברים החשובים", .lines)), (.share(2), .checks("משימות")), (.share(1.2), .box("הערות", .dots))]))]))])
        case .week:
            return .stack([(head, .head(title, ["שבוע של"])),
                           (.share(1), .row([(.share(1), .box("ראשון", .lines)), (.share(1), .box("שני", .lines))])),
                           (.share(1), .row([(.share(1), .box("שלישי", .lines)), (.share(1), .box("רביעי", .lines))])),
                           (.share(1), .row([(.share(1), .box("חמישי", .lines)), (.share(1), .box("שישי", .lines))])),
                           (.share(1), .row([(.share(1), .box("שבת", .lines)), (.share(1), .checks("לא לשכוח"))]))])
        case .month:
            return .stack([(head, .head(title, ["חודש", "שנה"])), (.share(4), .table(allDays.map { ($0, 1) }, rows: FormBlock.empty(6))),
                           (.share(1), .row([(.share(1), .checks("החודש")), (.share(1), .box("הערות", .lines))]))])
        case .route:
            return .stack([(head, .head(title, ["תאריך"])),
                           (.share(3), .table([("שעה", 0.7), ("לאן", 2), ("איך מגיעים", 1.4), ("כמה זמן", 0.8), ("מה לקחת", 1.4)], rows: FormBlock.empty(10))),
                           (.share(1), .row([(.share(1), .checks("סידורים בדרך")), (.share(1), .box("כתובות וטלפונים", .lines))]))])
        case .trip:
            return .stack([(head, .head(title, ["לאן", "מתי"])), (low, .fields(["טיסה או רכבת", "לינה", "תקציב"])),
                           (.share(2), .table([("יום", 0.6), ("בוקר", 1.6), ("צהריים", 1.6), ("ערב", 1.6)], rows: (1...7).map(String.init))),
                           (.share(1.3), .row([(.share(1), .checks("לארוז")), (.share(1), .checks("לסדר לפני")), (.share(1), .box("מסמכים ומספרים", .lines))]))])
        case .goals:
            return .stack([(head, .head(title, ["תקופה"])), (.share(2), .table([("היעד", 2), ("למה", 2), ("הצעד הראשון", 2), ("עד", 0.8)], rows: FormBlock.empty(6))),
                           (.share(1.2), .row([(.share(1), .box("מה עלול להפריע", .lines)), (.share(1), .box("מי יכול לעזור", .lines))])), (.share(1), .box("איך אדע שהצלחתי", .lines))])
        case .meals:
            return .stack([(head, .head(title, ["שבוע של"])), (.share(2.4), .table([("יום", 0.8), ("בוקר", 1.4), ("צהריים", 1.4), ("ערב", 1.4), ("ביניים", 1)], rows: allDays)),
                           (.share(1.3), .row([(.share(1), .checks("קניות")), (.share(1), .checks("יש כבר בבית"))]))])
        case .budget:
            return .stack([(head, .head(title, ["חודש"])), (.share(0.8), .table([("הכנסה", 2.4), ("תוכנן", 1), ("בפועל", 1)], rows: FormBlock.empty(4))),
                           (.share(2.6), .table([("הוצאה", 2.4), ("תוכנן", 1), ("בפועל", 1), ("הפרש", 1)],
                                                rows: ["שכר דירה", "חשבונות", "אוכל", "תחבורה", "לימודים", "בילויים", "בריאות", "", "", "", "", "סך הכול"])),
                           (.share(0.8), .row([(.share(1), .box("לחסוך", .lines)), (.share(1), .box("הערות", .lines))]))])
        case .story4: return .stack([(head, .head(title, ["פרויקט", "עמוד"])), (.share(1), .story(across: 2, down: 2))])
        case .story6: return .stack([(head, .head(title, ["פרויקט", "עמוד"])), (.share(1), .story(across: 2, down: 3))])
        case .recipe:
            return .stack([(head, .head(title, ["שם המנה"])), (low, .fields(["מנות", "הכנה", "בישול", "חום"])),
                           (.share(3), .row([(.share(1), .checks("מצרכים")), (.share(1.7), .box("אופן ההכנה", .lines))])), (.share(1), .box("לפעם הבאה", .lines))])
        // MARK: Personal
        case .todo:
            return .stack([(head, .head(title, ["תאריך"])), (.share(1), .checks("דחוף")), (.share(3), .row([(.share(1), .checks("היום")), (.share(1), .checks("השבוע"))])), (.share(0.8), .box("הערות", .lines))])
        case .habits:
            return .stack([(head, .head(title, ["חודש"])), (.share(3), .table([("הרגל", 6)] + (1...31).map { ("\($0)", 1) }, rows: FormBlock.empty(14))),
                           (.share(1), .row([(.share(1), .box("מה עזר לי", .lines)), (.share(1), .box("לחודש הבא", .lines))]))])
        case .journal:
            return .stack([(head, .head(title, ["תאריך"])), (.share(3), .box("", .lines)), (.share(1), .row([(.share(1), .box("רגע טוב מהיום", .lines)), (.share(1), .box("מחר", .lines))]))])
        case .myGoals:
            return .stack([(head, .head(title, ["שנה"])), (.share(1), .row([(.share(1), .box("לימודים", .lines)), (.share(1), .box("עבודה", .lines))])),
                           (.share(1), .row([(.share(1), .box("בריאות", .lines)), (.share(1), .box("אנשים קרובים", .lines))])), (.share(1), .row([(.share(1), .box("כסף", .lines)), (.share(1), .box("משהו חדש", .lines))])),
                           (.share(0.8), .checks("הצעדים הקרובים"))])
        case .gratitude:
            return .stack([(head, .head(title, ["שבוע של"]))] + allDays.map { (.share(1), .box($0, .lines)) })
        case .selfCare:
            return .stack([(head, .head(title, ["שבוע של"])), (.share(1.6), .table([("", 1.6)] + allDays.map { ($0, 1) }, rows: ["שינה טובה", "תנועה", "אוכל מסודר", "אוויר בחוץ", "בלי מסך", "עם חברים"])),
                           (.share(1), .row([(.share(1), .box("מה עושה לי טוב", .lines)), (.share(1), .box("מה מעייף אותי", .lines))])), (.share(1), .checks("השבוע, בשבילי"))])
        case .sleep:
            return .stack([(head, .head(title, ["חודש"])), (.share(4), .table([("תאריך", 1), ("נרדמתי", 1), ("התעוררתי", 1), ("שעות", 0.8), ("איכות, 1 עד 5", 1.2), ("הערות", 2.4)], rows: FormBlock.empty(24)))])
        case .wellness:
            return .stack([(head, .head(title, ["שבוע של"])), (.share(1.4), .table([("1 עד 5", 1.4)] + allDays.map { ($0, 1) }, rows: ["מצב רוח", "אנרגיה", "עומס", "ריכוז", "שינה"])),
                           (.share(1), .row([(.share(1), .box("מה היה טוב", .lines)), (.share(1), .box("מה היה קשה", .lines))])), (.share(1), .row([(.share(1), .box("מה למדתי על עצמי", .lines)), (.share(1), .checks("לשבוע הבא"))]))])
        default: return .space
        }
    }
}
