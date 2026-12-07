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
    /// 课程色块用柔和彩色（nil / false = 黑白）
    var colorful: Bool? = nil
    /// 考试（旧版本保存的数据里没有这个字段，所以是可选的）
    var exams: [Exam]? = nil

    var examList: [Exam] { (exams ?? []).sorted { $0.start < $1.start } }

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
