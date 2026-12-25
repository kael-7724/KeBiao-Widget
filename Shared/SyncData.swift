import Foundation

/// 「一键同步教务」取回来的数据（SyncScript.js 的输出）
struct SyncResult {
    struct SyncTerm {
        var id: String
        var name: String
        var week1Monday: Date?
        var sundayFirst: Bool
        var raws: [RawCourse]
        var practices: [Practice]
    }
    var terms: [SyncTerm] = []
    var periods: [PeriodTime] = []
    /// nil = 这一项没取到，保留原来的
    var exams: [Exam]?
    var grades: [Grade]?
    var notices: [Notice]?
    var progress: StudyProgress?
    var errors: [String] = []

    static func parse(_ text: String) -> SyncResult? {
        guard let data = text.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              o["ok"] as? Bool == true else { return nil }
        let str = Importer.str
        func list(_ k: String, _ d: [String: Any]) -> [[String: Any]] { d[k] as? [[String: Any]] ?? [] }
        var r = SyncResult()
        r.errors = o["errors"] as? [String] ?? []
        for t in list("terms", o) {
            let xnm = str(t, "xnm"), xqm = str(t, "xqm")
            let id = xnm + "-" + xqm
            guard !xnm.isEmpty, !r.terms.contains(where: { $0.id == id }) else { continue }
            r.terms.append(SyncTerm(
                id: id, name: Term.name(xnm: xnm, xqm: xqm),
                week1Monday: Adjustment.date(str(t, "week1Monday")),
                sundayFirst: t["sundayFirst"] as? Bool ?? false,
                raws: Importer.rawCourses(list("kbList", t)),
                practices: list("sjkList", t).compactMap { p in
                    let n = str(p, "kcmc")
                    return n.isEmpty ? nil : Practice(name: n, teacher: str(p, "jsxm"),
                                                      weeks: Importer.parseWeeks(str(p, "qsjsz")), credit: str(p, "xf"))
                }))
        }
        r.periods = list("periods", o).compactMap { p in
            guard let i = Int(str(p, "jcmc")), str(p, "qssj").contains(":"), str(p, "jssj").contains(":") else { return nil }
            return PeriodTime(index: i, start: str(p, "qssj"), end: str(p, "jssj"))
        }.sorted { $0.index < $1.index }
        if o["exams"] != nil, !r.errors.contains("考试") {
            r.exams = Importer.toExams(list("exams", o).compactMap { d in
                Importer.examFrom(fields: d.mapValues { ($0 as? String) ?? "\($0)" })
            })
        }
        if o["grades"] != nil {
            r.grades = list("grades", o).compactMap { g in
                let n = str(g, "kcmc"); guard !n.isEmpty else { return nil }
                return Grade(name: n, term: str(g, "xnmmc") + " 第\(str(g, "xqmmc"))学期", credit: Double(str(g, "xf")) ?? 0,
                             score: str(g, "cj").isEmpty ? str(g, "bfzcj") : str(g, "cj"), point: Double(str(g, "jd")),
                             nature: str(g, "kcxzmc"), examKind: str(g, "ksxz"))
            }
        }
        if o["notices"] != nil {
            r.notices = list("notices", o).compactMap { n in
                let t = str(n, "xxnr"); return t.isEmpty ? nil : Notice(time: str(n, "cjsj"), text: t)
            }.sorted { $0.time > $1.time }
        }
        if let p = o["progress"] as? [String: Any] {
            r.progress = StudyProgress(gpa: str(p, "gpa"), total: str(p, "total"), passed: str(p, "passed"),
                                       failed: str(p, "failed"), left: str(p, "left"), taking: str(p, "taking"))
        }
        return r
    }
}

/// 同步前后有什么不同，给确认页看
struct SyncDiff {
    var added: [String] = []
    var removed: [String] = []
    /// 你手动改过、又和教务里同一条对得上的课
    var editedKept: [String] = []
    /// 手动加的、会保留的课
    var manualKept: [String] = []
    var newGrades: [Grade] = []
    var periodsDiffer = false
    var weekBefore: Int?
    var weekAfter: Int?
}

enum SyncMerge {
    static func describe(_ c: Course) -> String {
        "\(c.name) \(weekdayNames[c.weekday]) 第\(c.startPeriod)–\(c.endPeriod)节"
            + (c.weeks.isEmpty ? "" : " 第\(weeksText(c.weeks))周") + (c.room.isEmpty ? "" : " @\(c.room)")
    }

    static func merge(_ r: SyncResult, into t0: Timetable, keepEdits: Bool = true, usePeriods: Bool = true,
                      now: Date = Date()) -> (Timetable, SyncDiff) {
        var t = t0
        var diff = SyncDiff()
        diff.weekBefore = t0.weekNumber(for: now)

        // 旧版本只存了一个学期（id 以 local 开头）：并进「现在」所在的那个学期
        let currentID = (r.terms.filter { ($0.week1Monday ?? .distantFuture) <= now }.max { $0.week1Monday! < $1.week1Monday! }
                         ?? r.terms.first)?.id
        for s in r.terms {
            var oldIdx = t.terms.firstIndex { $0.id == s.id }
            if oldIdx == nil, s.id == currentID { oldIdx = t.terms.firstIndex { $0.id == "local" } }
            let old = oldIdx.map { t.terms[$0] }
            let incoming = Importer.toCourses(s.raws, existing: (old?.courses ?? []) + t.allCourses)
            let names = Set(incoming.map(\.name))
            // 保留手动加的；旧版本没记来源的，教务里没有同名课才算手动加的
            let manual = (old?.courses ?? []).filter { $0.source == "手动" || ($0.source == nil && !names.contains($0.name)) }
            diff.manualKept += manual.map(describe)
            var final = incoming
            for e in old?.courses ?? [] where e.edited == true && e.source == "教务" {
                guard let i = final.firstIndex(where: { $0.originKey == e.originKey }) else { continue }
                diff.editedKept.append(describe(e))
                if keepEdits { final[i] = e }
            }
            if let old, !old.courses.isEmpty {
                let before = Set(old.courses.filter { c in !manual.contains { $0.id == c.id } && c.edited != true }.map(describe))
                let after = Set(final.filter { $0.edited != true }.map(describe))
                diff.added += after.subtracting(before).sorted()
                diff.removed += before.subtracting(after).sorted()
            }
            let maxW = max(final.flatMap(\.weeks).max() ?? 0, s.practices.flatMap(\.weeks).max() ?? 0)
            let term = Term(id: s.id, name: s.name, start: s.week1Monday ?? old?.start, totalWeeks: max(20, maxW),
                            sundayFirst: s.sundayFirst, courses: final + manual, practices: s.practices)
            if let i = oldIdx { t.terms[i] = term } else { t.terms.append(term) }
        }
        // 没有课的占位学期去掉
        if !r.terms.isEmpty { t.terms.removeAll { $0.id == "local" && $0.courses.isEmpty } }
        t.terms.sort { ($0.start ?? .distantPast) < ($1.start ?? .distantPast) }

        if !r.periods.isEmpty {
            diff.periodsDiffer = r.periods != t0.periods
            if usePeriods { t.periods = r.periods }
        }
        if let ex = r.exams { t.exams = mergeExams(ex, old: t.exams ?? []) }
        if let g = r.grades {
            if let had = t0.grades, !had.isEmpty {
                let ids = Set(had.map(\.id))
                diff.newGrades = g.filter { !ids.contains($0.id) }
            }
            t.grades = g
        }
        if let n = r.notices { t.notices = n }
        if let p = r.progress { t.progress = p }
        t.lastSync = now
        diff.weekAfter = t.weekNumber(for: now)
        return (t, diff)
    }

    /// 和手机里的比，有哪些值得通知的更新。成绩只写课名，不写分数
    static func news(_ r: SyncResult, against t: Timetable, now: Date = Date()) -> [String] {
        let diff = merge(r, into: t, now: now).1
        var out = diff.newGrades.map { "新成绩：\($0.name)" }
        if let new = r.exams {
            for e in new where e.end > now {
                let when = "\(Adjustment.key(e.start).dropFirst(5)) \(e.timeText)" + (e.room.isEmpty ? "" : " \(e.room)")
                let old = (t.exams ?? []).filter { $0.name == e.name }
                if old.isEmpty { out.append("新考试：\(e.name) \(when)") }
                else if !old.contains(where: { $0.start == e.start && $0.end == e.end && $0.room == e.room && ($0.seat ?? "") == (e.seat ?? "") }) { out.append("考试有变：\(e.name) \(when)") }
            }
        }
        if let had = t.notices, let new = r.notices {
            let ids = Set(had.map(\.id))
            out += new.filter { !ids.contains($0.id) }.map(\.shortText)
        }
        let n = diff.added.count + diff.removed.count
        if n > 0 { out.append("课表有 \(n) 处变动") }
        return out
    }

    /// 教务来的考试整体更新；手动 / AI 加的保留（和教务里同名同一天的除外）
    static func mergeExams(_ new: [Exam], old: [Exam]) -> [Exam] {
        let names = Set(new.map(\.name))
        let keep = old.filter { o in
            if o.source == "教务" { return false }
            if o.source == nil, o.kind.contains("考试") && names.contains(o.name) { return false } // 旧版本从教务导入的
            return !new.contains { $0.name == o.name && Calendar.current.isDate($0.start, inSameDayAs: o.start) }
        }
        return (new + keep).sorted { $0.start < $1.start }
    }
}

/// [1,2,3,5,7] -> "1-3, 5, 7"
func weeksText(_ w: [Int]) -> String {
    let s = Array(Set(w)).sorted()
    var parts: [String] = []
    var i = 0
    while i < s.count {
        var j = i
        while j + 1 < s.count && s[j + 1] == s[j] + 1 { j += 1 }
        parts.append(i == j ? "\(s[i])" : "\(s[i])-\(s[j])")
        i = j + 1
    }
    return parts.joined(separator: ", ")
}
