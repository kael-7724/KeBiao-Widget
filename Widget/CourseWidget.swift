import WidgetKit
import SwiftUI
import AppIntents

// MARK: - 配置：显示哪个时段

enum DaySection: String, AppEnum {
    case auto, allDay, morning, afternoon, evening

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "时段"
    static var caseDisplayRepresentations: [DaySection: DisplayRepresentation] = [
        .auto: "自动（按当前时间）",
        .allDay: "全天（一块放下所有节次）",
        .morning: "上午 1–4 节",
        .afternoon: "下午 5–8 节",
        .evening: "晚上 9 节以后",
    ]

    func range(for t: Timetable, at date: Date) -> ClosedRange<Int> {
        let maxP = max(t.periods.map(\.index).max() ?? 12, 9)
        switch self {
        case .allDay: return 1...max(t.periods.map(\.index).max() ?? 11, 1)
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
        CourseEntry(date: .now, timetable: DefaultSchedule.sample(), section: .auto)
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

/// 现在 + 今天每节课、考试、安排的开始/结束时刻 + 明天零点
func refreshDates(_ t: Timetable) -> [Date] {
    let now = Date()
    let cal = Calendar.current
    let today = cal.startOfDay(for: now)
    var dates: [Date] = [now]
    let marks = t.periods.map { ($0.startMinutes, $0.endMinutes) } + t.dayItems(on: now).map { ($0.start, $0.end) }
    for (a, b) in marks {
        for m in [a, b] where m > 0 && m < 1440 {
            if let d = cal.date(byAdding: .minute, value: m, to: today), d > now { dates.append(d) }
        }
    }
    if let tomorrow = cal.date(byAdding: .day, value: 1, to: today) { dates.append(tomorrow) }
    return Array(Set(dates)).sorted()
}

struct SimpleProvider: TimelineProvider {
    func placeholder(in context: Context) -> CourseEntry {
        CourseEntry(date: .now, timetable: DefaultSchedule.sample(), section: .auto)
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
    @Environment(\.widgetFamily) private var family
    let entry: CourseEntry
    var body: some View {
        // 超大号（iOS 27 的 4×6 竖版 / iPad 超大号）放得下全天，「自动」时直接显示全天
        let big = family != .systemLarge
        let t = entry.timetable
        let range = (big && entry.section == .auto)
            ? DaySection.allDay.range(for: t, at: entry.date)
            : entry.section.range(for: t, at: entry.date)
        WeekGridView(timetable: t, date: entry.date, periodRange: range, now: entry.date)
            .containerBackground(for: .widget) { CardBackground() }
            .widgetURL(URL(string: "kebiao://week"))
    }
}

/// iOS 27 起 iPhone 也有 4×6 的超大号竖版小组件（主屏和负一屏都能放）
var weekFamilies: [WidgetFamily] {
    var f: [WidgetFamily] = [.systemLarge, .systemExtraLarge]
    if #available(iOS 27.0, *) { f.append(.systemExtraLargePortrait) }
    return f
}

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "WeekWidget", intent: SectionIntent.self, provider: WeekProvider()) {
            WeekWidgetView(entry: $0)
        }
        .configurationDisplayName("周课表")
        .description("一周课表，可选上午 / 下午 / 晚上，长按小组件编辑")
        .supportedFamilies(weekFamilies)
        .contentMarginsDisabled()
    }
}

// MARK: - 今日课程（小号 / 中号 / 锁屏）：课、考试、按时间的安排都算

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) private var scheme
    private var th: Theme { Theme(scheme) }
    let entry: CourseEntry

    private let cal = Calendar.current
    private var t: Timetable { entry.timetable }
    private var nowM: Int { entry.date.minutesOfDay }

    private func at(_ minutes: Int) -> Date {
        cal.date(byAdding: .minute, value: minutes, to: cal.startOfDay(for: entry.date)) ?? entry.date
    }
    private var all: [DayItem] { t.dayItems(on: entry.date, agenda: false) }
    private var remaining: [DayItem] { all.filter { $0.allDay || $0.end > nowM } }
    private var tomorrowFirst: DayItem? {
        cal.date(byAdding: .day, value: 1, to: entry.date).flatMap { t.dayItems(on: $0, agenda: false).first }
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline: inline
            case .accessoryRectangular: rectangular
            default: card
            }
        }
        .containerBackground(for: .widget) { CardBackground() }
        .widgetURL(URL(string: "kebiao://today"))
    }

    // MARK: 锁屏

    private var inline: some View {
        if let f = remaining.first { return Text("\(f.timeText.prefix(5)) \(f.title) \(f.location)") }
        if let n = tomorrowFirst { return Text("明天 \(n.timeText.prefix(5)) \(n.title)") }
        return Text(emptyTitle)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let f = remaining.first {
                Text(stateText(f)).font(.system(size: 11, weight: .semibold)).opacity(0.7)
                Text(f.title).font(.system(size: 15, weight: .bold)).lineLimit(1).widgetAccentable()
                Text([f.timeText, f.location].filter { !$0.isEmpty }.joined(separator: " "))
                    .font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            } else {
                Text(emptyTitle).font(.system(size: 14, weight: .bold))
                if let n = tomorrowFirst {
                    Text("明天 \(n.timeText.prefix(5)) \(n.title)").font(.system(size: 12, weight: .medium)).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    // MARK: 主屏卡片

    private var card: some View {
        VStack(alignment: .center, spacing: 0) {
            Text(headerText)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(th.fg.opacity(0.45))
                .padding(.bottom, 8)

            if let first = remaining.first {
                if family == .systemSmall {
                    hero(first)
                } else {
                    HStack(alignment: .top, spacing: 14) {
                        hero(first).frame(maxWidth: .infinity)
                        if remaining.count > 1 {
                            Rectangle().fill(th.fg.opacity(0.12)).frame(width: 0.6)
                            later(Array(remaining.dropFirst().prefix(3))).frame(width: 120)
                        }
                    }
                }
            } else {
                Spacer(minLength: 0)
                Text(emptyTitle).font(.system(size: 18, weight: .bold))
                Text(emptySubtitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(th.fg.opacity(0.5))
                    .lineLimit(2)
                    .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(th.fg)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var emptyTitle: String {
        if !all.isEmpty { return "今天结束了" }
        if let r = t.rule(on: entry.date), r.follow == nil { return r.name + "放假" }
        return "今天没课"
    }
    private var emptySubtitle: String {
        if let n = tomorrowFirst { return "明天 \(n.timeText.prefix(5)) \(n.title)" }
        let agenda = t.agenda(on: entry.date).count
        return agenda > 0 ? "有 \(agenda) 项日程" : "明天也没有安排"
    }

    private func stateText(_ it: DayItem) -> String {
        let ongoing = !it.allDay && it.start <= nowM
        switch it.kind {
        case .exam: return (ongoing ? "正在考试" : "今天考试") + (it.tag.isEmpty ? "" : " · " + it.tag)
        case .course: return (ongoing ? "正在上课" : "下一节") + (it.periods.isEmpty ? "" : " · " + it.periods)
        default: return ongoing ? "正在进行" : "接下来"
        }
    }

    /// 主角：正在进行 / 下一件
    @ViewBuilder
    private func hero(_ it: DayItem) -> some View {
        let ongoing = !it.allDay && it.start <= nowM
        let start = at(it.start), end = at(it.end)
        VStack(alignment: .center, spacing: 3) {
            Text(stateText(it))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(th.fg.opacity(0.5))
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(it.title)
                .font(.system(size: family == .systemSmall ? 18 : 20, weight: .bold))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .widgetAccentable()
            Text(it.location)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(th.fg.opacity(0.6))
                .lineLimit(1)
            Spacer(minLength: 4)
            if ongoing, end > start {
                ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                    .progressViewStyle(.linear)
                    .tint(th.fg)
                HStack(spacing: 0) {
                    Text("还剩 ")
                    Text(end, style: .relative)
                }
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(th.fg.opacity(0.6))
            } else if !it.allDay {
                HStack(spacing: 0) {
                    Text(it.timeText.prefix(5) + " 开始 · ")
                    Text(start, style: .relative)
                    Text("后")
                }
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(th.fg.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
    }

    private func later(_ list: [DayItem]) -> some View {
        VStack(alignment: .center, spacing: 8) {
            Text("之后").font(.system(size: 10, weight: .semibold)).foregroundStyle(th.fg.opacity(0.45))
            ForEach(list) { it in
                VStack(alignment: .center, spacing: 1) {
                    Text((it.kind == .exam ? "考试 " : "") + it.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(it.timeText.prefix(5))
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(th.fg.opacity(0.5))
                }
            }
        }
    }

    private var headerText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEE"
        let s = f.string(from: entry.date)
        if let week = t.weekNumber(for: entry.date) { return s + " · 第\(week)周" }
        return s
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayWidget", provider: SimpleProvider()) {
            TodayWidgetView(entry: $0)
        }
        .configurationDisplayName("今日课程")
        .description("今天接下来的课、考试和安排，也可以放到锁屏")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - 考试倒计时（小号 / 中号）

struct ExamWidgetView: View {
    @Environment(\.widgetFamily) var family
    @Environment(\.colorScheme) private var scheme
    private var th: Theme { Theme(scheme) }
    let entry: CourseEntry

    var body: some View {
        let upcoming = entry.timetable.examList.filter { $0.end > entry.date }
        Group {
            if let first = upcoming.first {
                if family == .accessoryCircular { circle(first) }
                else if family == .systemSmall { small(first, more: upcoming.count - 1) }
                else { medium(Array(upcoming.prefix(3))) }
            } else if family == .accessoryCircular {
                ZStack { AccessoryWidgetBackground(); Image(systemName: "checkmark").font(.title3.bold()) }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.seal").font(.title2)
                    Text("没有待考的考试").font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(th.fg.opacity(0.8))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .containerBackground(for: .widget) { th.dark ? Color.black : Color.white }
        .widgetURL(URL(string: "kebiao://plan"))
    }

    private func days(_ e: Exam) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: entry.date), to: cal.startOfDay(for: e.start)).day ?? 0
    }

    private func circle(_ e: Exam) -> some View {
        let d = days(e)
        return ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: -1) {
                Text(e.name).font(.system(size: 9, weight: .semibold)).lineLimit(1).frame(width: 40)
                Text(d <= 0 ? "今天" : "\(d)").font(.system(size: d <= 0 ? 15 : 21, weight: .bold, design: .rounded)).widgetAccentable()
                if d > 0 { Text("天").font(.system(size: 8, weight: .medium)) }
            }
        }
    }

    private func small(_ e: Exam, more: Int) -> some View {
        let d = days(e)
        return VStack(alignment: .leading, spacing: 2) {
            Text("考试倒计时").font(.system(size: 11, weight: .semibold)).foregroundStyle(th.fg.opacity(0.55))
            Text(e.name).font(.system(size: 15, weight: .bold)).lineLimit(2).minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(d <= 0 ? "今天" : "\(d)")
                    .font(.system(size: d <= 0 ? 30 : 46, weight: .bold, design: .rounded).monospacedDigit())
                    .widgetAccentable()
                if d > 0 { Text("天").font(.system(size: 14, weight: .bold)) }
            }
            Text(e.start.formatted(.dateTime.month().day()) + " " + e.timeText)
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(th.fg.opacity(0.6))
            Text(e.room + (e.seat.map { " · \($0)号" } ?? ""))
                .font(.system(size: 10, weight: .medium)).lineLimit(1)
                .foregroundStyle(th.fg.opacity(0.6))
            if more > 0 {
                Text("之后还有 \(more) 场").font(.system(size: 10)).foregroundStyle(th.fg.opacity(0.45))
            }
        }
        .foregroundStyle(th.fg)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func medium(_ list: [Exam]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("考试倒计时").font(.system(size: 12, weight: .bold)).foregroundStyle(th.fg.opacity(0.6))
            ForEach(list) { e in
                let d = days(e)
                HStack(spacing: 10) {
                    Text(d <= 0 ? "今天" : "\(d)天")
                        .font(.system(size: 15, weight: .heavy).monospacedDigit())
                        .frame(width: 50, alignment: .leading)
                        .widgetAccentable()
                    VStack(alignment: .leading, spacing: 1) {
                        Text(e.name).font(.system(size: 13, weight: .bold)).lineLimit(1)
                        Text(e.start.formatted(.dateTime.month().day().weekday()) + " " + e.timeText + " @" + e.room + (e.seat.map { " · \($0)号" } ?? ""))
                            .font(.system(size: 10)).foregroundStyle(th.fg.opacity(0.6)).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(th.fg)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ExamWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ExamWidget", provider: SimpleProvider()) {
            ExamWidgetView(entry: $0)
        }
        .configurationDisplayName("考试倒计时")
        .description("下一场考试还有几天，也可以放到锁屏")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}

// MARK: - 月历日程（可交互：点日期看当天日程）

struct AgendaEntry: TimelineEntry {
    let date: Date
    let timetable: Timetable
    let monthOffset: Int
    let selectedKey: String?
}

struct AgendaProvider: TimelineProvider {
    func placeholder(in context: Context) -> AgendaEntry {
        AgendaEntry(date: .now, timetable: DefaultSchedule.sample(), monthOffset: 0, selectedKey: nil)
    }
    func getSnapshot(in context: Context, completion: @escaping (AgendaEntry) -> Void) {
        completion(AgendaEntry(date: .now, timetable: TimetableStore.load(),
                               monthOffset: AgendaWidgetState.monthOffset, selectedKey: AgendaWidgetState.selectedKey))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<AgendaEntry>) -> Void) {
        let t = TimetableStore.load()
        TimetableStore.widgetHeartbeat(t)
        let now = Date()
        let entry = AgendaEntry(date: now, timetable: t,
                                monthOffset: AgendaWidgetState.monthOffset, selectedKey: AgendaWidgetState.selectedKey)
        // 点选 15 分钟后回到今天；过了零点换日期
        let cal = Calendar.current
        let midnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
        let reset = now.addingTimeInterval(15 * 60 + 5)
        let back = AgendaEntry(date: reset, timetable: t, monthOffset: 0, selectedKey: nil)
        completion(Timeline(entries: [entry, back], policy: .after(min(midnight, reset.addingTimeInterval(3600)))))
    }
}

struct AgendaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AgendaWidget", provider: AgendaProvider()) { e in
            AgendaWidgetView(timetable: e.timetable, now: e.date,
                             monthOffset: e.monthOffset, selectedKey: e.selectedKey)
                .containerBackground(for: .widget) { CardBackground() }
                .widgetURL(URL(string: "kebiao://plan"))
        }
        .configurationDisplayName("月历日程")
        .description("点某一天，下方显示当天的考试、日程和倒计时")
        .supportedFamilies(weekFamilies)
    }
}

@main
struct CourseWidgetBundle: WidgetBundle {
    var body: some Widget {
        AgendaWidget()
        WeekWidget()
        TodayWidget()
        ExamWidget()
        FeedWidget()
        NodesWidget()
    }
}
