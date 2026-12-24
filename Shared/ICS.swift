import Foundation

/// 导出成系统日历能打开的 .ics 文件
enum ICS {
    static func export(_ t: Timetable, from: Date = Date()) -> String {
        let cal = Calendar.current
        let utc = DateFormatter()
        utc.locale = Locale(identifier: "en_US_POSIX"); utc.timeZone = TimeZone(identifier: "UTC"); utc.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let stamp = utc.string(from: from)
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//KeBiao//CN", "CALSCALE:GREGORIAN", "X-WR-CALNAME:课表"]
        func event(_ uid: String, _ title: String, _ s: Date, _ e: Date, _ loc: String, _ note: String) {
            lines += ["BEGIN:VEVENT", "UID:" + uid + "@kebiao", "DTSTAMP:" + stamp,
                      "DTSTART:" + utc.string(from: s), "DTEND:" + utc.string(from: max(e, s.addingTimeInterval(60))),
                      "SUMMARY:" + escape(title)]
            if !loc.isEmpty { lines.append("LOCATION:" + escape(loc)) }
            if !note.isEmpty { lines.append("DESCRIPTION:" + escape(note)) }
            lines.append("END:VEVENT")
        }
        var day = cal.startOfDay(for: from)
        let ends = t.terms.compactMap { x in x.anchor.flatMap { cal.date(byAdding: .day, value: 7 * x.totalWeeks, to: $0) } }
        let last = ends.max() ?? cal.date(byAdding: .day, value: 140, to: day)!
        while day < last {
            for c in t.courses(on: day) {
                guard let a = t.period(c.startPeriod), let b = t.period(c.endPeriod), b.endMinutes > a.startMinutes else { continue }
                let key = Adjustment.key(day)
                event("\(key)-\(c.startPeriod)-\(stable(c.name))", c.name,
                      cal.date(byAdding: .minute, value: a.startMinutes, to: day)!,
                      cal.date(byAdding: .minute, value: b.endMinutes, to: day)!, c.location, c.teacher)
            }
            day = cal.date(byAdding: .day, value: 1, to: day)!
        }
        for e in t.examList where e.end > from {
            event("exam-\(Adjustment.key(e.start))-\(stable(e.name))", "考试：" + e.name, e.start, e.end, e.location,
                  e.seat.map { "座位号 " + $0 } ?? "")
        }
        for e in t.eventList where e.end > from {
            event("event-\(Int(e.start.timeIntervalSince1970))-\(stable(e.name))", e.name, e.start, e.end, e.location, "")
        }
        for a in t.agenda ?? [] {
            guard let d = a.day, d >= cal.startOfDay(for: from) else { continue }
            let title = (a.kind == "活动" ? "" : a.kind + "：") + a.title
            if let s = a.start {
                let sd = cal.date(byAdding: .minute, value: PeriodTime.minutes(s), to: d)!
                let ed = a.end.map { cal.date(byAdding: .minute, value: PeriodTime.minutes($0), to: d)! } ?? sd.addingTimeInterval(1800)
                event("agenda-\(a.id.uuidString)", title, sd, ed, a.location, a.note)
            } else {
                let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd"
                lines += ["BEGIN:VEVENT", "UID:agenda-\(a.id.uuidString)@kebiao", "DTSTAMP:" + stamp,
                          "DTSTART;VALUE=DATE:" + f.string(from: d),
                          "DTEND;VALUE=DATE:" + f.string(from: cal.date(byAdding: .day, value: 1, to: d)!),
                          "SUMMARY:" + escape(title), "END:VEVENT"]
            }
        }
        lines.append("END:VCALENDAR")
        return lines.map(fold).joined(separator: "\r\n") + "\r\n"
    }

    /// 同一节课每次导出 UID 一样，重复导入时日历会更新而不是多出一份
    private static func stable(_ s: String) -> String {
        String(s.unicodeScalars.reduce(UInt64(5381)) { ($0 &* 33) ^ UInt64($1.value) }, radix: 36)
    }
    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: "\n", with: "\\n")
    }
    /// 规范要求每行不超过 75 字节
    private static func fold(_ line: String) -> String {
        var out = "", n = 0
        for ch in line {
            let b = String(ch).utf8.count
            if n + b > 73 { out += "\r\n "; n = 1 }
            out.append(ch); n += b
        }
        return out
    }
}
