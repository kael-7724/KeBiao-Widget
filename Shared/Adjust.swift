import Foundation

/// 「调课码」：在 Claude 里说要怎么调课，Claude 生成一段码 / 链接，
/// 点链接（kebiao://apply?c=…）或复制后在 App 里「粘贴调课码」就能应用。
///
/// 格式：`KEBIAO1:` + base64url(JSON)，也接受直接粘贴 JSON。
/// JSON：{"v":1,"ops":[ {...}, ... ]}
///
/// 支持的 op：
/// - cancel   临时停课  {date, name, start?}            start 省略 = 当天这门课全停
/// - add      临时加课  {date, name, start, end, location?, teacher?}
/// - move     临时调课  {date, name, start?, toDate?, toStart, toEnd, location?}
/// - room     临时换教室 {date, name, start?, location}
/// - edit     永久修改  {name, weekday?, start?, set:{weekday?, start?, end?, location?, teacher?, weeks?, name?}}
/// - addCourse 永久加课 {name, weekday, start, end, location?, teacher?, weeks?}
/// - removeCourse 永久删课 {name, weekday?, start?}
/// - addExam  加考试    {name, date, time:"14:00-16:00", location?}
/// - removeExam 删考试  {name}
/// - addEvent 加按时间的安排 {name, date, time:"09:00-12:00", location?, teacher?}
/// - removeEvent 删安排 {name, date?}
/// - addAgenda 加日程（不属于课表的事）{name, date, time?:"14:00" 或 "14:00-16:00", kind?:"活动"|"截止"|"提醒", location?, note?}
/// - removeAgenda 删日程 {name, date?}
/// - clear    清除临时调课 {date?}                        date 省略 = 全部清除
/// - semester 设置周次  {week}                            今天是第几周
/// - holiday  放假      {date, toDate?, name?}            date 到 toDate 都不上课
/// - swap     调休      {date, toDate, name?}             date 这天按 toDate 那天的课表上课
struct AdjustOp: Codable, Hashable {
    var op: String
    var date: String?
    var name: String?
    var start: Int?
    var end: Int?
    var toDate: String?
    var toStart: Int?
    var toEnd: Int?
    var location: String?
    var teacher: String?
    var weekday: Int?
    var weeks: String?
    var time: String?
    var week: Int?
    var kind: String?
    var note: String?
    var set: EditSet?

    struct EditSet: Codable, Hashable {
        var name: String?
        var weekday: Int?
        var start: Int?
        var end: Int?
        var location: String?
        var teacher: String?
        var weeks: String?
    }
}

struct AdjustPayload: Codable {
    var v: Int?
    var note: String?
    var ops: [AdjustOp]
}

enum AdjustCode {
    static let prefix = "KEBIAO1:"

    static func parse(_ raw: String) -> AdjustPayload? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // 链接形式
        if let comps = URLComponents(string: s), comps.scheme == "kebiao",
           let c = comps.queryItems?.first(where: { $0.name == "c" })?.value {
            s = c
        }
        if let r = s.range(of: prefix) { s = String(s[r.upperBound...]) }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        var data: Data?
        if s.hasPrefix("{") {
            data = s.data(using: .utf8)
        } else {
            var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            b = b.filter { !$0.isWhitespace }
            while b.count % 4 != 0 { b += "=" }
            data = Data(base64Encoded: b)
        }
        guard let data else { return nil }
        return try? JSONDecoder().decode(AdjustPayload.self, from: data)
    }

    private static func wd(_ d: String?) -> String {
        guard let d, let day = Adjustment.date(d) else { return d ?? "" }
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M月d日 EEE"
        return f.string(from: day)
    }
    private static func periods(_ s: Int?, _ e: Int?) -> String {
        guard let s else { return "" }
        if let e, e != s { return "第\(s)–\(e)节" }
        return "第\(s)节"
    }

    /// 给人看的说明，确认前展示
    static func describe(_ o: AdjustOp) -> String {
        let n = o.name ?? ""
        switch o.op {
        case "cancel": return "停课：\(wd(o.date)) \(n) \(periods(o.start, o.end))"
        case "add": return "加课：\(wd(o.date)) \(n) \(periods(o.start, o.end))" + (o.location.map { " @\($0)" } ?? "")
        case "move":
            return "调课：\(n) \(wd(o.date)) \(periods(o.start, nil)) → \(wd(o.toDate ?? o.date)) \(periods(o.toStart, o.toEnd))"
                + (o.location.map { " @\($0)" } ?? "")
        case "room": return "换教室：\(wd(o.date)) \(n) → \(o.location ?? "")"
        case "edit":
            var parts: [String] = []
            if let s = o.set {
                if let w = s.weekday { parts.append(weekdayNames[min(max(w, 1), 7)]) }
                if let st = s.start { parts.append(periods(st, s.end)) }
                if let l = s.location { parts.append("@\(l)") }
                if let t = s.teacher { parts.append("老师 \(t)") }
                if let w = s.weeks { parts.append("第\(w)周") }
                if let nn = s.name { parts.append("改名 \(nn)") }
            }
            return "永久修改：\(n) → " + parts.joined(separator: " ")
        case "addCourse":
            return "新增课程：\(n) \(weekdayNames[min(max(o.weekday ?? 1, 1), 7)]) \(periods(o.start, o.end))"
                + (o.location.map { " @\($0)" } ?? "")
        case "removeCourse": return "删除课程：\(n)" + (o.weekday.map { " \(weekdayNames[min(max($0, 1), 7)])" } ?? "")
        case "addExam": return "加考试：\(n) \(wd(o.date)) \(o.time ?? "")" + (o.location.map { " @\($0)" } ?? "")
        case "removeExam": return "删考试：\(n)"
        case "addEvent": return "加安排：\(wd(o.date)) \(o.time ?? "") \(n)" + (o.location.map { " @\($0)" } ?? "")
        case "addAgenda":
            return "加日程（\(o.kind ?? "活动")）：\(wd(o.date)) \(o.time ?? "全天") \(n)" + (o.location.map { " @\($0)" } ?? "")
        case "removeAgenda": return "删日程：\(n)" + (o.date.map { " \(wd($0))" } ?? "")
        case "removeEvent": return "删安排：\(n)" + (o.date.map { " \(wd($0))" } ?? "")
        case "clear": return o.date == nil ? "清除全部临时调课" : "清除 \(wd(o.date)) 的临时调课"
        case "semester": return "设置：今天是第 \(o.week ?? 1) 周"
        case "holiday":
            return "放假：\(wd(o.date))" + (o.toDate.map { " 到 \(wd($0))" } ?? "") + (n.isEmpty ? "" : "（\(n)）")
        case "swap": return "调休：\(wd(o.date)) 上 \(wd(o.toDate)) 的课"
        default: return "（不认识的操作：\(o.op)）"
        }
    }

    // MARK: 检查：对不上的先告诉用户

    /// 课名写得不完全一样时，能唯一对上就自动改成课表里的名字（「高数」不行、「高等」→「高等数学」）
    static func resolveName(_ name: String?, in t: Timetable) -> String? {
        guard let name, !name.isEmpty else { return name }
        let names = Set(t.allCourses.map(\.name))
        if names.contains(name) { return name }
        let hits = names.filter { $0.contains(name) || name.contains($0) }
        return hits.count == 1 ? hits.first : name
    }

    static func resolve(_ p: AdjustPayload, in t: Timetable) -> AdjustPayload {
        var p = p
        for i in p.ops.indices where ["cancel", "move", "room", "edit", "removeCourse", "add"].contains(p.ops[i].op) {
            p.ops[i].name = resolveName(p.ops[i].name, in: t)
        }
        return p
    }

    /// 这一步有什么问题；nil = 没问题
    static func problem(_ o: AdjustOp, in t: Timetable) -> String? {
        let name = o.name ?? ""
        func badDate(_ d: String?) -> Bool { d == nil || Adjustment.date(d!) == nil }
        switch o.op {
        case "cancel", "room", "move":
            guard let d = o.date, let day = Adjustment.date(d) else { return "日期不对" }
            if o.op == "move", o.toStart == nil { return "没写调到第几节" }
            if o.op == "move", let d2 = o.toDate, Adjustment.date(d2) == nil { return "日期不对" }
            if o.op == "room", (o.location ?? "").isEmpty { return "没写新教室" }
            let hit = t.courses(on: day).contains { $0.name == name && (o.start == nil || $0.startPeriod == o.start) }
            if hit { return nil }
            if !t.allCourses.contains(where: { $0.name == name }) { return "课表里没有「\(name)」这门课" }
            return "\(wd(d))没有这节「\(name)」，请核对日期和节次"
        case "add":
            if badDate(o.date) { return "日期不对" }
            return o.start == nil ? "没写第几节" : nil
        case "edit", "removeCourse":
            return t.allCourses.contains { matches($0, o.name, o.weekday, o.start) } ? nil : "课表里没有对应的课"
        case "addCourse":
            return o.weekday == nil || o.start == nil ? "没写星期或节次" : nil
        case "removeExam": return (t.exams ?? []).contains { $0.name == name } ? nil : "没有这场考试"
        case "removeEvent": return (t.events ?? []).contains { $0.name == name } ? nil : "没有这个安排"
        case "removeAgenda": return (t.agenda ?? []).contains { $0.title == name } ? nil : "没有这条日程"
        case "addExam", "addEvent", "addAgenda", "holiday": return badDate(o.date) ? "日期不对" : nil
        case "swap": return badDate(o.date) || badDate(o.toDate) ? "日期不对" : nil
        case "clear", "semester": return nil
        default: return "App 不认识这个操作"
        }
    }

    /// 按顺序一条条试着执行，返回每一条的问题
    static func problems(_ p: AdjustPayload, in t0: Timetable) -> [String?] {
        var t = t0
        return p.ops.map { o in
            let r = problem(o, in: t)
            if r == nil { t = apply(AdjustPayload(v: 1, note: nil, ops: [o]), to: t) }
            return r
        }
    }

    // MARK: 执行

    private static func matches(_ c: Course, _ name: String?, _ weekday: Int?, _ start: Int?) -> Bool {
        (name == nil || c.name == name) && (weekday == nil || c.weekday == weekday)
            && (start == nil || c.startPeriod == start)
    }

    static func apply(_ p: AdjustPayload, to t0: Timetable, now: Date = Date()) -> Timetable {
        var t = t0
        var adj: [Adjustment] { get { t.adjustments ?? [] } set { t.adjustments = newValue } }
        /// 永久修改落在哪些学期：先看当前学期，没有对得上的再看其他学期
        func termsMatching(_ o: AdjustOp) -> [Int] {
            let hit = t.terms.indices.filter { i in t.terms[i].courses.contains { matches($0, o.name, o.weekday, o.start) } }
            if let a = t.activeTermIndex(on: now), hit.contains(a) { return [a] }
            return hit.last.map { [$0] } ?? []
        }
        // 同一批里先清除、先停课，再加课，避免「先加后停」把刚加的也停掉
        let order = ["clear": 0, "cancel": 1]
        let ops = p.ops.enumerated().sorted { (order[$0.element.op] ?? 2, $0.offset) < (order[$1.element.op] ?? 2, $1.offset) }.map(\.element)
        for o in ops {
            let name = o.name ?? ""
            switch o.op {
            case "cancel":
                if let d = o.date { adj.append(Adjustment(kind: .cancel, date: d, name: name, startPeriod: o.start ?? 0)) }
            case "add":
                if let d = o.date, let s = o.start {
                    adj.append(Adjustment(kind: .add, date: d, name: name, startPeriod: s, endPeriod: o.end ?? s,
                                          location: o.location, teacher: o.teacher))
                }
            case "move":
                if let d = o.date, let s = o.toStart {
                    let orig = Adjustment.date(d).flatMap { day in
                        t.courses(on: day).first { $0.name == name && (o.start == nil || $0.startPeriod == o.start) }
                    }
                    let len = orig.map { $0.endPeriod - $0.startPeriod } ?? 1
                    if let orig { adj.append(Adjustment(kind: .cancel, date: d, name: name, startPeriod: orig.startPeriod)) }
                    adj.append(Adjustment(kind: .add, date: o.toDate ?? d, name: name, startPeriod: s,
                                          endPeriod: o.toEnd ?? (s + len), location: o.location ?? orig?.location,
                                          teacher: o.teacher ?? orig?.teacher))
                }
            case "room":
                if let d = o.date, let day = Adjustment.date(d),
                   let orig = t.courses(on: day).first(where: { $0.name == name && (o.start == nil || $0.startPeriod == o.start) }) {
                    adj.append(Adjustment(kind: .cancel, date: d, name: name, startPeriod: orig.startPeriod))
                    adj.append(Adjustment(kind: .add, date: d, name: name, startPeriod: orig.startPeriod,
                                          endPeriod: orig.endPeriod, location: o.location, teacher: orig.teacher))
                }
            case "edit":
                guard let s = o.set else { continue }
                for k in termsMatching(o) {
                    for i in t.terms[k].courses.indices where matches(t.terms[k].courses[i], o.name, o.weekday, o.start) {
                        var c = t.terms[k].courses[i]
                        if let v = s.name { c.name = v }
                        if let v = s.weekday { c.weekday = v }
                        if let v = s.start {
                            let len = c.endPeriod - c.startPeriod
                            c.startPeriod = v
                            c.endPeriod = s.end ?? (v + len)
                        } else if let v = s.end { c.endPeriod = max(v, c.startPeriod) }
                        if let v = s.location { c.location = v }
                        if let v = s.teacher { c.teacher = v }
                        if let v = s.weeks { c.weeks = Importer.parseWeeks(v) }
                        c.edited = true
                        t.terms[k].courses[i] = c
                    }
                }
            case "addCourse":
                if let w = o.weekday, let s = o.start {
                    if t.terms.isEmpty { t.terms = [Term(id: "local", name: "本学期")] }
                    let k = t.activeTermIndex(on: now) ?? 0
                    let color = t.allCourses.first { $0.name == name }?.colorHex
                        ?? Palette.colors[t.terms[k].courses.count % Palette.colors.count]
                    t.terms[k].courses.append(Course(name: name, teacher: o.teacher ?? "", location: o.location ?? "",
                                                     weekday: w, startPeriod: s, endPeriod: o.end ?? s,
                                                     weeks: Importer.parseWeeks(o.weeks ?? ""), colorHex: color, source: "手动"))
                }
            case "removeCourse":
                for k in termsMatching(o) { t.terms[k].courses.removeAll { matches($0, o.name, o.weekday, o.start) } }
            case "addExam":
                if let d = o.date, let r = Importer.parseExamTime(d + "(" + (o.time ?? "09:00-11:00") + ")") {
                    var ex = t.exams ?? []
                    ex.removeAll { $0.name == name && Calendar.current.isDate($0.start, inSameDayAs: r.0) }
                    ex.append(Exam(name: name, start: r.0, end: r.1, location: o.location ?? ""))
                    t.exams = ex
                }
            case "addEvent":
                if let d = o.date, let r = Importer.parseExamTime(d + "(" + (o.time ?? "09:00-10:00") + ")") {
                    var ev = t.events ?? []
                    ev.removeAll { $0.name == name && $0.start == r.0 }
                    ev.append(Exam(name: name, start: r.0, end: r.1, location: o.location ?? "",
                                   teacher: o.teacher ?? "", kind: "安排"))
                    t.events = ev
                }
            case "addAgenda":
                if let d = o.date {
                    let parts = (o.time ?? "").replacingOccurrences(of: "–", with: "-").split(separator: "-")
                        .map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.contains(":") }
                    var list = t.agenda ?? []
                    list.removeAll { $0.title == name && $0.date == d && $0.start == parts.first }
                    list.append(AgendaItem(title: name, date: d, start: parts.first,
                                           end: parts.count > 1 ? parts[1] : nil,
                                           kind: o.kind ?? "活动", location: o.location ?? "", note: o.note ?? ""))
                    t.agenda = list
                }
            case "removeAgenda":
                t.agenda?.removeAll { $0.title == name && (o.date == nil || $0.date == o.date) }
            case "removeEvent":
                t.events?.removeAll { $0.name == name && (o.date == nil || Adjustment.key($0.start) == o.date) }
            case "removeExam":
                t.exams?.removeAll { $0.name == name && (o.date == nil || Adjustment.key($0.start) == o.date) }
            case "clear":
                if let d = o.date { adj.removeAll { $0.date == d } } else { adj.removeAll() }
            case "semester":
                if let w = o.week {
                    if t.terms.isEmpty { t.terms = [Term(id: "local", name: "本学期")] }
                    let cal = Calendar.mondayFirst
                    let today = cal.startOfDay(for: now)
                    let monday = cal.date(byAdding: .day, value: -(today.isoWeekday - 1), to: today)!
                    t.terms[t.activeTermIndex(on: now) ?? 0].start = cal.date(byAdding: .day, value: -7 * (w - 1), to: monday)
                }
            case "holiday":
                if let d = o.date, let from = Adjustment.date(d) {
                    let to = o.toDate.flatMap(Adjustment.date) ?? from
                    var day = from, n = 0
                    while day <= to, n < 90 {
                        t.setRule(DayRule(date: Adjustment.key(day), name: name.isEmpty ? "放假" : name))
                        day = Calendar.current.date(byAdding: .day, value: 1, to: day)!; n += 1
                    }
                }
            case "swap":
                if let d = o.date, let f = o.toDate, Adjustment.date(d) != nil, Adjustment.date(f) != nil {
                    t.setRule(DayRule(date: d, name: name.isEmpty ? "调休" : name, follow: f))
                }
            default: break
            }
        }
        // 过期两周以上的临时调课自动清掉
        let cutoff = Calendar.current.date(byAdding: .day, value: -14, to: now)!
        adj.removeAll { ($0.day ?? now) < cutoff }
        return t
    }
}

extension Timetable {
    mutating func setRule(_ r: DayRule) {
        var list = (dayRules ?? []).filter { $0.date != r.date }
        list.append(r)
        dayRules = list.sorted { $0.date < $1.date }
    }
}

/// 法定节假日（国办发明电〔2026〕10 号）。只含放假的日子；调休上班的日子上哪天的课由学校定，需要自己加
enum Holidays {
    static let year2027: [(name: String, from: String, to: String)] = [
        ("元旦", "2027-01-01", "2027-01-03"), ("春节", "2027-02-05", "2027-02-13"),
        ("清明节", "2027-04-03", "2027-04-05"), ("劳动节", "2027-05-01", "2027-05-05"),
        ("端午节", "2027-06-09", "2027-06-09"), ("中秋节", "2027-09-15", "2027-09-15"),
        ("国庆节", "2027-10-01", "2027-10-07"),
    ]
    /// 填入节假日；已经自己设过的日子不动
    static func fill(_ t: inout Timetable) {
        let had = Set((t.dayRules ?? []).map(\.date))
        for h in year2027 {
            guard var day = Adjustment.date(h.from), let end = Adjustment.date(h.to) else { continue }
            while day <= end {
                let k = Adjustment.key(day)
                if !had.contains(k) { t.setRule(DayRule(date: k, name: h.name)) }
                day = Calendar.current.date(byAdding: .day, value: 1, to: day)!
            }
        }
    }
    static func isFilled(_ t: Timetable) -> Bool {
        let had = Set((t.dayRules ?? []).map(\.date))
        return year2027.allSatisfy { had.contains($0.from) }
    }
}
