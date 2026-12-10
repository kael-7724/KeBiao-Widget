import SwiftUI
import WidgetKit

/// 周课表网格：左侧节次，上方星期，课程色块跨节次。
/// 设计原则：黑白为主；没有周末课就只显示周一到周五；
/// 上完的课变暗；正在上的课反色；考试用描边。跟随系统浅色 / 深色。
struct WeekGridView: View {
    let timetable: Timetable
    /// 显示哪一周
    let date: Date
    let periodRange: ClosedRange<Int>
    var highlightToday: Bool = true
    /// App 里用液态玻璃色块；小组件里用纯色
    var glassBlocks: Bool = false
    /// App 里格子够大，可以多显示老师
    var showTeacher: Bool = false
    /// 「现在」：判断哪些课上完了、哪节正在上（小组件里传时间线的时刻）
    var now: Date = Date()

    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.colorScheme) private var scheme
    private var th: Theme { Theme(scheme) }
    private let cal = Calendar.current
    private let weekdayChars = ["", "一", "二", "三", "四", "五", "六", "日"]

    private var week: Int? { timetable.weekNumber(for: date) }

    private var monday: Date {
        let d = cal.startOfDay(for: date)
        return cal.date(byAdding: .day, value: -(d.isoWeekday - 1), to: d)!
    }

    /// 本周周末有没有课或考试；没有就只显示周一到周五
    private var showWeekend: Bool {
        for wd in [6, 7] {
            let day = cal.date(byAdding: .day, value: wd - 1, to: monday)!
            if !timetable.courses(on: day).isEmpty { return true }
            if !timetable.exams(on: day).isEmpty || !timetable.events(on: day).isEmpty { return true }
        }
        return false
    }

    private var days: [Date] {
        (0..<(showWeekend ? 7 : 5)).map { cal.date(byAdding: .day, value: $0, to: monday)! }
    }

    var body: some View {
        GeometryReader { geo in
            let cols = CGFloat(days.count)
            let labelW = max(36, geo.size.width * 0.105)
            let dense = geo.size.height / CGFloat(periodRange.count + 1) < 40
            let headerH = dense ? max(30, geo.size.height * 0.075) : max(36, geo.size.height * 0.12)
            let gridW = geo.size.width - labelW - 6
            let colW = gridW / cols
            let rowH = (geo.size.height - headerH - 4) / CGFloat(max(periodRange.count, 1))
            let gap: CGFloat = dense ? 2 : 3
            let radius: CGFloat = rowH < 36 ? 7 : 10

            ZStack(alignment: .topLeading) {
                header(labelW: labelW, colW: colW, headerH: headerH, dense: dense)

                ForEach(Array(periodRange), id: \.self) { p in
                    periodLabel(p, dense: dense)
                        .padding(.top, gap + 1)
                        .frame(width: labelW, height: rowH, alignment: .top)
                        .offset(x: 0, y: headerH + CGFloat(p - periodRange.lowerBound) * rowH)
                }

                // 课程、按时间的安排、考试放在一起排版：同一时间段重叠的并排显示，不叠在一起
                ForEach(Array(days.enumerated()), id: \.offset) { col, day in
                    ForEach(layout(for: day)) { it in
                        let laneW = (colW - gap * 2) / CGFloat(it.lanes)
                        let x = labelW + CGFloat(col) * colW + gap + CGFloat(it.lane) * laneW
                        let isCourse: Bool = { if case .course = it.kind { return true }; return false }()
                        let y = headerH + CGFloat(it.r0) * rowH + (isCourse ? gap : 1)
                        let h = max(CGFloat(it.r1 - it.r0) * rowH - (isCourse ? gap * 2 : 2), min(rowH * 0.6, 26))
                        let w = laneW - (it.lanes > 1 && it.lane < it.lanes - 1 ? 2 : 0)
                        Group {
                            switch it.kind {
                            case .course(let c):
                                CourseBlock(course: c,
                                            state: state(of: c, on: day),
                                            colorful: timetable.colorful ?? false,
                                            compact: rowH < 40 || it.lanes > 1, tiny: rowH < 36,
                                            showTeacher: showTeacher && rowH >= 44 && it.lanes == 1,
                                            glass: glassBlocks,
                                            accented: renderingMode == .accented,
                                            radius: radius, narrow: it.lanes > 1)
                            case .event(let ev):
                                EventBlock(event: ev, compact: h < 70 || it.lanes > 1, tiny: h < 45,
                                           state: ev.end <= now ? .past : (ev.start <= now ? .ongoing : .upcoming),
                                           accented: renderingMode == .accented, radius: radius, narrow: it.lanes > 1)
                            case .exam(let ex):
                                ExamBlock(exam: ex, compact: h < 70 || it.lanes > 1, tiny: h < 45,
                                          past: ex.end < now, accented: renderingMode == .accented, radius: radius,
                                          narrow: it.lanes > 1)
                            }
                        }
                        .frame(width: w, height: h)
                        .offset(x: x, y: y)
                    }
                }
            }
        }
    }

    // MARK: 重叠排版

    struct LaidOut: Identifiable {
        enum Kind { case course(Course), event(Exam), exam(Exam) }
        let id: String
        let kind: Kind
        /// 起止位置（以「行」为单位，可以是小数）
        let r0: Double
        let r1: Double
        var lane = 0
        var lanes = 1
    }

    /// 某一天的所有色块，按时间重叠情况分配并排的「车道」
    private func layout(for day: Date) -> [LaidOut] {
        var items: [LaidOut] = []
        for c in timetable.courses(on: day) {
            let s = max(c.startPeriod, periodRange.lowerBound)
            let e = min(c.endPeriod, periodRange.upperBound)
            guard s <= e else { continue }
            items.append(LaidOut(id: "c-\(c.id)", kind: .course(c),
                                 r0: Double(s - periodRange.lowerBound),
                                 r1: Double(e - periodRange.lowerBound + 1)))
        }
        for ev in timetable.events(on: day) {
            let r0 = rowPosition(ev.start.minutesOfDay), r1 = rowPosition(ev.end.minutesOfDay)
            if r1 - r0 > 0.01 { items.append(LaidOut(id: "e-\(ev.id)", kind: .event(ev), r0: r0, r1: r1)) }
        }
        for ex in timetable.exams(on: day) {
            let r0 = rowPosition(ex.start.minutesOfDay), r1 = rowPosition(ex.end.minutesOfDay)
            if r1 - r0 > 0.01 { items.append(LaidOut(id: "x-\(ex.id)", kind: .exam(ex), r0: r0, r1: r1)) }
        }
        items.sort { $0.r0 != $1.r0 ? $0.r0 < $1.r0 : $0.r1 > $1.r1 }

        // 把互相（连锁）重叠的分成一组，组内贪心分配车道
        var result: [LaidOut] = []
        var group: [LaidOut] = []
        var laneEnds: [Double] = []
        var groupEnd = -1.0
        func flush() {
            let n = max(laneEnds.count, 1)
            for var g in group { g.lanes = n; result.append(g) }
            group = []; laneEnds = []
        }
        let eps = 0.02
        for var it in items {
            if !group.isEmpty && it.r0 >= groupEnd - eps { flush(); groupEnd = -1 }
            if let free = laneEnds.firstIndex(where: { $0 <= it.r0 + eps }) {
                it.lane = free; laneEnds[free] = it.r1
            } else {
                it.lane = laneEnds.count; laneEnds.append(it.r1)
            }
            groupEnd = max(groupEnd, it.r1)
            group.append(it)
        }
        flush()
        return result
    }

    // MARK: 状态

    private func state(of c: Course, on day: Date) -> CourseBlock.State {
        let today = cal.startOfDay(for: self.now)
        let d = cal.startOfDay(for: day)
        if d < today { return .past }
        if d > today { return .upcoming }
        let now = self.now.minutesOfDay
        let s = timetable.period(c.startPeriod)?.startMinutes ?? 0
        let e = timetable.period(c.endPeriod)?.endMinutes ?? 0
        if e <= now { return .past }
        if s <= now { return .ongoing }
        return .upcoming
    }

    /// 把一天里的某个时刻换算成「第几行」（可以是小数）
    private func rowPosition(_ minute: Int) -> Double {
        let ps = periodRange.compactMap { timetable.period($0) }.sorted { $0.index < $1.index }
        for p in ps {
            let row = Double(p.index - periodRange.lowerBound)
            if minute < p.startMinutes { return row }
            if minute <= p.endMinutes {
                let len = Double(max(p.endMinutes - p.startMinutes, 1))
                return row + Double(minute - p.startMinutes) / len
            }
        }
        return Double(periodRange.count)
    }

    // MARK: 表头 / 节次

    @ViewBuilder
    private func header(labelW: CGFloat, colW: CGFloat, headerH: CGFloat, dense: Bool) -> some View {
        HStack(spacing: 0) {
            Group {
                if let w = week, w > 0 {
                    VStack(spacing: -1) {
                        Text("第").font(.system(size: 9, weight: .medium)).foregroundStyle(th.fg.opacity(0.45))
                        Text("\(w)").font(.system(size: dense ? 15 : 18, weight: .bold, design: .rounded).monospacedDigit())
                        Text("周").font(.system(size: 9, weight: .medium)).foregroundStyle(th.fg.opacity(0.45))
                    }
                } else {
                    VStack(spacing: -1) {
                        Text("\(cal.component(.month, from: date))")
                            .font(.system(size: dense ? 15 : 18, weight: .bold, design: .rounded).monospacedDigit())
                        Text("月").font(.system(size: 9, weight: .medium)).foregroundStyle(th.fg.opacity(0.45))
                    }
                }
            }
            .foregroundStyle(th.fg)
            .frame(width: labelW)

            ForEach(Array(days.enumerated()), id: \.offset) { _, d in
                let isToday = false
                VStack(spacing: dense ? 0 : 2) {
                    Text(weekdayChars[d.isoWeekday])
                        .font(.system(size: dense ? 11 : 12, weight: isToday ? .bold : .medium))
                    Text("\(cal.component(.day, from: d))")
                        .font(.system(size: dense ? 10 : 11, weight: isToday ? .bold : .regular, design: .rounded)
                            .monospacedDigit())
                }
                .foregroundStyle(th.fg.opacity(0.55))
                .widgetAccentable(isToday)
                .frame(width: colW)
            }
        }
        .frame(height: headerH)
    }

    /// 左侧只放时间：开始时间和格子上沿对齐，结束时间更淡；格子太矮就只留开始时间
    @ViewBuilder
    private func periodLabel(_ p: Int, dense: Bool) -> some View {
        if let t = timetable.period(p), t.startMinutes > 0 {
            VStack(spacing: 1) {
                Text(t.start)
                    .font(.system(size: dense ? 9.5 : 10.5, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(th.fg.opacity(0.7))
                if !dense {
                    Text(t.end)
                        .font(.system(size: 8.5, weight: .medium, design: .rounded).monospacedDigit())
                        .foregroundStyle(th.fg.opacity(0.3))
                }
            }
        }
    }
}

struct CourseBlock: View {
    enum State { case past, ongoing, upcoming }

    let course: Course
    var state: State = .upcoming
    var colorful: Bool = false
    var compact: Bool = false
    /// 一块小组件放下全天 11 节时，每节很矮：只显示课名和教室
    var tiny: Bool = false
    var showTeacher: Bool = false
    var glass: Bool = false
    /// 小组件处于「着色 / 透明」（iOS 26 液态玻璃主屏）模式
    var accented: Bool = false
    var radius: CGFloat = 10
    /// 和别的日程并排、只有半格宽：只显示名字，竖着排
    var narrow: Bool = false

    /// 「主校区 A101」→「A101」
    private var room: String {
        let parts = course.location.split(separator: " ")
        return parts.count > 1 ? parts.dropFirst().joined(separator: " ") : course.location
    }

    @Environment(\.colorScheme) private var scheme
    private var th: Theme { Theme(scheme) }

    private var ongoing: Bool { state == .ongoing && !accented }

    private var fill: Color {
        if ongoing { return th.fg }
        if colorful { return Color(hex: course.colorHex).opacity(th.dark ? 0.5 : 0.28) }
        return th.blockFill
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let fg: Color = ongoing ? th.inverse : th.fg
        ZStack(alignment: .center) {
            if glass {
                Color.clear.glassCard(cornerRadius: radius,
                                      tint: ongoing ? .white : (colorful ? Color(hex: course.colorHex).opacity(0.5) : nil),
                                      interactive: true)
            } else if accented {
                shape.fill(Color.white.opacity(state == .ongoing ? 0.4 : 0.18)).widgetAccentable()
            } else {
                shape.fill(fill)
                shape.strokeBorder(th.fg.opacity(ongoing ? 0 : 0.06), lineWidth: 0.5)
            }

            if narrow {
                narrowName(course.name, fg: fg)
            } else {
            VStack(alignment: .center, spacing: tiny ? 0 : 2) {
                Text(course.name)
                    .font(.system(size: tiny ? 9 : (compact ? 10 : 11.5), weight: .semibold))
                    .lineLimit(tiny ? 2 : 3)
                if !course.location.isEmpty {
                    Text(room)
                        .font(.system(size: tiny ? 8 : (compact ? 8.5 : 9.5), weight: .medium))
                        .foregroundStyle(fg.opacity(0.6))
                        .lineLimit(2)
                }
                if showTeacher && !tiny && !course.teacher.isEmpty {
                    Text(course.teacher)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(fg.opacity(0.45))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(fg)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(tiny ? 0.5 : 0.6)
            .padding(.horizontal, tiny ? 3 : 4)
            .padding(.vertical, tiny ? 3 : 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if course.adjusted == true {
                Text("调")
                    .font(.system(size: 7.5, weight: .heavy))
                    .foregroundStyle(ongoing ? th.fg : th.inverse)
                    .frame(width: 12, height: 12)
                    .background(ongoing ? th.inverse : th.fg, in: Circle())
                    .padding(3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        }
        .opacity(state == .past ? 0.4 : 1)
    }
}

/// 考试：白色细描边 + 透明底，和课程的实心块区分开
struct ExamBlock: View {
    let exam: Exam
    var compact: Bool = false
    var tiny: Bool = false
    var past: Bool = false
    var accented: Bool = false
    var radius: CGFloat = 10
    /// 和别的日程并排、只有半格宽：只显示名字，竖着排
    var narrow: Bool = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let th = Theme(scheme)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack(alignment: .center) {
            shape.fill(accented ? Color.clear : th.cardTop)
            shape.strokeBorder(th.fg, lineWidth: 1.2).widgetAccentable()
            if narrow {
                narrowName(exam.name, fg: th.fg)
            } else {
            VStack(alignment: .center, spacing: tiny ? 0 : 2) {
                Text("考试")
                    .font(.system(size: compact ? 7.5 : 8.5, weight: .heavy))
                    .tracking(1)
                    .foregroundStyle(th.fg.opacity(0.55))
                Text(exam.name)
                    .font(.system(size: compact ? 10 : 11.5, weight: .semibold))
                    .lineLimit(2)
                Text(exam.timeText)
                    .font(.system(size: compact ? 8 : 9.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(th.fg.opacity(0.65))
                if !tiny && !exam.location.isEmpty {
                    Text(exam.location.split(separator: " ").last.map(String.init) ?? exam.location)
                        .font(.system(size: compact ? 8 : 9.5, weight: .medium))
                        .foregroundStyle(th.fg.opacity(0.55))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(th.fg)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.55)
            .padding(.horizontal, 4)
            .padding(.vertical, tiny ? 3 : 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .opacity(past ? 0.4 : 1)
    }
}

/// 按具体时间的安排：样式和课程一样（实心），多一行时间
struct EventBlock: View {
    let event: Exam
    var compact: Bool = false
    var tiny: Bool = false
    var state: CourseBlock.State = .upcoming
    var accented: Bool = false
    var radius: CGFloat = 10
    /// 和别的日程并排、只有半格宽：只显示名字，竖着排
    var narrow: Bool = false

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let th = Theme(scheme)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let ongoing = state == .ongoing && !accented
        let fg: Color = ongoing ? th.inverse : th.fg
        ZStack(alignment: .center) {
            if accented {
                shape.fill(Color.white.opacity(state == .ongoing ? 0.4 : 0.18)).widgetAccentable()
            } else {
                shape.fill(ongoing ? th.fg : th.blockFill)
                shape.strokeBorder(th.fg.opacity(ongoing ? 0 : 0.06), lineWidth: 0.5)
            }
            if narrow {
                narrowName(event.name, fg: fg)
            } else {
            VStack(alignment: .center, spacing: tiny ? 0 : 2) {
                Text(event.name)
                    .font(.system(size: tiny ? 9 : (compact ? 10 : 11.5), weight: .semibold))
                    .lineLimit(tiny ? 2 : 3)
                Text(event.timeText)
                    .font(.system(size: tiny ? 8 : (compact ? 8.5 : 9.5), weight: .medium).monospacedDigit())
                    .foregroundStyle(fg.opacity(0.6))
                if !tiny && !event.location.isEmpty {
                    Text(event.location)
                        .font(.system(size: compact ? 8.5 : 9.5, weight: .medium))
                        .foregroundStyle(fg.opacity(0.6))
                        .lineLimit(2)
                }
            }
            .foregroundStyle(fg)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(tiny ? 0.5 : 0.6)
            .padding(.horizontal, tiny ? 3 : 4)
            .padding(.vertical, tiny ? 3 : 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .opacity(state == .past ? 0.4 : 1)
    }
}

/// 并排的窄色块：只放名字，一列竖排，字放不下就缩小
@ViewBuilder
func narrowName(_ name: String, fg: Color) -> some View {
    Text(name)
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(fg)
        .multilineTextAlignment(.center)
        .lineLimit(12)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 2)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
}

/// 浅色 / 深色两套配色：深色 = 黑底白字，浅色 = 白底黑字
struct Theme {
    let dark: Bool
    init(_ scheme: ColorScheme) { dark = scheme == .dark }

    /// 主文字色
    var fg: Color { dark ? .white : .black }
    /// 反色（正在上的课里的文字）
    var inverse: Color { dark ? .black : .white }
    /// 普通课程色块
    var blockFill: Color { dark ? Color.white.opacity(0.13) : Color.black.opacity(0.06) }
    var cardTop: Color { dark ? Color(white: 0.11) : .white }
    var cardBottom: Color { dark ? Color(white: 0.05) : Color(white: 0.965) }
}

/// 小组件卡片背景：跟随系统，深色为黑、浅色为白。iOS 26 透明/着色模式下系统会自动换成玻璃。
struct CardBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let th = Theme(scheme)
        LinearGradient(colors: [th.cardTop, th.cardBottom], startPoint: .top, endPoint: .bottom)
    }
}
