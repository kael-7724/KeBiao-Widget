import SwiftUI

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
        guard let d, let day = Adjustment(kind: .add, date: d, name: "").day else { return d ?? "" }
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
        default: return "（不认识的操作：\(o.op)）"
        }
    }

    static func apply(_ p: AdjustPayload, to t0: Timetable) -> Timetable {
        var t = t0
        var adj = t.adjustments ?? []
        func matches(_ c: Course, _ name: String?, _ weekday: Int?, _ start: Int?) -> Bool {
            (name == nil || c.name == name) && (weekday == nil || c.weekday == weekday)
                && (start == nil || c.startPeriod == start)
        }
        for o in p.ops {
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
                    let orig = t.courses.first { $0.name == name && (o.start == nil || $0.startPeriod == o.start) }
                    let len = orig.map { $0.endPeriod - $0.startPeriod } ?? 1
                    adj.append(Adjustment(kind: .cancel, date: d, name: name, startPeriod: o.start ?? 0))
                    adj.append(Adjustment(kind: .add, date: o.toDate ?? d, name: name, startPeriod: s,
                                          endPeriod: o.toEnd ?? (s + len), location: o.location, teacher: o.teacher))
                }
            case "room":
                if let d = o.date, let day = Adjustment(kind: .add, date: d, name: "").day {
                    let orig = t.courses(on: day).first { $0.name == name && (o.start == nil || $0.startPeriod == o.start) }
                    if let orig {
                        adj.append(Adjustment(kind: .cancel, date: d, name: name, startPeriod: orig.startPeriod))
                        adj.append(Adjustment(kind: .add, date: d, name: name, startPeriod: orig.startPeriod,
                                              endPeriod: orig.endPeriod, location: o.location))
                    }
                }
            case "edit":
                for i in t.courses.indices where matches(t.courses[i], o.name, o.weekday, o.start) {
                    guard let s = o.set else { continue }
                    if let v = s.name { t.courses[i].name = v }
                    if let v = s.weekday { t.courses[i].weekday = v }
                    if let v = s.start {
                        let len = t.courses[i].endPeriod - t.courses[i].startPeriod
                        t.courses[i].startPeriod = v
                        t.courses[i].endPeriod = s.end ?? (v + len)
                    } else if let v = s.end { t.courses[i].endPeriod = v }
                    if let v = s.location { t.courses[i].location = v }
                    if let v = s.teacher { t.courses[i].teacher = v }
                    if let v = s.weeks { t.courses[i].weeks = Importer.parseWeeks(v) }
                }
            case "addCourse":
                if let w = o.weekday, let s = o.start {
                    let color = t.courses.first { $0.name == name }?.colorHex
                        ?? Palette.colors[t.courses.count % Palette.colors.count]
                    t.courses.append(Course(name: name, teacher: o.teacher ?? "", location: o.location ?? "",
                                            weekday: w, startPeriod: s, endPeriod: o.end ?? s,
                                            weeks: Importer.parseWeeks(o.weeks ?? ""), colorHex: color))
                }
            case "removeCourse":
                t.courses.removeAll { matches($0, o.name, o.weekday, o.start) }
            case "addExam":
                if let d = o.date, let r = Importer.parseExamTime(d + "(" + (o.time ?? "09:00-11:00") + ")") {
                    let s = r.0, e = r.1
                    var ex = t.exams ?? []
                    ex.removeAll { $0.name == name && Calendar.current.isDate($0.start, inSameDayAs: s) }
                    ex.append(Exam(name: name, start: s, end: e, location: o.location ?? ""))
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
                t.exams?.removeAll { $0.name == name }
            case "clear":
                if let d = o.date { adj.removeAll { $0.date == d } } else { adj.removeAll() }
            case "semester":
                if let w = o.week {
                    let cal = Calendar.mondayFirst
                    let today = cal.startOfDay(for: Date())
                    let monday = cal.date(byAdding: .day, value: -(today.isoWeekday - 1), to: today)!
                    t.semesterStart = cal.date(byAdding: .day, value: -7 * (w - 1), to: monday)
                }
            default: break
            }
        }
        // 过期两周以上的临时调课自动清掉
        let cutoff = Calendar.current.date(byAdding: .day, value: -14, to: Date())!
        adj.removeAll { ($0.day ?? Date()) < cutoff }
        t.adjustments = adj
        return t
    }
}

struct AdjustSheet: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    let payload: AdjustPayload

    var body: some View {
        NavigationStack {
            List {
                if let note = payload.note, !note.isEmpty {
                    Section { Text(note) }
                }
                Section("将要执行 \(payload.ops.count) 项") {
                    ForEach(Array(payload.ops.enumerated()), id: \.offset) { _, o in
                        Text(AdjustCode.describe(o)).font(.callout)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("调课")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        model.timetable = AdjustCode.apply(payload, to: model.timetable)
                        dismiss()
                    }.bold()
                }
            }
        }
    }
}

/// 首页上的「临时调课」列表
struct AdjustmentList: View {
    @EnvironmentObject var model: TimetableModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            adjustments
            events
        }
    }

    @ViewBuilder private var events: some View {
        let upcoming = model.timetable.eventList.filter { $0.end > Date() }
        if !upcoming.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("其他安排（长按可删除）").font(.headline)
                ForEach(upcoming) { e in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.name).font(.subheadline.bold())
                        Text(e.start.formatted(.dateTime.month().day().weekday()) + "  " + e.timeText
                             + (e.location.isEmpty ? "" : " @" + e.location))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .glassCard(cornerRadius: 16)
                    .contextMenu {
                        Button("删除", role: .destructive) { model.timetable.events?.removeAll { $0.id == e.id } }
                        Button("删除同名的全部安排", role: .destructive) {
                            let base = e.name.components(separatedBy: " ").first ?? e.name
                            model.timetable.events?.removeAll { $0.name.hasPrefix(base) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var adjustments: some View {
        let list = (model.timetable.adjustments ?? []).sorted { ($0.date, $0.kind.rawValue) < ($1.date, $1.kind.rawValue) }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("临时调课（长按可删除）").font(.headline)
                ForEach(list) { a in
                    HStack {
                        Text(a.kind == .cancel ? "停" : "加")
                            .font(.caption.bold())
                            .frame(width: 22, height: 22)
                            .background(a.kind == .cancel ? Color.white.opacity(0.15) : Color.white,
                                        in: Circle())
                            .foregroundStyle(a.kind == .cancel ? Color.white : Color.black)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(a.date)  \(a.name)").font(.subheadline.bold())
                            Text(a.startPeriod == 0 ? "全天" : "第\(a.startPeriod)–\(max(a.endPeriod, a.startPeriod))节"
                                 + (a.location.map { " @\($0)" } ?? ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(10)
                    .glassCard(cornerRadius: 16)
                    .contextMenu {
                        Button("删除", role: .destructive) {
                            model.timetable.adjustments?.removeAll { $0.id == a.id }
                        }
                    }
                }
            }
        }
    }
}

struct PendingAdjust: Identifiable {
    let id = UUID()
    let payload: AdjustPayload
}
