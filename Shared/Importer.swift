import Foundation

/// 从教务系统抓到的一条课（还没转成 Course）
struct RawCourse: Codable, Hashable, Identifiable {
    var name: String
    var teacher: String
    var location: String
    var weekday: Int
    var start: Int
    var end: Int
    var weeks: String
    /// "2026-12"：这条课属于哪个学期（正方接口里带的）
    var term: String? = nil
    var credit: String? = nil
    var assess: String? = nil
    var nature: String? = nil
    var hours: String? = nil
    var id: String { "\(name)|\(weekday)|\(start)-\(end)|\(weeks)|\(location)" }
}

/// 从教务系统抓到的一场考试
struct RawExam: Codable, Hashable, Identifiable {
    var name: String
    var time: String      // "2026-12-15(14:00-16:00)"
    var location: String
    var teacher: String
    var kind: String
    var seat: String = ""
    var mode: String = ""
    var id: String { name + "|" + time }
}

enum Importer {

    // MARK: 考试（正方：考试信息查询，字段 sjbh/kcmc、kssj、ksxq/cdxqmc、ksdd/cdmc、jsxx、ksmc）

    static func parseExamJSON(_ text: String) -> [RawExam] {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = obj["items"] as? [[String: Any]] else { return [] }
        return items.compactMap { examFrom(fields: $0.mapValues { v in
            (v as? String) ?? (v as? NSNumber)?.stringValue ?? "" }) }
    }

    /// 按字段名取值（接口 JSON 和网页表格 aria-describedby 用的是同一套字段名）
    static func examFrom(fields d: [String: String]) -> RawExam? {
        func f(_ keys: String...) -> String {
            for k in keys { if let v = d[k]?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty { return v } }
            return ""
        }
        let time = f("kssj")
        var name = f("kcmc", "sjbh")
        guard !time.isEmpty, !name.isEmpty else { return nil }
        // 去掉「(100000001)」这种课程号
        if let r = name.range(of: #"\s*[(（][0-9A-Za-z]+[)）]\s*$"#, options: .regularExpression) { name.removeSubrange(r) }
        let campus = f("ksxq", "cdxqmc", "xqmc_ks")
        let room = f("ksdd", "cdmc")
        let loc: String
        if campus.isEmpty || room.hasPrefix(campus) { loc = room }
        else if room.isEmpty { loc = campus }
        else { loc = campus + " " + room }
        let jsxx = f("jsxx", "jsxm")
        let parts = jsxx.split(separator: "/").map(String.init)
        let teacher = parts.count >= 2 ? parts[1] : jsxx
        return RawExam(name: name, time: time, location: loc, teacher: teacher, kind: f("ksmc"),
                       seat: f("zwh"), mode: f("ksfs"))
    }

    /// "2026-12-15(14:00-16:00)" → (开始, 结束)
    static func parseExamTime(_ s: String) -> (Date, Date)? {
        let nums = s.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard nums.count >= 3 else { return nil }
        var c = DateComponents(year: nums[0], month: nums[1], day: nums[2])
        let cal = Calendar.current
        c.hour = nums.count >= 5 ? nums[3] : 9; c.minute = nums.count >= 5 ? nums[4] : 0
        guard let start = cal.date(from: c) else { return nil }
        var e = c
        if nums.count >= 7 { e.hour = nums[5]; e.minute = nums[6] } else { e.hour = (c.hour ?? 9) + 2 }
        let end = cal.date(from: e) ?? start.addingTimeInterval(7200)
        return (start, max(end, start))
    }

    static func toExams(_ raws: [RawExam]) -> [Exam] {
        var seen = Set<String>()
        return raws.compactMap { r in
            guard seen.insert(r.id).inserted, let (s, e) = parseExamTime(r.time) else { return nil }
            return Exam(name: r.name, start: s, end: e, location: r.location, teacher: r.teacher, kind: r.kind,
                        seat: r.seat.isEmpty ? nil : r.seat, mode: r.mode.isEmpty ? nil : r.mode, source: "教务")
        }.sorted { $0.start < $1.start }
    }

    // MARK: 正方教务（新版）接口 JSON：{ "kbList": [ {kcmc, xm, cdmc, xqmc, xqj, jcs, zcd}, ... ] }
    static func parseZhengFangJSON(_ text: String) -> [RawCourse] {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = obj["kbList"] as? [[String: Any]] else { return [] }
        return rawCourses(list)
    }

    static func str(_ d: [String: Any], _ k: String) -> String {
        if let s = d[k] as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let n = d[k] as? NSNumber { return n.stringValue }
        return ""
    }

    static func rawCourses(_ list: [[String: Any]]) -> [RawCourse] {
        func opt(_ d: [String: Any], _ k: String) -> String? {
            let v = str(d, k)
            return v.isEmpty || v == "无" || v == "未安排" ? nil : v
        }
        return list.compactMap { d in
            let name = str(d, "kcmc")
            guard !name.isEmpty, let wd = Int(str(d, "xqj")) else { return nil }
            let (s, e) = parsePeriods(str(d, "jcs").isEmpty ? str(d, "jc") : str(d, "jcs"))
            guard s > 0 else { return nil }
            let campus = str(d, "xqmc")
            let room = str(d, "cdmc")
            let loc: String
            if campus.isEmpty || room.hasPrefix(campus) { loc = room }
            else if room.isEmpty { loc = campus }
            else { loc = campus + " " + room }
            return RawCourse(name: name, teacher: str(d, "xm"), location: loc,
                             weekday: wd, start: s, end: e, weeks: str(d, "zcd"),
                             term: str(d, "xnm").isEmpty ? nil : str(d, "xnm") + "-" + str(d, "xqm"),
                             credit: opt(d, "xf"), assess: opt(d, "khfsmc"), nature: opt(d, "kcxz"), hours: opt(d, "kcxszc"))
        }
    }

    /// "3-4" / "3-4节" / "[03-04节]" / "5"
    static func parsePeriods(_ s: String) -> (Int, Int) {
        let nums = s.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard let first = nums.first else { return (0, 0) }
        return (first, nums.count > 1 ? max(nums[1], first) : first)
    }

    /// "1-16周" "1-15周(单)" "2-16周(双)" "1-8周,10-16周" "1-16(周)" "3,5,7周" → 周次数组
    static func parseWeeks(_ s: String) -> [Int] {
        let segs = s.replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "、", with: ",")
            .split(separator: ",")
        var out: [Int] = []
        for seg in segs {
            let t = String(seg)
            let odd = t.contains("单"), even = t.contains("双")
            let nums = t.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            var ws: [Int] = []
            if t.contains("-") || t.contains("~") || t.contains("－"), nums.count >= 2, nums[0] <= nums[1] {
                ws = Array(nums[0]...nums[1])
            } else {
                ws = nums
            }
            if odd { ws = ws.filter { $0 % 2 == 1 } }
            if even { ws = ws.filter { $0 % 2 == 0 } }
            out += ws
        }
        return Array(Set(out)).filter { $0 > 0 && $0 < 60 }.sorted()
    }

    static func colorFor(_ name: String, used: inout [String: String]) -> String {
        if let c = used[name] { return c }
        let h = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
        var idx = h % Palette.colors.count
        // 尽量让不同课颜色不同
        let taken = Set(used.values)
        for k in 0..<Palette.colors.count where !taken.contains(Palette.colors[(idx + k) % Palette.colors.count]) {
            idx = (idx + k) % Palette.colors.count; break
        }
        used[name] = Palette.colors[idx]
        return Palette.colors[idx]
    }

    static func toCourses(_ raws: [RawCourse], existing: [Course] = []) -> [Course] {
        var colors: [String: String] = [:]
        for c in existing { colors[c.name] = c.colorHex }
        var seen = Set<String>()
        return raws.compactMap { r in
            guard (1...7).contains(r.weekday), r.start > 0, seen.insert(r.id).inserted else { return nil }
            return Course(name: r.name, teacher: r.teacher, location: r.location,
                          weekday: r.weekday, startPeriod: r.start, endPeriod: max(r.end, r.start),
                          weeks: parseWeeks(r.weeks), colorHex: colorFor(r.name, used: &colors),
                          credit: r.credit, assess: r.assess, nature: r.nature, hours: r.hours,
                          source: "教务", originKey: r.id)
        }
    }
}

