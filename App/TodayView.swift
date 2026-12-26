import SwiftUI

/// 今天：课、考试、安排、日程排成一条时间线
struct TodayView: View {
    @EnvironmentObject var model: TimetableModel
    var goto: (String) -> Void
    @State private var showSync = false
    @State private var hit: GridHit?
    @State private var editing: ItemDraft?

    private let cal = Calendar.current

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { ctx in
                let now = ctx.date
                ScrollView {
                    VStack(spacing: 14) {
                        header(now)
                        JWNewsCard()
                        if model.timetable.terms.allSatisfy({ $0.courses.isEmpty }) { syncButton }
                        else { JWCheckRow { showSync = true } }
                        dayList(now, now: now)
                        exams(now)
                        let tomorrow = cal.date(byAdding: .day, value: 1, to: now)!
                        SectionTitle("明天" + holidaySuffix(tomorrow))
                        dayList(tomorrow, now: now)
                        FeedTodaySection(now: now) { goto("feed") }
                        notices
                    }
                    .padding()
                    .padding(.bottom, 40)
                }
                .refreshable {
                    async let feed: Void = FeedModel.shared.load()
                    await model.checkJWNow()
                    await feed
                }
            }
            .background(AppBackground())
            .navigationTitle("今天")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSync = true } label: { Image(systemName: "arrow.triangle.2.circlepath") }
                        .accessibilityLabel("同步教务")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editing = ItemDraft(day: Date()) } label: { Image(systemName: "plus") }
                        .accessibilityLabel("添加日程")
                }
            }
            .modifier(SettingsButton())
            .fullScreenCover(isPresented: $showSync) { WebImportView().environmentObject(model) }
            .sheet(item: $hit) { DetailSheet(hit: $0).environmentObject(model) }
            .sheet(item: $editing) { ItemEditor(draft: $0).environmentObject(model) }
        }
    }

    private func holidaySuffix(_ d: Date) -> String {
        guard let r = model.timetable.rule(on: d) else { return "" }
        return r.follow == nil ? " · \(r.name)放假" : " · \(r.name)"
    }

    private func header(_ now: Date) -> some View {
        let t = model.timetable
        let week = t.weekNumber(for: now)
        return HStack(alignment: .firstTextBaseline) {
            Text(now.cnDay).font(.title2.bold())
            Spacer()
            Text((week.map { "第 \($0) 周" } ?? (t.terms.contains { $0.start != nil } ? "假期" : "")) + holidaySuffix(now))
                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
        }
    }

    private var syncButton: some View {
        VStack(spacing: 10) {
            Text("还没有课表").font(.headline)
            Text("登录学校教务系统后，课表、考试、成绩可以一次取回来。").font(.footnote).foregroundStyle(.secondary)
            Button { showSync = true } label: { Text("从教务系统同步").frame(maxWidth: .infinity) }
                .glassButtonStyle(prominent: true).controlSize(.large)
        }
        .multilineTextAlignment(.center)
        .padding(18).glassCard(cornerRadius: 24)
    }

    // MARK: 某一天的时间线

    @ViewBuilder
    private func dayList(_ day: Date, now: Date) -> some View {
        let items = model.timetable.dayItems(on: day)
        let isToday = cal.isDate(day, inSameDayAs: now)
        if items.isEmpty {
            Text(isToday ? "今天没有安排" : "没有安排")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 56)
                .glassCard(cornerRadius: 20)
        } else {
            let m = now.minutesOfDay
            let next = isToday ? items.first { !$0.allDay && $0.kind != .deadline && $0.end > m }?.id : nil
            VStack(spacing: 8) {
                ForEach(items) { it in
                    row(it, past: isToday && !it.allDay && it.end <= m && (it.kind != .deadline || it.start <= m),
                        hero: it.id == next, minute: m)
                        .onTapGesture { open(it, day: day) }
                }
            }
        }
    }

    private func row(_ it: DayItem, past: Bool, hero: Bool, minute: Int) -> some View {
        let ongoing = hero && it.start <= minute
        return HStack(spacing: 14) {
            VStack(spacing: 1) {
                if it.allDay { Text("全天").font(.subheadline.weight(.semibold)) }
                else {
                    Text(it.timeText.prefix(5)).font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                    if it.end > it.start {
                        Text(it.timeText.suffix(5)).font(.caption.monospacedDigit()).opacity(0.5)
                    }
                }
            }
            .frame(width: 52)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(it.title).font(.body.weight(.semibold)).lineLimit(2)
                    if let b = badge(it) {
                        Text(b).font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                            .overlay(Capsule().strokeBorder(lineWidth: 1)).fixedSize()
                    }
                }
                let sub = [it.periods, it.location, it.kind == .exam ? it.tag : ""].filter { !$0.isEmpty }.joined(separator: " · ")
                if !sub.isEmpty { Text(sub).font(.caption).opacity(0.6) }
                if hero {
                    Text(ongoing ? "正在进行，还剩 \(span(it.end - minute))" : "\(span(it.start - minute))后开始")
                        .font(.caption.weight(.semibold)).opacity(0.75)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .foregroundStyle(hero ? Color.inverse : Color.primary)
        .background { if hero { RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.primary) } }
        .modifier(CardIf(on: !hero))
        .contentShape(Rectangle())
        .opacity(past ? 0.4 : 1)
    }

    private func badge(_ it: DayItem) -> String? {
        switch it.kind {
        case .exam: return "考试"
        case .deadline: return "截止"
        case .course: return it.adjusted ? "调" : nil
        default: return it.tag.isEmpty ? nil : it.tag
        }
    }
    private func span(_ m: Int) -> String {
        let m = max(m, 1)
        return m < 60 ? "\(m) 分钟" : (m % 60 == 0 ? "\(m / 60) 小时" : "\(m / 60) 小时 \(m % 60) 分钟")
    }

    private func open(_ it: DayItem, day: Date) {
        let t = model.timetable
        let raw = String(it.id.dropFirst(2))
        switch it.kind {
        case .course: if let c = t.courses(on: day).first(where: { $0.id.uuidString == raw }) { hit = GridHit(day: day, course: c) }
        case .exam: if let e = t.exams?.first(where: { $0.id.uuidString == raw }) { hit = GridHit(day: day, exam: e) }
        case .event: if let e = t.events?.first(where: { $0.id.uuidString == raw }) { hit = GridHit(day: day, event: e) }
        case .agenda, .deadline: if let a = t.agenda?.first(where: { $0.id.uuidString == raw }) { editing = ItemDraft(agenda: a) }
        }
    }

    // MARK: 近期考试、调课通知

    @ViewBuilder private func exams(_ now: Date) -> some View {
        let list = model.timetable.examList.filter { $0.end > now && !cal.isDate($0.start, inSameDayAs: now) && $0.daysLeft <= 30 }
        if !list.isEmpty {
            SectionTitle("近期考试")
            ForEach(list.prefix(3)) { e in
                ExamRow(exam: e).onTapGesture { hit = GridHit(day: e.start, exam: e) }
            }
        }
    }

    @ViewBuilder private var notices: some View {
        let cut = Adjustment.key(cal.date(byAdding: .day, value: -14, to: Date())!)
        let list = (model.timetable.notices ?? []).filter { $0.time >= cut }
        if !list.isEmpty {
            SectionTitle("最近的调课通知")
            ForEach(list.prefix(3)) { NoticeRow(notice: $0) }
        }
    }
}

struct CardIf: ViewModifier {
    let on: Bool
    var radius: CGFloat = 20
    func body(content: Content) -> some View {
        if on { content.glassCard(cornerRadius: radius) } else { content }
    }
}

struct ExamRow: View {
    let exam: Exam
    var body: some View {
        let past = exam.end < Date()
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(past ? "已考" : (exam.daysLeft <= 0 ? "今天" : "\(exam.daysLeft)"))
                    .font(.system(size: past || exam.daysLeft <= 0 ? 15 : 28, weight: .bold, design: .rounded).monospacedDigit())
                if !past && exam.daysLeft > 0 { Text("天后").font(.caption2.weight(.semibold)).opacity(0.6) }
            }
            .frame(width: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(exam.name).font(.body.weight(.semibold))
                Text(exam.start.cnDay + "  " + exam.timeText).font(.caption).foregroundStyle(.secondary)
                Text([exam.location, exam.seat.map { "座位 \($0)" }, exam.mode].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .glassCard(cornerRadius: 20)
        .contentShape(Rectangle())
        .opacity(past ? 0.45 : 1)
    }
}

struct NoticeRow: View {
    let notice: Notice
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(notice.time.prefix(16)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Text(notice.shortText).font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassCard(cornerRadius: 18)
    }
}
