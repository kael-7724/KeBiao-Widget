import WidgetKit
import SwiftUI
import AppIntents

// MARK: - 配置：显示哪个时段

enum DaySection: String, AppEnum {
    case auto, morning, afternoon, evening

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "时段"
    static var caseDisplayRepresentations: [DaySection: DisplayRepresentation] = [
        .auto: "自动（按当前时间）",
        .morning: "上午 1–4 节",
        .afternoon: "下午 5–8 节",
        .evening: "晚上 9 节以后",
    ]

    func range(for t: Timetable, at date: Date) -> ClosedRange<Int> {
        let maxP = max(t.periods.map(\.index).max() ?? 12, 9)
        switch self {
        case .morning: return 1...4
        case .afternoon: return 5...8
        case .evening: return 9...maxP
        case .auto:
            let m = date.minutesOfDay
            if m < (t.period(4)?.endMinutes ?? 720) { return 1...4 }
            if m < (t.period(8)?.endMinutes ?? 1040) { return 5...8 }
            return 9...maxP
        }
    }
}

struct SectionIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "课表时段"
    static var description = IntentDescription("选择小组件显示上午、下午还是晚上的课")

    @Parameter(title: "时段", default: .auto)
    var section: DaySection
}

// MARK: - 时间线

struct CourseEntry: TimelineEntry {
    let date: Date
    let timetable: Timetable
    let section: DaySection
}

struct WeekProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> CourseEntry {
        CourseEntry(date: .now, timetable: DefaultSchedule.timetable, section: .auto)
    }

    func snapshot(for configuration: SectionIntent, in context: Context) async -> CourseEntry {
        CourseEntry(date: .now, timetable: TimetableStore.load(), section: configuration.section)
    }

    func timeline(for configuration: SectionIntent, in context: Context) async -> Timeline<CourseEntry> {
        let t = TimetableStore.load()
        TimetableStore.widgetHeartbeat(t)
        return Timeline(entries: refreshDates(t).map {
            CourseEntry(date: $0, timetable: t, section: configuration.section)
        }, policy: .atEnd)
    }
}

/// 现在 + 今天每节课的开始/结束时刻 + 明天零点
func refreshDates(_ t: Timetable) -> [Date] {
    let now = Date()
    let cal = Calendar.current
    let today = cal.startOfDay(for: now)
    var dates: [Date] = [now]
    for p in t.periods {
        for m in [p.startMinutes, p.endMinutes] {
            if let d = cal.date(byAdding: .minute, value: m, to: today), d > now { dates.append(d) }
        }
    }
    if let tomorrow = cal.date(byAdding: .day, value: 1, to: today) { dates.append(tomorrow) }
    return Array(Set(dates)).sorted()
}

struct SimpleProvider: TimelineProvider {
    func placeholder(in context: Context) -> CourseEntry {
        CourseEntry(date: .now, timetable: DefaultSchedule.timetable, section: .auto)
    }
    func getSnapshot(in context: Context, completion: @escaping (CourseEntry) -> Void) {
        completion(CourseEntry(date: .now, timetable: TimetableStore.load(), section: .auto))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<CourseEntry>) -> Void) {
        let t = TimetableStore.load()
        TimetableStore.widgetHeartbeat(t)
        completion(Timeline(entries: refreshDates(t).map {
            CourseEntry(date: $0, timetable: t, section: .auto)
        }, policy: .atEnd))
    }
}

// MARK: - 周课表小组件（大号，仿截图）

struct WeekWidgetView: View {
    let entry: CourseEntry
    var body: some View {
        WeekGridView(timetable: entry.timetable,
                     date: entry.date,
                     periodRange: entry.section.range(for: entry.timetable, at: entry.date))
            .containerBackground(for: .widget) { CardBackground() }
    }
}

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "WeekWidget", intent: SectionIntent.self, provider: WeekProvider()) {
            WeekWidgetView(entry: $0)
        }
        .configurationDisplayName("周课表")
        .description("一周课表，可选上午 / 下午 / 晚上，长按小组件编辑")
        .supportedFamilies([.systemLarge])
        .contentMarginsDisabled()
    }
}

// MARK: - 今日课程（中号 / 小号）

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: CourseEntry

    var body: some View {
        let t = entry.timetable
        let week = t.weekNumber(for: entry.date)
        let all = t.courses(weekday: entry.date.isoWeekday, week: week)
        let nowM = entry.date.minutesOfDay
        let remaining = all.filter { (t.period($0.endPeriod)?.endMinutes ?? 0) > nowM }
        let shown = family == .systemSmall ? Array(remaining.prefix(1)) : Array(remaining.prefix(3))

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(headerText(week: week))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Text(all.isEmpty ? "今天没课" : "剩 \(remaining.count) 节")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            if shown.isEmpty {
                Spacer()
                Text(all.isEmpty ? "好好休息 🌙" : "今天的课都上完啦")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ForEach(shown) { c in row(c, t: t, nowM: nowM) }
                Spacer(minLength: 0)
            }
        }
        .padding(family == .systemSmall ? 12 : 14)
        .containerBackground(for: .widget) { CardBackground() }
    }

    private func headerText(week: Int?) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEE"
        let s = f.string(from: entry.date)
        if let week, week > 0 { return s + " · 第\(week)周" }
        return s
    }

    private func row(_ c: Course, t: Timetable, nowM: Int) -> some View {
        let start = t.period(c.startPeriod)?.start ?? ""
        let end = t.period(c.endPeriod)?.end ?? ""
        let ongoing = (t.period(c.startPeriod)?.startMinutes ?? 0) <= nowM
        return HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: c.colorHex)).frame(width: 4)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(c.name).font(.system(size: 14, weight: .bold)).lineLimit(1)
                    if ongoing {
                        Text("上课中").font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Color(hex: c.colorHex), in: Capsule())
                    }
                }
                Text("\(start)–\(end) · \(c.startPeriod)-\(c.endPeriod)节")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
                Text("@\(c.location)")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayWidget", provider: SimpleProvider()) {
            TodayWidgetView(entry: $0)
        }
        .configurationDisplayName("今日课程")
        .description("今天接下来要上的课")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct CourseWidgetBundle: WidgetBundle {
    var body: some Widget {
        WeekWidget()
        TodayWidget()
    }
}
