import Foundation
import UserNotifications

/// 本地提醒：课前、考前、截止前。全部在手机上安排，不经过服务器
enum Reminders {
    static let prefix = "kb-"
    private static let d = UserDefaults.standard
    /// 课前几分钟；0 = 关
    static var classLead: Int { d.integer(forKey: "remindClass") }
    static var exam: Bool { d.bool(forKey: "remindExam") }
    static var deadline: Bool { d.bool(forKey: "remindDeadline") }
    static var enabled: Bool { classLead > 0 || exam || deadline }

    struct Item { var id: String; var date: Date; var title: String; var body: String }

    /// 系统最多保留 64 条待发通知：考试和截止优先，剩下的给最近的课
    static func plan(_ t: Timetable, now: Date = Date()) -> [Item] {
        let cal = Calendar.current
        func at(_ day: Date, _ minutes: Int) -> Date { cal.date(byAdding: .minute, value: minutes, to: cal.startOfDay(for: day))! }
        var important: [Item] = [], classes: [Item] = []
        if exam {
            for e in t.examList where e.start > now {
                let place = [e.timeText, e.location, e.seat.map { "座位 \($0)" }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                important.append(Item(id: "x1-\(e.id)", date: at(cal.date(byAdding: .day, value: -1, to: e.start)!, 20 * 60), title: "明天考试：\(e.name)", body: place))
                important.append(Item(id: "x2-\(e.id)", date: e.start.addingTimeInterval(-3600), title: "1 小时后考试：\(e.name)", body: place))
            }
        }
        if deadline {
            for a in t.agenda ?? [] where a.isDeadline {
                guard let day = a.day else { continue }
                let when = at(day, a.start.map(PeriodTime.minutes) ?? 1439)
                important.append(Item(id: "d1-\(a.id)", date: at(cal.date(byAdding: .day, value: -1, to: day)!, 20 * 60), title: "明天截止：\(a.title)", body: a.timeText))
                important.append(Item(id: "d2-\(a.id)", date: when.addingTimeInterval(-2 * 3600), title: "快截止了：\(a.title)", body: a.timeText))
            }
        }
        if classLead > 0 {
            for n in 0..<14 {
                let day = cal.date(byAdding: .day, value: n, to: now)!
                for it in t.dayItems(on: day, agenda: false) where !it.allDay && it.kind != .exam {
                    classes.append(Item(id: "c-\(Adjustment.key(day))-\(it.start)-\(it.title)", date: at(day, it.start - classLead),
                                        title: "\(classLead) 分钟后：\(it.title)", body: [it.timeText, it.location].filter { !$0.isEmpty }.joined(separator: " · ")))
                }
            }
        }
        let a = important.filter { $0.date > now }.sorted { $0.date < $1.date }.prefix(24)
        let b = classes.filter { $0.date > now }.sorted { $0.date < $1.date }.prefix(60 - a.count)
        return Array(a) + Array(b)
    }

    static func reschedule(_ t: Timetable) {
        let items = enabled ? plan(t) : []
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { reqs in
            center.removePendingNotificationRequests(withIdentifiers: reqs.map(\.identifier).filter { $0.hasPrefix(prefix) })
            for i in items {
                let c = UNMutableNotificationContent()
                c.title = i.title; c.body = i.body; c.sound = .default
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: i.date)
                center.add(UNNotificationRequest(identifier: prefix + i.id, content: c,
                                                 trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
            }
        }
    }

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }
}
