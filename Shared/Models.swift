import Foundation
import SwiftUI

/// 一门课在某个星期几的一段连续节次
struct Course: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var teacher: String
    var location: String
    /// 1 = 周一 … 7 = 周日
    var weekday: Int
    var startPeriod: Int
    var endPeriod: Int
    /// 上课周次；空数组表示每周都上
    var weeks: [Int] = []
    var colorHex: String
    /// 临时调课加进来的（只在某一天出现）
    var adjusted: Bool? = nil

    func occurs(inWeek week: Int?) -> Bool {
        guard let week, !weeks.isEmpty else { return true }
        return weeks.contains(week)
    }
}

struct Exam: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var start: Date
    var end: Date
    var location: String
    var teacher: String = ""
    var kind: String = ""

    var timeText: String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return f.string(from: start) + "–" + f.string(from: end)
    }

    /// 距离考试还有几天（按日历日算，今天 = 0）
    var daysLeft: Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: start)).day ?? 0
    }
}

/// 一条日程
struct AgendaItem: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
    /// "2026-12-15"
    var date: String
    /// "14:00"；nil = 全天
    var start: String? = nil
    var end: String? = nil
    /// 活动 / 截止 / 提醒
    var kind: String = "活动"
    var location: String = ""
    var note: String = ""

    var isDeadline: Bool { kind == "截止" }
    var sortKey: String { start ?? "00:00" }
    var day: Date? { Adjustment(kind: .add, date: date, name: "").day }

    var timeText: String {
        if isDeadline { return start.map { "\($0) 截止" } ?? "当天截止" }
        guard let s = start else { return "全天" }
        if let e = end { return "\(s)–\(e)" }
        return s
    }

    /// 距今天几天（今天 = 0，过去为负）
    func daysFrom(_ now: Date) -> Int {
        guard let d = day else { return 0 }
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d)).day ?? 0
    }
}

struct Adjustment: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case cancel, add }
    var id: UUID = UUID()
    var kind: Kind
    /// "2026-12-09"
    var date: String
    var name: String
    /// cancel 时 0 表示当天这门课全停
    var startPeriod: Int = 0
    var endPeriod: Int = 0
    var location: String? = nil
    var teacher: String? = nil
    var note: String? = nil

    static func key(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    var day: Date? {
        let p = date.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }
}

struct PeriodTime: Codable, Hashable, Identifiable {
    var index: Int
    var start: String   // "08:30"
    var end: String     // "09:15"
    var id: Int { index }

    func minutes(_ s: String) -> Int {
        let p = s.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : 0
    }
    var startMinutes: Int { minutes(start) }
    var endMinutes: Int { minutes(end) }
}

struct Timetable: Codable {
    /// 第 1 周的周一；nil 表示不区分周次
    var semesterStart: Date?
    var totalWeeks: Int = 20
    var periods: [PeriodTime]
    var courses: [Course]
    /// 临时调课：某一天停某节课 / 加某节课（换教室、调到别的时间 = 停 + 加）
    var adjustments: [Adjustment]? = nil
    /// 日程（不属于课表的事：活动、会议、截止、提醒），显示在月历日程小组件里
    var agenda: [AgendaItem]? = nil
    func agenda(on day: Date) -> [AgendaItem] {
        let k = Adjustment.key(day)
        return (agenda ?? []).filter { $0.date == k }.sorted { $0.sortKey < $1.sortKey }
    }
    var upcomingAgenda: [AgendaItem] {
        let today = Adjustment.key(Date())
        return (agenda ?? []).filter { $0.date >= today }.sorted { ($0.date, $0.sortKey) < ($1.date, $1.sortKey) }
    }

    /// 课程色块用柔和彩色（nil / false = 黑白）
    var colorful: Bool? = nil
    /// 考试（旧版本保存的数据里没有这个字段，所以是可选的）
    var exams: [Exam]? = nil

    var examList: [Exam] { (exams ?? []).sorted { $0.start < $1.start } }

    /// 按具体时间安排的其他课 / 活动（比如周末的考研班），格式和考试一样
    var events: [Exam]? = nil
    var eventList: [Exam] { (events ?? []).sorted { $0.start < $1.start } }
    func events(on day: Date) -> [Exam] {
        eventList.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }
    }

    func exams(on day: Date) -> [Exam] {
        let cal = Calendar.current
        return examList.filter { cal.isDate($0.start, inSameDayAs: day) }
    }

    /// 考试时间覆盖了哪几节课（用来在课表格子里画出来）
    func periodSpan(of e: Exam) -> ClosedRange<Int>? {
        let s = e.start.minutesOfDay, t = e.end.minutesOfDay
        let hit = periods.filter { $0.startMinutes < t && $0.endMinutes > s && $0.endMinutes > 0 }.map(\.index)
        guard let lo = hit.min(), let hi = hit.max() else { return nil }
        return lo...hi
    }

    var nextExam: Exam? { examList.first { $0.end > Date() } }

    func weekNumber(for date: Date) -> Int? {
        guard let start = semesterStart else { return nil }
        let cal = Calendar.mondayFirst
        let s = cal.startOfDay(for: start)
        let d = cal.startOfDay(for: date)
        let days = cal.dateComponents([.day], from: s, to: d).day ?? 0
        let w = Int(floor(Double(days) / 7.0)) + 1
        return w
    }

    /// 某一天实际要上的课：常规课表 − 当天停的 + 当天加的
    func courses(on day: Date) -> [Course] {
        let key = Adjustment.key(day)
        let adj = (adjustments ?? []).filter { $0.date == key }
        let cancelled = adj.filter { $0.kind == .cancel }
        var list = courses(weekday: day.isoWeekday, week: weekNumber(for: day)).filter { c in
            !cancelled.contains { $0.name == c.name && ($0.startPeriod == 0 || $0.startPeriod == c.startPeriod) }
        }
        for a in adj where a.kind == .add {
            let base = courses.first { $0.name == a.name }
            list.append(Course(id: a.id, name: a.name,
                               teacher: a.teacher ?? base?.teacher ?? "",
                               location: a.location ?? base?.location ?? "",
                               weekday: day.isoWeekday, startPeriod: a.startPeriod,
                               endPeriod: max(a.endPeriod, a.startPeriod),
                               colorHex: base?.colorHex ?? Palette.colors[0], adjusted: true))
        }
        return list.sorted { $0.startPeriod < $1.startPeriod }
    }

    func courses(weekday: Int, week: Int?) -> [Course] {
        courses.filter { $0.weekday == weekday && $0.occurs(inWeek: week) }
            .sorted { $0.startPeriod < $1.startPeriod }
    }

    func period(_ i: Int) -> PeriodTime? { periods.first { $0.index == i } }
}

extension Calendar {
    static var mondayFirst: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        c.timeZone = .current
        return c
    }
}

extension Date {
    /// 1 = 周一 … 7 = 周日
    var isoWeekday: Int {
        let w = Calendar.current.component(.weekday, from: self) // 1 = 周日
        return w == 1 ? 7 : w - 1
    }
    var minutesOfDay: Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: self)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: 1)
    }
}

enum Palette {
    static let colors: [String] = [
        "3F9187", // 青绿
        "3460C8", // 蓝
        "3A72B8", // 天蓝
        "8A5BC8", // 紫
        "C8693A", // 橙
        "C24A6A", // 玫红
        "4F8F3A", // 绿
        "B08A2E", // 金
    ]
}
