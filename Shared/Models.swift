import Foundation
import SwiftUI

let weekdayNames = ["", "周一", "周二", "周三", "周四", "周五", "周六", "周日"]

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
    /// 学分、考核方式（考试 / 考查）、课程性质、学时组成（教务同步时带过来）
    var credit: String? = nil
    var assess: String? = nil
    var nature: String? = nil
    var hours: String? = nil
    /// "教务" / "手动"；旧数据没有
    var source: String? = nil
    /// 教务里这条课的原始标识，重新同步时用来认出「你改过的是哪一条」
    var originKey: String? = nil
    var edited: Bool? = nil

    /// 教务的地点带校区，显示时去掉：「主校区 A101」→「A101」；自己填的原样显示
    var room: String {
        if source == "手动" { return location }
        let parts = location.split(separator: " ")
        return parts.count > 1 ? parts.dropFirst().joined(separator: " ") : location
    }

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
    /// 座位号、考试方式（笔试 / 机考…）
    var seat: String? = nil
    var mode: String? = nil
    /// "教务" / nil = 手动或 AI 加的
    var source: String? = nil

    /// 教务的考试地点带校区，显示时去掉；自己填的原样显示
    var room: String {
        guard source == "教务" || kind.contains("考试") else { return location }
        return location.split(separator: " ").last.map(String.init) ?? location
    }
    /// 跨过零点的按当天 24:00 算
    var endMinutesOfDay: Int { Calendar.current.isDate(start, inSameDayAs: end) ? end.minutesOfDay : 1440 }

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
    var day: Date? { Adjustment.date(date) }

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
    static func date(_ s: String) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, p[0] > 2000, (1...12).contains(p[1]), (1...31).contains(p[2]) else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }
    var day: Date? { Self.date(date) }
}

struct PeriodTime: Codable, Hashable, Identifiable {
    var index: Int
    var start: String   // "08:30"
    var end: String     // "09:15"
    var id: Int { index }

    static func minutes(_ s: String) -> Int {
        let p = s.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : 0
    }
    var startMinutes: Int { Self.minutes(start) }
    var endMinutes: Int { Self.minutes(end) }
}

/// 没有固定时间的实践课（课程设计、生产实习…）
struct Practice: Codable, Identifiable, Hashable {
    var name: String
    var teacher: String = ""
    var weeks: [Int] = []
    var credit: String = ""
    var id: String { name }
}

/// 一个学期。课表里可以同时存好几个学期，按日期自动切换
struct Term: Codable, Identifiable, Hashable {
    /// "2026-3"（学年-学期代码，3 = 第 1 学期，12 = 第 2 学期）；手动建的是 "local…"
    var id: String
    var name: String
    /// 第 1 周的周一；nil = 不区分周次
    var start: Date? = nil
    var totalWeeks: Int = 20
    /// 学校的一周是不是从周日开始（周日算下一周的第一天）
    var sundayFirst: Bool? = nil
    var courses: [Course] = []
    var practices: [Practice]? = nil

    /// 第 1 周的第一天
    var anchor: Date? {
        start.map { Calendar.mondayFirst.date(byAdding: .day, value: sundayFirst == true ? -1 : 0, to: Calendar.mondayFirst.startOfDay(for: $0))! }
    }
    /// 不管有没有超出学期，算出是第几周
    func rawWeek(for date: Date) -> Int? {
        guard let a = anchor else { return nil }
        let cal = Calendar.mondayFirst
        let days = cal.dateComponents([.day], from: a, to: cal.startOfDay(for: date)).day ?? 0
        return Int(floor(Double(days) / 7.0)) + 1
    }
    func contains(_ date: Date) -> Bool {
        guard let w = rawWeek(for: date) else { return true }
        return w >= 1 && w <= totalWeeks
    }

    static func name(xnm: String, xqm: String) -> String {
        let y = Int(xnm) ?? 0
        return "\(y)-\(y + 1) 第\(xqm == "12" ? "2" : (xqm == "16" ? "3" : "1"))学期"
    }
}

/// 某一天放假，或者按另一天的课表上课
struct DayRule: Codable, Hashable, Identifiable {
    var date: String
    var name: String
    /// nil = 放假；"2027-05-04" = 这天按 5 月 4 日的课上
    var follow: String? = nil
    var id: String { date }
}

struct Grade: Codable, Hashable, Identifiable {
    var name: String
    var term: String
    var credit: Double
    var score: String
    var point: Double?
    var nature: String = ""
    /// 正常考试 / 补考 / 重修
    var examKind: String = ""
    var id: String { term + "|" + name + "|" + examKind }

    /// 按学分加权的平均绩点
    static func gpa(_ list: [Grade]) -> Double? {
        let ok = list.filter { $0.credit > 0 && $0.point != nil }
        let c = ok.reduce(0) { $0 + $1.credit }
        return c > 0 ? ok.reduce(0) { $0 + $1.credit * ($1.point ?? 0) } / c : nil
    }
}

struct Notice: Codable, Hashable, Identifiable {
    var time: String
    var text: String
    /// 去掉通知里每条都一样的套话
    var shortText: String {
        text.replacingOccurrences(of: "调课或换教室或换教师提醒:", with: "").replacingOccurrences(of: "，请各位同学相互告知！", with: "")
    }
    var id: String { time + text }
}

/// 教务「学业情况」页的汇总
struct StudyProgress: Codable, Hashable {
    var gpa: String = ""
    var total: String = ""
    var passed: String = ""
    var failed: String = ""
    var left: String = ""
    var taking: String = ""
}

/// 一天里的一件事：课、考试、按时间的安排、日程，统一排序显示
struct DayItem: Identifiable, Hashable {
    enum Kind: Hashable { case course, exam, event, agenda, deadline }
    var id: String
    var kind: Kind
    var title: String
    var location: String
    /// 当天的第几分钟；全天 = 0
    var start: Int
    var end: Int
    var allDay = false
    /// 课程：第几节
    var periods: String = ""
    /// 座位号、日程类型等补充
    var tag: String = ""
    var adjusted = false

    var timeText: String {
        func f(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }
        if allDay { return kind == .deadline ? "当天截止" : "全天" }
        if kind == .deadline { return f(start) + " 截止" }
        return end > start ? f(start) + "–" + f(end) : f(start)
    }
}

struct Timetable: Codable {
    var terms: [Term]
    var periods: [PeriodTime]
    /// 临时调课：某一天停某节课 / 加某节课（换教室、调到别的时间 = 停 + 加），按先后顺序生效
    var adjustments: [Adjustment]? = nil
    /// 日程（不属于课表的事：活动、会议、截止、提醒），显示在月历日程小组件里
    var agenda: [AgendaItem]? = nil
    /// 课程色块用柔和彩色（nil / false = 黑白）
    var colorful: Bool? = nil
    var exams: [Exam]? = nil
    /// 按具体时间安排的其他课 / 活动（比如周末的考研班），格式和考试一样，画在课表上
    var events: [Exam]? = nil
    /// 放假 / 调休
    var dayRules: [DayRule]? = nil
    // 教务同步来的
    var grades: [Grade]? = nil
    var notices: [Notice]? = nil
    var progress: StudyProgress? = nil
    var lastSync: Date? = nil

    init(terms: [Term], periods: [PeriodTime]) { self.terms = terms; self.periods = periods }

    // MARK: 编解码（兼容只存一个学期的旧版本）

    enum CodingKeys: String, CodingKey {
        case terms, periods, adjustments, agenda, colorful, exams, events, dayRules, grades, notices, progress, lastSync
        case semesterStart, totalWeeks, courses // 旧版本
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        periods = try c.decode([PeriodTime].self, forKey: .periods)
        if let t = try c.decodeIfPresent([Term].self, forKey: .terms) {
            terms = t
        } else {
            let courses = try c.decodeIfPresent([Course].self, forKey: .courses) ?? []
            terms = [Term(id: "local", name: "本学期",
                          start: try c.decodeIfPresent(Date.self, forKey: .semesterStart),
                          totalWeeks: try c.decodeIfPresent(Int.self, forKey: .totalWeeks) ?? 20,
                          courses: courses)]
        }
        adjustments = try c.decodeIfPresent([Adjustment].self, forKey: .adjustments)
        agenda = try c.decodeIfPresent([AgendaItem].self, forKey: .agenda)
        colorful = try c.decodeIfPresent(Bool.self, forKey: .colorful)
        exams = try c.decodeIfPresent([Exam].self, forKey: .exams)
        events = try c.decodeIfPresent([Exam].self, forKey: .events)
        dayRules = try c.decodeIfPresent([DayRule].self, forKey: .dayRules)
        grades = try c.decodeIfPresent([Grade].self, forKey: .grades)
        notices = try c.decodeIfPresent([Notice].self, forKey: .notices)
        progress = try c.decodeIfPresent(StudyProgress.self, forKey: .progress)
        lastSync = try c.decodeIfPresent(Date.self, forKey: .lastSync)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(terms, forKey: .terms)
        try c.encode(periods, forKey: .periods)
        try c.encodeIfPresent(adjustments, forKey: .adjustments)
        try c.encodeIfPresent(agenda, forKey: .agenda)
        try c.encodeIfPresent(colorful, forKey: .colorful)
        try c.encodeIfPresent(exams, forKey: .exams)
        try c.encodeIfPresent(events, forKey: .events)
        try c.encodeIfPresent(dayRules, forKey: .dayRules)
        try c.encodeIfPresent(grades, forKey: .grades)
        try c.encodeIfPresent(notices, forKey: .notices)
        try c.encodeIfPresent(progress, forKey: .progress)
        try c.encodeIfPresent(lastSync, forKey: .lastSync)
    }

    // MARK: 学期

    /// 这一天属于哪个学期（假期里返回 nil）
    func term(on day: Date) -> Term? {
        let d = Calendar.mondayFirst.startOfDay(for: day)
        let dated = terms.filter { $0.start != nil }.sorted { $0.start! < $1.start! }
        if let t = dated.last(where: { $0.anchor! <= d }), t.contains(d) { return t }
        return terms.first { $0.start == nil }
    }

    /// 编辑、加课时默认落在哪个学期：当天所在的 → 下一个要开始的 → 最近的
    func activeTermIndex(on day: Date) -> Int? {
        if let t = term(on: day) { return terms.firstIndex { $0.id == t.id } }
        let up = terms.indices.filter { (terms[$0].start ?? .distantPast) > day }
        return up.min { terms[$0].start! < terms[$1].start! }
            ?? terms.indices.max { (terms[$0].start ?? .distantPast) < (terms[$1].start ?? .distantPast) }
    }

    /// 第几周；不分周次或在假期里返回 nil
    func weekNumber(for date: Date) -> Int? { term(on: date)?.rawWeek(for: date) }

    /// 所有学期的课（只在按名字找信息时用）
    var allCourses: [Course] { terms.flatMap(\.courses) }

    // MARK: 某一天

    func rule(on day: Date) -> DayRule? {
        let k = Adjustment.key(day)
        return (dayRules ?? []).first { $0.date == k }
    }

    /// 不算临时调课、放假的常规课表
    func regularCourses(on day: Date) -> [Course] {
        guard let t = term(on: day) else { return [] }
        let week = t.rawWeek(for: day)
        return t.courses.filter { $0.weekday == day.isoWeekday && $0.occurs(inWeek: week) }
    }

    /// 某一天实际要上的课：常规课表 → 放假 / 调休 → 按先后顺序套用临时调课
    func courses(on day: Date) -> [Course] {
        var list: [Course]
        if let r = rule(on: day) {
            if let f = r.follow, let fd = Adjustment.date(f) {
                list = regularCourses(on: fd).map { var c = $0; c.weekday = day.isoWeekday; return c }
            } else { list = [] }
        } else {
            list = regularCourses(on: day)
        }
        let key = Adjustment.key(day)
        for a in adjustments ?? [] where a.date == key {
            switch a.kind {
            case .cancel:
                list.removeAll { $0.name == a.name && (a.startPeriod == 0 || a.startPeriod == $0.startPeriod) }
            case .add:
                // 教务里可能已经改好了同一节课，避免重复
                list.removeAll { $0.name == a.name && $0.startPeriod == a.startPeriod }
                let base = term(on: day)?.courses.first { $0.name == a.name } ?? allCourses.first { $0.name == a.name }
                var c = base ?? Course(name: a.name, teacher: "", location: "", weekday: 1, startPeriod: 1, endPeriod: 1,
                                       colorHex: Palette.colors[0])
                c.id = a.id
                c.teacher = a.teacher ?? base?.teacher ?? ""
                c.location = a.location ?? base?.location ?? ""
                c.weekday = day.isoWeekday
                c.startPeriod = a.startPeriod
                c.endPeriod = max(a.endPeriod, a.startPeriod)
                c.adjusted = true
                list.append(c)
            }
        }
        return list.sorted { $0.startPeriod < $1.startPeriod }
    }

    func agenda(on day: Date) -> [AgendaItem] {
        let k = Adjustment.key(day)
        return (agenda ?? []).filter { $0.date == k }.sorted { $0.sortKey < $1.sortKey }
    }
    var upcomingAgenda: [AgendaItem] {
        let today = Adjustment.key(Date())
        return (agenda ?? []).filter { $0.date >= today }.sorted { ($0.date, $0.sortKey) < ($1.date, $1.sortKey) }
    }
    var examList: [Exam] { (exams ?? []).sorted { $0.start < $1.start } }
    var eventList: [Exam] { (events ?? []).sorted { $0.start < $1.start } }
    func events(on day: Date) -> [Exam] {
        eventList.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }
    }
    func exams(on day: Date) -> [Exam] {
        examList.filter { Calendar.current.isDate($0.start, inSameDayAs: day) }
    }

    /// 一天里所有的事，按时间排好。schedule = 课、考试、安排；agenda = 日程
    func dayItems(on day: Date, schedule: Bool = true, agenda includeAgenda: Bool = true, courses includeCourses: Bool = true) -> [DayItem] {
        var out: [DayItem] = []
        if schedule {
            if includeCourses {
                for c in courses(on: day) {
                    let s = period(c.startPeriod)?.startMinutes ?? 0, e = period(c.endPeriod)?.endMinutes ?? 0
                    out.append(DayItem(id: "c-\(c.id)", kind: .course, title: c.name, location: c.room, start: s, end: max(e, s),
                                       allDay: e == 0,
                                       periods: c.startPeriod == c.endPeriod ? "第\(c.startPeriod)节" : "第\(c.startPeriod)–\(c.endPeriod)节",
                                       adjusted: c.adjusted == true))
                }
            }
            for (list, kind) in [(exams(on: day), DayItem.Kind.exam), (events(on: day), .event)] {
                for e in list {
                    out.append(DayItem(id: (kind == .exam ? "x-" : "e-") + e.id.uuidString, kind: kind, title: e.name, location: e.room,
                                       start: e.start.minutesOfDay, end: e.endMinutesOfDay,
                                       tag: kind == .exam ? (e.seat.map { "座位 " + $0 } ?? "") : ""))
                }
            }
        }
        if includeAgenda {
            for a in agenda(on: day) {
                let s = a.start.map(PeriodTime.minutes) ?? 0
                out.append(DayItem(id: "a-\(a.id)", kind: a.isDeadline ? .deadline : .agenda, title: a.title, location: a.location,
                                   start: s, end: max(a.end.map(PeriodTime.minutes) ?? s, s), allDay: a.start == nil,
                                   tag: a.isDeadline || a.kind == "活动" ? "" : a.kind))
            }
        }
        return out.sorted { ($0.start, $0.end, $0.title) < ($1.start, $1.end, $1.title) }
    }

    var nextExam: Exam? { examList.first { $0.end > Date() } }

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
