import SwiftUI

/// 日程：考试 + 日程，按倒计时排
struct PlanView: View {
    @EnvironmentObject var model: TimetableModel
    @State private var editing: ItemDraft?
    @State private var hit: GridHit?
    @State private var showPast = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    agendaSection
                    examSection
                }
                .padding()
                .padding(.bottom, 40)
            }
            .background(AppBackground())
            .navigationTitle("日程")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editing = ItemDraft(day: Date()) } label: { Image(systemName: "plus") }.accessibilityLabel("添加日程")
                }
            }
            .modifier(SettingsButton())
            .sheet(item: $editing) { ItemEditor(draft: $0).environmentObject(model) }
            .sheet(item: $hit) { DetailSheet(hit: $0).environmentObject(model) }
        }
    }

    /// 倒计时卡片，最近的一条反色高亮
    @ViewBuilder private var agendaSection: some View {
        let list = model.timetable.upcomingAgenda
        if list.isEmpty {
            VStack(spacing: 8) {
                Text("没有要做的日程").font(.headline)
                Text("点右上角 + 添加，或者用快捷指令截图让 AI 识别。").font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).padding(22).glassCard(cornerRadius: 22)
        }
        ForEach(Array(list.prefix(50).enumerated()), id: \.element.id) { i, it in
            let n = it.daysFrom(Date())
            let hero = i == 0
            HStack(spacing: 14) {
                VStack(spacing: 0) {
                    Text(n == 0 ? "今天" : "\(n)")
                        .font(.system(size: n == 0 ? 20 : (hero ? 38 : 28), weight: .bold, design: .rounded).monospacedDigit())
                    if n > 0 { Text(it.isDeadline ? "天截止" : "天后").font(.caption2.weight(.semibold)).opacity(0.6) }
                }
                .frame(width: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(it.kind).font(.caption2.weight(.bold)).opacity(0.5)
                    Text(it.title).font(.body.weight(.semibold))
                    Text((it.day?.cnDay ?? it.date) + "  " + it.timeText + (it.location.isEmpty ? "" : " · " + it.location))
                        .font(.caption).opacity(0.6)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .foregroundStyle(hero ? Color.inverse : Color.primary)
            .background {
                let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
                if hero { shape.fill(Color.primary) }
                else if it.isDeadline { shape.strokeBorder(Color.primary, lineWidth: 1.2) }
                else { shape.fill(Color.primary.opacity(0.08)) }
            }
            .contentShape(Rectangle())
            .onTapGesture { editing = ItemDraft(agenda: it) }
            .contextMenu {
                Button("删除", role: .destructive) { model.change("已删除「\(it.title)」") { $0.agenda?.removeAll { $0.id == it.id } } }
            }
        }
    }

    @ViewBuilder private var examSection: some View {
        let all = model.timetable.examList
        let up = all.filter { $0.end > Date() }, past = all.filter { $0.end <= Date() }
        if !all.isEmpty {
            SectionTitle("考试安排").padding(.top, 10)
            if up.isEmpty { Text("没有待考的考试").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(up) { e in ExamRow(exam: e).onTapGesture { hit = GridHit(day: e.start, exam: e) } }
            if !past.isEmpty {
                Button(showPast ? "收起已考完的" : "显示已考完的 \(past.count) 场") { withAnimation { showPast.toggle() } }
                    .font(.subheadline).padding(.top, 4)
                if showPast { ForEach(past) { e in ExamRow(exam: e).onTapGesture { hit = GridHit(day: e.start, exam: e) } } }
            }
        }
    }
}

/// 日程、考试、按时间的安排共用一个编辑页
struct ItemDraft: Identifiable {
    var id = UUID()
    var isNew = true
    /// 活动 / 截止 / 提醒 / 考试 / 课表安排
    var kind = "活动"
    var title = ""
    var day: Date
    var allDay = false
    var start: Date
    var end: Date
    var hasEnd = true
    var location = ""
    var note = ""
    var seat = ""
    var original: Exam?

    static let kinds = ["活动", "截止", "提醒", "考试", "课表安排"]

    init(day: Date) {
        let cal = Calendar.current
        self.day = day
        let h = min(cal.component(.hour, from: Date()) + 1, 22)
        start = cal.date(bySettingHour: h, minute: 0, second: 0, of: day) ?? day
        end = start.addingTimeInterval(3600)
    }
    init(agenda a: AgendaItem) {
        self.init(day: a.day ?? Date())
        id = a.id; isNew = false; kind = ItemDraft.kinds.contains(a.kind) ? a.kind : "活动"; title = a.title
        location = a.location; note = a.note; allDay = a.start == nil
        func at(_ s: String) -> Date { Calendar.current.date(byAdding: .minute, value: PeriodTime.minutes(s), to: Calendar.current.startOfDay(for: day)) ?? day }
        if let s = a.start { start = at(s); end = a.end.map(at) ?? start.addingTimeInterval(3600); hasEnd = a.end != nil }
    }
    init(exam e: Exam) { self.init(day: e.start); fill(e); kind = "考试" }
    init(event e: Exam) { self.init(day: e.start); fill(e); kind = "课表安排" }
    private mutating func fill(_ e: Exam) {
        id = e.id; isNew = false; title = e.name; start = e.start; end = e.end; location = e.location; seat = e.seat ?? ""; original = e
    }

    /// 把「日期」和「时间」合起来
    private func combine(_ time: Date) -> Date {
        Calendar.current.date(byAdding: .minute, value: time.minutesOfDay, to: Calendar.current.startOfDay(for: day)) ?? time
    }

    func save(to t: inout Timetable) {
        t.agenda?.removeAll { $0.id == id }
        t.exams?.removeAll { $0.id == id }
        t.events?.removeAll { $0.id == id }
        let name = title.trimmingCharacters(in: .whitespaces)
        let s = combine(start), e0 = combine(end), e = e0 > s ? e0 : s.addingTimeInterval(3600)
        if kind == "考试" || kind == "课表安排" {
            var x = original ?? Exam(name: name, start: s, end: e, location: location, kind: kind == "考试" ? "" : "安排")
            x.name = name; x.start = s; x.end = e; x.location = location
            x.seat = seat.isEmpty ? nil : seat
            if kind == "考试" { t.exams = (t.exams ?? []) + [x] } else { t.events = (t.events ?? []) + [x] }
        } else {
            func hm(_ d: Date) -> String { String(format: "%02d:%02d", d.minutesOfDay / 60, d.minutesOfDay % 60) }
            t.agenda = (t.agenda ?? []) + [AgendaItem(id: id, title: name, date: Adjustment.key(day), start: allDay ? nil : hm(start),
                                                      end: allDay || kind == "截止" || !hasEnd || end <= start ? nil : hm(end),
                                                      kind: kind, location: location, note: note)]
        }
    }
}

struct ItemEditor: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    @State var draft: ItemDraft
    var onDone: () -> Void = {}

    init(draft: ItemDraft, onDone: @escaping () -> Void = {}) {
        _draft = State(initialValue: draft); self.onDone = onDone
    }

    private var timed: Bool { draft.kind == "考试" || draft.kind == "课表安排" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名称", text: $draft.title)
                    Picker("类型", selection: $draft.kind) { ForEach(ItemDraft.kinds, id: \.self) { Text($0) } }
                } footer: {
                    Text(timed ? "会画在课表上。" : "显示在日程和月历小组件里，不会画在课表上。")
                }
                Section {
                    DatePicker("日期", selection: $draft.day, displayedComponents: .date)
                    if !timed { Toggle("全天", isOn: $draft.allDay).tint(.switchOn) }
                    if timed || !draft.allDay {
                        DatePicker(draft.kind == "截止" ? "截止时间" : "开始", selection: $draft.start, displayedComponents: .hourAndMinute)
                        if draft.kind != "截止" {
                            if !timed { Toggle("有结束时间", isOn: $draft.hasEnd).tint(.switchOn) }
                            if timed || draft.hasEnd { DatePicker("结束", selection: $draft.end, displayedComponents: .hourAndMinute) }
                        }
                    }
                }
                Section {
                    TextField("地点", text: $draft.location)
                    if draft.kind == "考试" { TextField("座位号", text: $draft.seat) }
                    if !timed { TextField("备注", text: $draft.note, axis: .vertical) }
                }
                if !draft.isNew {
                    Section {
                        Button("删除", role: .destructive) {
                            let id = draft.id
                            model.change("已删除「\(draft.title)」") {
                                $0.agenda?.removeAll { $0.id == id }; $0.exams?.removeAll { $0.id == id }; $0.events?.removeAll { $0.id == id }
                            }
                            dismiss(); onDone()
                        }
                    }
                }
            }
            .navigationTitle(draft.isNew ? "添加" : "编辑")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: draft.start) { old, new in draft.end = draft.end.addingTimeInterval(new.timeIntervalSince(old)) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let d = draft
                        model.change("已保存「\(d.title)」") { d.save(to: &$0) }
                        dismiss(); onDone()
                    }
                    .disabled(draft.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
