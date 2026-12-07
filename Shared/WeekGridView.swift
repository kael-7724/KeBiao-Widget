import SwiftUI
import WidgetKit

/// 仿截图样式的周课表网格：左侧节次 + 时间，上方 日～六，课程色块跨节次
struct WeekGridView: View {
    let timetable: Timetable
    /// 用来决定显示哪一周、哪一天高亮
    let date: Date
    let periodRange: ClosedRange<Int>
    var highlightToday: Bool = true
    /// App 里用液态玻璃色块；小组件里用纯色
    var glassBlocks: Bool = false

    @Environment(\.widgetRenderingMode) private var renderingMode
    private let cal = Calendar.current
    private let weekdayChars = ["日", "一", "二", "三", "四", "五", "六"]

    /// 本周（周日开头）的 7 天
    private var days: [Date] {
        let wd = cal.component(.weekday, from: date) // 1 = 周日
        let sunday = cal.date(byAdding: .day, value: -(wd - 1), to: cal.startOfDay(for: date))!
        return (0..<7).map { cal.date(byAdding: .day, value: $0, to: sunday)! }
    }

    var body: some View {
        GeometryReader { geo in
            let labelW = max(38, geo.size.width * 0.115)
            let dense = geo.size.height / CGFloat(periodRange.count + 1) < 40
            let headerH = dense ? max(28, geo.size.height * 0.075) : max(34, geo.size.height * 0.13)
            let colW = (geo.size.width - labelW) / 7
            let rows = max(periodRange.count, 1)
            let rowH = (geo.size.height - headerH) / CGFloat(rows)
            let week = timetable.weekNumber(for: date)

            ZStack(alignment: .topLeading) {
                header(labelW: labelW, colW: colW, headerH: headerH, dense: dense)

                ForEach(Array(periodRange), id: \.self) { p in
                    periodLabel(p, dense: dense)
                        .frame(width: labelW, height: rowH)
                        .offset(x: 0, y: headerH + CGFloat(p - periodRange.lowerBound) * rowH)
                }

                ForEach(Array(days.enumerated()), id: \.offset) { col, day in
                    ForEach(timetable.courses(weekday: day.isoWeekday, week: week)) { c in
                        let s = max(c.startPeriod, periodRange.lowerBound)
                        let e = min(c.endPeriod, periodRange.upperBound)
                        if s <= e {
                            CourseBlock(course: c, compact: rowH < 40, tiny: rowH < 36, glass: glassBlocks,
                                        accented: renderingMode == .accented)
                                .frame(width: colW - 6, height: CGFloat(e - s + 1) * rowH - 6)
                                .offset(x: labelW + CGFloat(col) * colW + 3,
                                        y: headerH + CGFloat(s - periodRange.lowerBound) * rowH + 3)
                        }
                    }
                }

                // 考试（画在课程上面）：按实际起止时间在格子里所占的比例来定位
                ForEach(Array(days.enumerated()), id: \.offset) { col, day in
                    ForEach(timetable.exams(on: day)) { ex in
                        let r0 = rowPosition(ex.start.minutesOfDay)
                        let r1 = rowPosition(ex.end.minutesOfDay)
                        if r1 - r0 > 0.01 {
                            let h = max(CGFloat(r1 - r0) * rowH - 2, min(rowH * 0.6, 26))
                            ExamBlock(exam: ex, compact: h < 70, tiny: h < 45, accented: renderingMode == .accented)
                                .frame(width: colW - 6, height: h)
                                .offset(x: labelW + CGFloat(col) * colW + 3,
                                        y: headerH + CGFloat(r0) * rowH + 1)
                        }
                    }
                }
            }
        }
    }

    /// 把一天里的某个时刻换算成「第几行」（可以是小数）。
    /// 在某节课里面就按这一节的进度插值；落在课间就贴到下一节的上沿。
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

    @ViewBuilder
    private func header(labelW: CGFloat, colW: CGFloat, headerH: CGFloat, dense: Bool) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                Text("\(cal.component(.month, from: date))")
                Text("月")
            }
            .font(.system(size: dense ? 11 : 13, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: labelW)

            ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                let isToday = highlightToday && cal.isDateInToday(d)
                VStack(spacing: dense ? 0 : 1) {
                    Text(weekdayChars[i])
                    Text("\(cal.component(.day, from: d))")
                }
                .font(.system(size: dense ? 11 : 13, weight: isToday ? .heavy : .regular))
                .foregroundStyle(isToday ? Color.white : Color.white.opacity(0.55))
                .widgetAccentable(isToday)
                .frame(width: colW)
            }
        }
        .frame(height: headerH)
    }

    private func periodLabel(_ p: Int, dense: Bool) -> some View {
        VStack(spacing: dense ? 0 : 1) {
            Text("\(p)")
                .font(.system(size: dense ? 12 : 17, weight: .bold))
                .foregroundStyle(.white)
            if let t = timetable.period(p) {
                Text(t.start)
                if !dense { Text(t.end) }
            }
        }
        .font(.system(size: 9, weight: .medium).monospacedDigit())
        .foregroundStyle(Color.white.opacity(0.6))
    }
}

struct CourseBlock: View {
    let course: Course
    var compact: Bool = false
    /// 一块小组件放下全天 11 节时，每节很矮：只显示课名和地点
    var tiny: Bool = false
    var glass: Bool = false
    /// 小组件处于「着色 / 透明」（iOS 26 液态玻璃主屏）模式
    var accented: Bool = false

    /// 「主校区 A101」→「A101」
    private var shortLocation: String {
        let parts = course.location.split(separator: " ")
        return parts.count > 1 ? parts.dropFirst().joined(separator: " ") : course.location
    }

    var body: some View {
        let base = Color(hex: course.colorHex)
        ZStack(alignment: .top) {
            if glass {
                Color.clear.glassCard(cornerRadius: 10, tint: base.opacity(0.75), interactive: true)
            } else if accented {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.22))
                    .widgetAccentable()
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(base)
            }
            Capsule()
                .fill(Color.white.opacity(0.25))
                .frame(height: tiny ? 2 : 3)
                .padding(.horizontal, 5)
                .padding(.top, tiny ? 3 : 4)
            VStack(spacing: tiny ? 1 : 2) {
                Text(course.name)
                    .font(.system(size: tiny ? 9 : (compact ? 10 : 12), weight: .bold))
                if !tiny && !course.teacher.isEmpty {
                    Text(course.teacher)
                        .font(.system(size: compact ? 9 : 11, weight: .semibold))
                }
                if !course.location.isEmpty {
                    Text("@" + (tiny ? shortLocation : course.location))
                        .font(.system(size: tiny ? 8 : (compact ? 9 : 11), weight: .semibold))
                }
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .minimumScaleFactor(tiny ? 0.5 : 0.6)
            .padding(.horizontal, 2)
            .padding(.top, tiny ? 6 : 10)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// 小组件卡片背景（和截图一样的深灰）。在 iOS 26 透明/着色模式下系统会自动换成玻璃。
struct CardBackground: View {
    var body: some View {
        LinearGradient(colors: [Color(white: 0.13), Color(white: 0.07)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}


/// 考试色块：黑白反色，一眼和普通课区分开
struct ExamBlock: View {
    let exam: Exam
    var compact: Bool = false
    var tiny: Bool = false
    var accented: Bool = false

    var body: some View {
        let fg: Color = accented ? .white : .black
        ZStack {
            if accented {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.4)).widgetAccentable()
            } else {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white)
            }
            VStack(spacing: 2) {
                Text("考试")
                    .font(.system(size: compact ? 8 : 9, weight: .heavy))
                    .foregroundStyle(accented ? Color.black : Color.white)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(fg, in: Capsule())
                Text(exam.name).font(.system(size: compact ? 10 : 12, weight: .bold))
                Text(exam.timeText).font(.system(size: compact ? 8 : 10, weight: .semibold).monospacedDigit())
                if !tiny && !exam.location.isEmpty {
                    Text("@" + exam.location).font(.system(size: compact ? 8 : 10, weight: .semibold))
                }
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(fg)
            .minimumScaleFactor(0.55)
            .padding(3)
        }
    }
}
