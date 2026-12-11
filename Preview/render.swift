import SwiftUI
import AppKit

// 在 macOS 上把周课表网格渲染成 PNG，用来检查小组件外观
@main
struct Render {
    @MainActor static func main() {
        var t = DefaultSchedule.timetable
        t.courses += [
            Course(name: "程序设计", teacher: "赵老师", location: "主校区 A101",
                   weekday: 2, startPeriod: 1, endPeriod: 2, colorHex: "C8693A"),
            Course(name: "线性代数", teacher: "陈老师", location: "主校区 A101",
                   weekday: 5, startPeriod: 5, endPeriod: 6, colorHex: "8A5BC8"),
            Course(name: "大学英语", teacher: "周老师", location: "主校区 A101",
                   weekday: 1, startPeriod: 9, endPeriod: 11, colorHex: "4F8F3A"),
        ]
        let cal = Calendar.current
        // 周三 10:40：第 3-4 节高等数学正在上，周一周二的课已经上完
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10, minute: 40))!
        let ex = cal.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 14, minute: 0))!
        t.exams = [Exam(name: "程序设计", start: ex, end: ex.addingTimeInterval(7200),
                        location: "主校区 A101")]
        t.adjustments = [
            Adjustment(kind: .cancel, date: "2026-12-10", name: "体育", startPeriod: 7),
            Adjustment(kind: .add, date: "2026-12-10", name: "体育", startPeriod: 9, endPeriod: 10, location: "主校区 C302"),
        ]
        let s1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 9, minute: 0))!
        let s2 = cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 13, minute: 30))!
        let o1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10, minute: 30))!
        let o2 = cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 10, minute: 0))!
        t.events = [
            Exam(name: "班会", start: o1, end: o1.addingTimeInterval(3600), location: "C302"),
            Exam(name: "社团面试", start: o2, end: o2.addingTimeInterval(5400), location: "图书馆"),
            Exam(name: "读书会 2/5", start: s1, end: s1.addingTimeInterval(3 * 3600), location: "图书馆"),
            Exam(name: "读书会 3/5", start: s2, end: s2.addingTimeInterval(3 * 3600), location: "图书馆"),
        ]
        t.semesterStart = cal.date(from: DateComponents(year: 2026, month: 9, day: 7))

        func save(_ v: some View, _ w: CGFloat, _ h: CGFloat, _ name: String, _ scheme: ColorScheme = .dark) {
            let card = v.frame(width: w, height: h)
                .background(CardBackground())
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(20).background(scheme == .dark ? Color.black : Color(white: 0.85))
                .environment(\.colorScheme, scheme)
            let r = ImageRenderer(content: card); r.scale = 3
            if let img = r.nsImage, let tiff = img.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "preview-\(name).png"))
                print("wrote \(name)")
            }
        }
        save(WeekGridView(timetable: t, date: now, periodRange: 1...4, now: now), 364, 382, "large-morning")
        save(WeekGridView(timetable: t, date: now, periodRange: 5...8, now: now), 364, 382, "large-afternoon")
        save(WeekGridView(timetable: t, date: now, periodRange: 1...11, now: now), 364, 382, "large-allday")
        save(WeekGridView(timetable: t, date: now, periodRange: 1...11, now: now), 364, 600, "xl-portrait")
        save(WeekGridView(timetable: t, date: now, periodRange: 1...11, now: now), 364, 600, "xl-light", .light)
        save(WeekGridView(timetable: t, date: now, periodRange: 1...4, now: now), 364, 382, "large-light", .light)
        t.agenda = [
            AgendaItem(title: "示例：社团招新面试", date: "2026-12-15", start: "18:30", end: "20:00", location: "学生活动中心"),
            AgendaItem(title: "示例：大作业提交", date: "2026-12-15", start: "23:59", kind: "截止"),
            AgendaItem(title: "示例：班会", date: "2026-12-17", start: "12:30", end: "13:10", location: "C302"),
            AgendaItem(title: "示例：交报名表", date: "2026-12-22", kind: "截止"),
            AgendaItem(title: "示例：体检", date: "2026-12-12", start: "09:00", location: "校医院"),
        ]
        let today = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 10))!
        save(AgendaWidgetView(timetable: t, now: today, selectedKey: "2026-12-15").padding(16), 364, 600, "agenda-xl")
        save(AgendaWidgetView(timetable: t, now: today, selectedKey: "2026-12-15").padding(16), 364, 600, "agenda-xl-light", .light)
        save(AgendaWidgetView(timetable: t, now: today).padding(16), 364, 382, "agenda-large")
        var c = t; c.colorful = true
        save(WeekGridView(timetable: c, date: now, periodRange: 1...11, now: now), 364, 600, "xl-colorful")
    }
}
