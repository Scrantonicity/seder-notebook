import UIKit

/// Draws a page of a diary from its name alone, where `DiaryPage` says everything lies.
nonisolated enum DiaryRenderer {
    static func draw(_ diary: DiaryPage, page: Page, in ctx: CGContext, weight: CGFloat) {
        let pen = FormPen(page: page, ctx: ctx, weight: weight), size = page.size
        let dark = PaperTint.rgb(of: page.tint).map { PaperTint.lightness($0) < 0.45 } ?? page.paperColor.isDark
        /// Holidays, and days without lessons.
        let mark = dark ? UIColor(red: 1, green: 0.62, blue: 0.54, alpha: 1) : UIColor(red: 0.74, green: 0.27, blue: 0.22, alpha: 1)

        tabs(diary, size, pen)
        let head = diary.room(size), keys = diary.keys(size)
        let left = (keys.map(\.rect.maxX).max() ?? head.minX) + 12
        pen.text(diary.title, in: CGRect(x: left, y: head.minY, width: head.maxX - left, height: 36), size: 27, bold: true)
        let occasion = diary.kind == .day ? diary.day.occasion : nil
        pen.text(diary.hebrewTitle + (occasion.map { ", \($0.title)" } ?? ""), in: CGRect(x: left, y: head.minY + 36, width: head.maxX - left, height: 22), size: 15,
                 color: occasion == nil ? pen.quiet : mark)
        for key in keys {
            pen.frame(key.rect)
            pen.text(key.title, in: key.rect.insetBy(dx: 6, dy: 0), size: key.rect.width > 44 ? 15 : 22, side: .middle)
        }

        /// The number of a day: strong and coloured on a holiday.
        func number(_ day: Day, in rect: CGRect, size: CGFloat, side: FormPen.Side) {
            let holiday = day.occasion
            pen.text("\(day.parts.day)", in: rect, size: size, bold: holiday != nil, color: holiday != nil ? mark : day.weekday == 6 ? pen.quiet : pen.words, side: side)
        }

        let names = (0..<7).map { diary.diary.week(of: diary.day) + $0 }.map(\.weekday)
        switch diary.kind {
        case .year:
            for month in diary.small(size) {
                pen.text(Day.months[month.month.parts.month - 1], in: month.name, size: 18, bold: true)
                let cell = month.letters.width / 7
                for (i, name) in names.enumerated() {
                    pen.text(Day.weekdayLetters[name], in: CGRect(x: month.letters.maxX - CGFloat(i + 1) * cell, y: month.letters.minY, width: cell, height: month.letters.height),
                             size: 11, color: pen.quiet, side: .middle)
                }
                pen.line(CGPoint(x: month.letters.minX, y: month.letters.maxY), CGPoint(x: month.letters.maxX, y: month.letters.maxY))
                for (day, rect) in diary.grid(month.month, in: month.days) { number(day, in: rect, size: 14, side: .middle) }
            }
        case .month:
            let parts = diary.large(size), cell = parts.names.width / 7
            for (i, name) in names.enumerated() {
                pen.text(Day.weekdays[name], in: CGRect(x: parts.names.maxX - CGFloat(i + 1) * cell, y: parts.names.minY, width: cell, height: parts.names.height),
                         size: 14, color: pen.quiet, side: .middle)
            }
            for week in diary.weeks(size) {
                pen.text(week.title, in: week.rect.insetBy(dx: 4, dy: 0), size: 13, color: pen.quiet, side: .middle)
            }
            for (day, rect) in diary.grid(diary.day, in: parts.days) {
                if day.weekday == 6 || day.occasion?.off == true { pen.fill(rect, pen.wash) }
                pen.frame(rect, corner: 0)
                let top = CGRect(x: rect.minX + 6, y: rect.minY + 4, width: rect.width - 12, height: 22)
                number(day, in: top, size: 17, side: .start)
                pen.text(day.hebrew.day == 1 ? day.hebrewMonth : day.hebrewDay, in: top.divided(atDistance: 48, from: .minXEdge).slice, size: 11, color: pen.quiet, side: .end)
                if let occasion = day.occasion {
                    pen.text(occasion.title, in: CGRect(x: top.minX, y: top.maxY, width: top.width, height: 16), size: 11.5, color: mark)
                }
            }
            pen.draw(.row([(.share(1), .checks("החודש")), (.share(1), .box("הערות", .lines))]), in: parts.under)
        case .week:
            let parts = diary.rows(size)
            for (day, rect) in parts.days {
                let head = CGRect(x: rect.maxX - DiaryPage.rowHead, y: rect.minY, width: DiaryPage.rowHead, height: rect.height)
                if day.weekday == 6 || day.occasion?.off == true { pen.fill(head, pen.wash) }
                pen.line(CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), heavy: true)
                let words = head.insetBy(dx: 8, dy: 8)
                pen.text(Day.weekdays[day.weekday], in: CGRect(x: words.minX, y: words.minY, width: words.width, height: 22), size: 17, bold: true)
                pen.text(day.title, in: CGRect(x: words.minX, y: words.minY + 23, width: words.width, height: 19), size: 14)
                pen.text("\(day.hebrewDay) ב\(day.hebrewMonth)", in: CGRect(x: words.minX, y: words.minY + 42, width: words.width, height: 17), size: 12, color: pen.quiet)
                if let occasion = day.occasion {
                    pen.text(occasion.title, in: CGRect(x: words.minX, y: words.minY + 60, width: words.width, height: 17), size: 12, color: mark)
                }
                pen.fill(.lines, in: CGRect(x: rect.minX, y: rect.minY + 4, width: rect.width - DiaryPage.rowHead - 12, height: rect.height - 4))
            }
            pen.draw(.box("הערות לשבוע", .lines), in: parts.under)
        case .day:
            let parts = diary.hours(size)
            for (hour, rect) in parts.rows {
                pen.line(CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY))
                pen.text("\(hour):00", in: CGRect(x: rect.maxX - DiaryPage.hourWidth, y: rect.minY + 4, width: DiaryPage.hourWidth, height: 20), size: 14, color: pen.quiet)
            }
            if let last = parts.rows.last?.rect { pen.line(CGPoint(x: last.minX, y: last.maxY), CGPoint(x: last.maxX, y: last.maxY)) }
            pen.draw(.stack([(.share(1), .checks("משימות")), (.share(1), .box("הערות", .lines))]), in: parts.beside)
        }
    }

    /// The months stand down the edge, their names turned to read from the foot up.
    private static func tabs(_ diary: DiaryPage, _ size: CGSize, _ pen: FormPen) {
        let month = max(diary.day, diary.diary.start).parts
        for (i, tab) in diary.tabs(size).enumerated() {
            let here = switch i {
            case 0: false
            case 1: diary.kind == .year
            default: diary.kind != .year && diary.diary.month(i - 2).parts.month == month.month
            }
            if here { pen.fill(tab.rect, pen.wash) }
            pen.line(CGPoint(x: tab.rect.minX, y: tab.rect.maxY), CGPoint(x: tab.rect.maxX, y: tab.rect.maxY))
            pen.ctx.saveGState()
            pen.ctx.translateBy(x: tab.rect.midX, y: tab.rect.midY)
            pen.ctx.rotate(by: -.pi / 2)
            pen.text(tab.title, in: CGRect(x: -tab.rect.height / 2 + 3, y: -tab.rect.width / 2, width: tab.rect.height - 6, height: tab.rect.width), size: 14, bold: here,
                     color: here ? pen.words : pen.quiet, side: .middle)
            pen.ctx.restoreGState()
        }
        let x = diary.tabs(size)[0].rect.maxX
        pen.line(CGPoint(x: x, y: 0), CGPoint(x: x, y: size.height))
    }
}
