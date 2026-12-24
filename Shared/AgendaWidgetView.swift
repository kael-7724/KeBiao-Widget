import SwiftUI
import WidgetKit
import AppIntents

// MARK: - 小组件里点选的状态（保存在小组件自己的进程里）

enum AgendaWidgetState {
    private static let d = UserDefaults.standard
    /// 点选超过这么久没动，就回到「今天 / 本月」
    private static let ttl: TimeInterval = 15 * 60

    static func select(_ key: String) {
        d.set(key, forKey: "agendaSelected"); d.set(Date(), forKey: "agendaSelectedAt")
    }
    static func shiftMonth(_ delta: Int) {
        d.set(monthOffset + delta, forKey: "agendaMonthOffset"); d.set(Date(), forKey: "agendaMonthAt")
        d.removeObject(forKey: "agendaSelected")
    }
    static var selectedKey: String? {
        guard let at = d.object(forKey: "agendaSelectedAt") as? Date, Date().timeIntervalSince(at) < ttl else { return nil }
        return d.string(forKey: "agendaSelected")
    }
    static var monthOffset: Int {
        guard let at = d.object(forKey: "agendaMonthAt") as? Date, Date().timeIntervalSince(at) < ttl else { return 0 }
        return d.integer(forKey: "agendaMonthOffset")
    }
}

struct SelectAgendaDayIntent: AppIntent {
    static var title: LocalizedStringResource = "选择日程日期"
    static var isDiscoverable: Bool = false
    @Parameter(title: "日期") var key: String
    init() { key = "" }
    init(key: String) { self.key = key }
    func perform() async throws -> some IntentResult {
        AgendaWidgetState.select(key)
        return .result()
    }
}

struct ShiftAgendaMonthIntent: AppIntent {
    static var title: LocalizedStringResource = "切换日程月份"
    static var isDiscoverable: Bool = false
    @Parameter(title: "偏移") var delta: Int
    init() { delta = 0 }
    init(delta: Int) { self.delta = delta }
    func perform() async throws -> some IntentResult {
        AgendaWidgetState.shiftMonth(delta)
        return .result()
    }
}

// MARK: - 视图：上面月历，下面所选那天的日程 + 倒计时

struct AgendaWidgetView: View {
    let timetable: Timetable
    let now: Date
    var monthOffset: Int = 0
    var selectedKey: String? = nil

    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetFamily) private var family
    private var th: Theme { Theme(scheme) }
    private let cal = Calendar.mondayFirst

    private var monthStart: Date {
        let c = cal.dateComponents([.year, .month], from: now)
        let first = cal.date(from: c)!
        return cal.date(byAdding: .month, value: monthOffset, to: first)!
    }
    /// 除了平时的课，这天所有的事：考试、按时间的安排、日程
    private func items(on d: Date) -> [DayItem] { timetable.dayItems(on: d, courses: false) }

    private var selectedDay: Date {
        if let k = selectedKey, let d = Adjustment.date(k) { return d }
        return monthOffset == 0 ? now : monthStart
    }

    /// 月历格子：前面补空，按周一开头
    private var weeks: [[Date?]] {
        let days = cal.range(of: .day, in: .month, for: monthStart)!.count
        var cells: [Date?] = Array(repeating: nil, count: monthStart.isoWeekday - 1)
        for i in 0..<days { cells.append(cal.date(byAdding: .day, value: i, to: monthStart)) }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.height < 420
            VStack(spacing: compact ? 8 : 12) {
                month(compact: compact)
                    .frame(height: geo.size.height * (compact ? 0.62 : 0.53))
                Rectangle().fill(th.fg.opacity(0.1)).frame(height: 0.6)
                dayPanel(compact: compact)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .foregroundStyle(th.fg)
    }

    // MARK: 月历

    @ViewBuilder
    private func month(compact: Bool) -> some View {
        VStack(spacing: compact ? 2 : 4) {
            HStack {
                Text(monthStart.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: "zh_CN"))))
                    .font(.system(size: compact ? 14 : 16, weight: .bold))
                Spacer()
                Button(intent: ShiftAgendaMonthIntent(delta: -1)) {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
                        .frame(width: 30, height: 26)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("上个月")
                Button(intent: ShiftAgendaMonthIntent(delta: 1)) {
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                        .frame(width: 30, height: 26)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("下个月")
            }
            HStack(spacing: 0) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { w in
                    Text(w).font(.system(size: 10, weight: .medium))
                        .foregroundStyle(th.fg.opacity(0.4))
                        .frame(maxWidth: .infinity)
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(weeks.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 0) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, d in
                            if let d { dayCell(d, compact: compact) } else { Color.clear.frame(maxWidth: .infinity) }
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
    }

    private func dayCell(_ d: Date, compact: Bool) -> some View {
        let key = Adjustment.key(d)
        let isSel = cal.isDate(d, inSameDayAs: selectedDay)
        let isToday = cal.isDate(d, inSameDayAs: now)
        let past = cal.startOfDay(for: d) < cal.startOfDay(for: now)
        let items = self.items(on: d)
        let holiday = timetable.rule(on: d).map { $0.follow == nil } ?? false
        let size: CGFloat = compact ? 24 : 30
        return Button(intent: SelectAgendaDayIntent(key: key)) {
            VStack(spacing: 2) {
                ZStack {
                    if isSel {
                        Circle().fill(th.fg).frame(width: size, height: size).widgetAccentable()
                    } else if isToday {
                        Circle().strokeBorder(th.fg.opacity(0.6), lineWidth: 1).frame(width: size, height: size)
                    }
                    Text("\(cal.component(.day, from: d))")
                        .font(.system(size: compact ? 12 : 14, weight: isSel || isToday ? .bold : .medium, design: .rounded)
                            .monospacedDigit())
                        .foregroundStyle(isSel ? th.inverse : th.fg.opacity(past ? 0.35 : 1))
                }
                HStack(spacing: 2) {
                    if items.isEmpty && holiday {
                        Text("休").font(.system(size: 7, weight: .bold)).foregroundStyle(th.fg.opacity(past ? 0.3 : 0.5)).fixedSize()
                    }
                    ForEach(items.prefix(3)) { mark($0, past: past) }
                }
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 日期下面的记号：考试 = 短横条，截止 = 空心圈，其他 = 实心点
    @ViewBuilder
    private func mark(_ it: DayItem, past: Bool) -> some View {
        switch it.kind {
        case .exam:
            Capsule().fill(th.fg.opacity(past ? 0.3 : 1)).frame(width: 10, height: 3.5)
        case .deadline:
            Circle().strokeBorder(th.fg.opacity(past ? 0.35 : 0.85), lineWidth: 0.8).frame(width: 4, height: 4)
        default:
            Circle().fill(th.fg.opacity(past ? 0.3 : 0.75)).frame(width: 4, height: 4)
        }
    }

    // MARK: 所选那天

    @ViewBuilder
    private func dayPanel(compact: Bool) -> some View {
        let items = self.items(on: selectedDay)
        let rule = timetable.rule(on: selectedDay)
        let classes = timetable.courses(on: selectedDay).count
        let extra = rule.map { $0.follow == nil ? $0.name + "放假" : $0.name } ?? (classes > 0 ? "另有 \(classes) 门课" : "")
        let n = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: selectedDay)).day ?? 0
        let maxItems = compact ? 2 : 4
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(spacing: 0) {
                    Text(n == 0 ? "今天" : "\(abs(n))")
                        .font(.system(size: n == 0 ? (compact ? 20 : 24) : (compact ? 28 : 36), weight: .bold, design: .rounded)
                            .monospacedDigit())
                        .widgetAccentable()
                    if n != 0 {
                        Text(n > 0 ? "天后" : "天前").font(.system(size: 10, weight: .semibold)).foregroundStyle(th.fg.opacity(0.55))
                    }
                }
                .frame(minWidth: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(selectedDay.formatted(.dateTime.month().day().weekday(.wide).locale(Locale(identifier: "zh_CN"))))
                        .font(.system(size: compact ? 13 : 15, weight: .semibold))
                    Text((items.isEmpty ? "没有日程" : "\(items.count) 项") + (extra.isEmpty ? "" : " · " + extra))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(th.fg.opacity(0.5))
                }
                Spacer(minLength: 0)
            }
            ForEach(items.prefix(maxItems)) { it in
                row(it, compact: compact)
            }
            if items.count > maxItems {
                Text("还有 \(items.count - maxItems) 项，打开 App 查看")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(th.fg.opacity(0.45))
            }
        }
    }

    private func row(_ it: DayItem, compact: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let outlined = it.kind == .deadline || it.kind == .exam
        let label = it.kind == .exam ? "考试" : (it.kind == .deadline ? "截止" : it.tag)
        return HStack(spacing: 10) {
            Text(it.timeText)
                .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(th.fg.opacity(0.7))
                .frame(width: 74, alignment: .leading)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            VStack(alignment: .leading, spacing: 1) {
                Text(it.title).font(.system(size: compact ? 12 : 13, weight: .semibold)).lineLimit(1)
                if !it.location.isEmpty && !compact {
                    Text(it.location + (it.kind == .exam && !it.tag.isEmpty ? " · " + it.tag : ""))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(th.fg.opacity(0.5)).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if !label.isEmpty {
                Text(label).font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .overlay(Capsule().strokeBorder(th.fg.opacity(0.6), lineWidth: 0.8))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, compact ? 6 : 8)
        .background {
            if outlined { shape.strokeBorder(th.fg, lineWidth: 1).widgetAccentable() }
            else { shape.fill(th.blockFill) }
        }
    }
}
