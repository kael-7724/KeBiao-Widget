import SwiftUI

/// 课表：一周网格 + 这个学期的全部课程。翻到哪一周，就用那一周所在学期的课表
struct WeekView: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.offerOps) private var offerOps
    @State private var shownDate = Date()
    @State private var hit: GridHit?
    @State private var editing: Course?
    @State private var showImport = false
    @State private var badCode = false
    @State private var showDatePicker = false

    private var t: Timetable { model.timetable }
    private var shownTerm: Term? { t.term(on: shownDate) }
    /// 列表显示哪个学期：当前翻到的；假期里就显示下一个要开始的
    private var listTerm: Term? { t.activeTermIndex(on: shownDate).map { t.terms[$0] } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    weekBar
                    let range = 1...model.maxPeriod
                    let extra = WeekGridView.extraRows(timetable: t, date: shownDate, range: range)
                    WeekGridView(timetable: t, date: shownDate, periodRange: range,
                                 glassBlocks: true, showTeacher: true, onTap: { hit = $0 })
                        .frame(height: (CGFloat(model.maxPeriod) + CGFloat(extra)) * 60 + 44)
                        .padding(.vertical, 10)
                        .padding(.horizontal, 4)
                        .glassCard(cornerRadius: 28)
                        .gesture(DragGesture(minimumDistance: 40).onEnded { v in
                            if abs(v.translation.width) > abs(v.translation.height) * 2 { shift(v.translation.width < 0 ? 7 : -7) }
                        })
                    AdjustmentList()
                    if let term = listTerm { courseList(term) }
                    if !TimetableStore.isShared {
                        Text("当前签名没有 App Group，小组件读不到这里的修改。到「设置 → 小组件」看详情。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding()
                .padding(.bottom, 40)
            }
            .background(AppBackground())
            .navigationTitle("课表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("从教务系统同步", systemImage: "arrow.triangle.2.circlepath") { showImport = true }
                        Button("手动添加一门课", systemImage: "plus") { newCourse() }
                        Button("粘贴调课码", systemImage: "wand.and.stars") { pasteCode() }
                    } label: { Image(systemName: "plus") }
                        .accessibilityLabel("添加")
                }
            }
            .modifier(SettingsButton())
            .sheet(item: $hit) { DetailSheet(hit: $0).environmentObject(model) }
            .sheet(item: $editing) { EditCourseView(course: $0, termID: listTerm?.id).environmentObject(model) }
            .fullScreenCover(isPresented: $showImport) { WebImportView().environmentObject(model) }
            .alert("没识别到调课码", isPresented: $badCode) { Button("好") {} } message: {
                Text("先在 Claude 里复制调课码（KEBIAO1: 开头），再点这个按钮。")
            }
        }
    }

    private func newCourse() {
        editing = Course(name: "", teacher: "", location: "", weekday: shownDate.isoWeekday, startPeriod: 1, endPeriod: min(2, model.maxPeriod),
                         colorHex: Palette.colors.randomElement()!, source: "手动")
    }
    private func pasteCode() {
        if let s = UIPasteboard.general.string, let p = AdjustCode.parse(s) { offerOps.call(PendingOps(payload: p)) }
        else { badCode = true }
    }

    private var weekBar: some View {
        let monday = WeekGridView.monday(of: shownDate)
        let sunday = Calendar.current.date(byAdding: .day, value: 6, to: monday)!
        let isThisWeek = WeekGridView.monday(of: Date()) == monday
        return HStack {
            Button { shift(-7) } label: { Image(systemName: "chevron.left").frame(width: 32, height: 32) }
                .accessibilityLabel("上一周")
            Spacer()
            Menu {
                if !isThisWeek { Button("回到本周") { shownDate = Date() } }
                ForEach(t.terms.filter { $0.start != nil }) { term in
                    Button(term.name + "（第 1 周）") { shownDate = term.start! }
                }
            } label: {
                VStack(spacing: 2) {
                    Text(t.weekNumber(for: monday).map { "第 \($0) 周" } ?? (shownTerm == nil ? "假期" : (isThisWeek ? "本周" : "课表")))
                        .font(.headline)
                    Text(short(monday) + "–" + short(sunday) + (shownTerm.map { " · " + $0.name } ?? ""))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button { shift(7) } label: { Image(systemName: "chevron.right").frame(width: 32, height: 32) }
                .accessibilityLabel("下一周")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .glassCapsule()
    }
    private func short(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.month, .day], from: d)
        return "\(c.month!)/\(c.day!)"
    }

    private func shift(_ d: Int) {
        shownDate = Calendar.current.date(byAdding: .day, value: d, to: shownDate) ?? shownDate
    }

    private func courseList(_ term: Term) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(term.name + "的全部课程")
            if term.courses.isEmpty {
                Text("还没有课，点右上角 + 添加或同步").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(term.courses.sorted { ($0.weekday, $0.startPeriod, $0.weeks.first ?? 0) < ($1.weekday, $1.startPeriod, $1.weeks.first ?? 0) }) { c in
                Button { editing = c } label: { CourseRow(course: c, colorful: t.colorful ?? false) }.buttonStyle(.plain)
            }
            if let ps = term.practices, !ps.isEmpty {
                SectionTitle("没有固定时间的实践课")
                ForEach(ps) { p in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.name).font(.body.bold())
                        Text([p.weeks.isEmpty ? "" : "第 \(weeksText(p.weeks)) 周", p.credit.isEmpty ? "" : p.credit + " 学分", p.teacher]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12).glassCard(cornerRadius: 18)
                }
            }
        }
    }
}

struct CourseRow: View {
    let course: Course
    var colorful = false
    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 3).fill(colorful ? Color(hex: course.colorHex) : Color.primary.opacity(0.4)).frame(width: 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(course.name).font(.body.bold())
                Text(["\(weekdayNames[course.weekday]) 第\(course.startPeriod)-\(course.endPeriod)节", course.teacher, course.location]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if !course.weeks.isEmpty {
                    Text("第 " + weeksText(course.weeks) + " 周").font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .contentShape(Rectangle())
        .glassCard(cornerRadius: 18, interactive: true)
    }
}

/// 课表页上的「临时调课」和「其他安排」
struct AdjustmentList: View {
    @EnvironmentObject var model: TimetableModel
    @State private var editing: ItemDraft?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            adjustments
            events
        }
        .sheet(item: $editing) { ItemEditor(draft: $0).environmentObject(model) }
    }

    @ViewBuilder private var events: some View {
        let upcoming = model.timetable.eventList.filter { $0.end > Date() }
        if !upcoming.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("其他安排")
                ForEach(upcoming) { e in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.name).font(.subheadline.bold())
                        Text(e.start.cnDay + "  " + e.timeText + (e.location.isEmpty ? "" : " · " + e.location))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .contentShape(Rectangle())
                    .glassCard(cornerRadius: 16)
                    .onTapGesture { editing = ItemDraft(event: e) }
                    .contextMenu {
                        Button("删除", role: .destructive) { model.change("已删除「\(e.name)」") { $0.events?.removeAll { $0.id == e.id } } }
                        let base = e.name.components(separatedBy: " ").first ?? e.name
                        Button("删除全部「\(base)」", role: .destructive) {
                            model.change("已删除全部「\(base)」") { $0.events?.removeAll { $0.name.hasPrefix(base) } }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var adjustments: some View {
        let list = (model.timetable.adjustments ?? []).enumerated().sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }.map(\.element)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("临时调课").font(.headline)
                    Spacer()
                    Button("全部清除") { model.change("已清除临时调课") { $0.adjustments = [] } }.font(.subheadline)
                }
                ForEach(list) { a in
                    HStack {
                        Text(a.kind == .cancel ? "停" : "加")
                            .font(.caption.bold())
                            .frame(width: 24, height: 24)
                            .background(a.kind == .cancel ? Color.primary.opacity(0.12) : Color.primary, in: Circle())
                            .foregroundStyle(a.kind == .cancel ? Color.primary : Color.inverse)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(a.day?.cnDay ?? a.date)  \(a.name)").font(.subheadline.bold())
                            Text((a.startPeriod == 0 ? "全天" : "第\(a.startPeriod)" + (a.endPeriod > a.startPeriod ? "–\(a.endPeriod)" : "") + "节")
                                 + (a.location.map { " · \($0)" } ?? ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { model.change("已删除一条调课") { $0.adjustments?.removeAll { $0.id == a.id } } } label: {
                            Image(systemName: "xmark").font(.footnote.bold()).frame(width: 32, height: 32)
                        }
                        .accessibilityLabel("删除")
                    }
                    .padding(.leading, 12).padding(.vertical, 8).padding(.trailing, 6)
                    .glassCard(cornerRadius: 16)
                }
            }
        }
    }
}

/// 点课表色块：看详情，并且可以直接停课、换教室、调时间
struct DetailSheet: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    let hit: GridHit
    @State private var mode = ""
    @State private var room = ""
    @State private var toDate = Date()
    @State private var toStart = 1
    @State private var toEnd = 2
    @State private var editCourse: Course?
    @State private var draft: ItemDraft?

    var body: some View {
        NavigationStack {
            Form {
                if let c = hit.course { courseBody(c) }
                else if let e = hit.exam ?? hit.event { examBody(e, isExam: hit.exam != nil) }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(hit.course?.name ?? hit.exam?.name ?? hit.event?.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .sheet(item: $editCourse) { EditCourseView(course: $0, termID: model.termID(of: $0), onDone: { dismiss() }).environmentObject(model) }
            .sheet(item: $draft) { ItemEditor(draft: $0, onDone: { dismiss() }).environmentObject(model) }
        }
        .presentationDetents([.medium, .large])
    }

    private func line(_ k: String, _ v: String?) -> some View {
        Group { if let v, !v.isEmpty { LabeledContent(k, value: v) } }
    }

    @ViewBuilder private func courseBody(_ c: Course) -> some View {
        let t = model.timetable
        let base = t.term(on: hit.day)?.courses.first { $0.id == c.id } ?? t.term(on: hit.day)?.courses.first { $0.name == c.name }
        Section {
            line("时间", hit.day.cnDay + "  " + (t.period(c.startPeriod)?.start ?? "") + "–" + (t.period(c.endPeriod)?.end ?? ""))
            line("节次", c.startPeriod == c.endPeriod ? "第 \(c.startPeriod) 节" : "第 \(c.startPeriod)–\(c.endPeriod) 节")
            line("教室", c.location)
            line("老师", c.teacher)
            line("周次", c.adjusted == true ? "临时调课，只有这一天" : (c.weeks.isEmpty ? "每周" : "第 \(weeksText(c.weeks)) 周"))
            line("学分", c.credit ?? base?.credit)
            line("考核", c.assess ?? base?.assess)
            line("性质", c.nature ?? base?.nature)
            line("学时", c.hours ?? base?.hours)
        }
        Section("只改 \(hit.day.cnDay) 这一次") {
            Button("这节课不上") { run(AdjustOp(op: "cancel", date: key, name: c.name, start: c.startPeriod), "已停课") }
            DisclosureGroup("换教室", isExpanded: bind("room")) {
                TextField("新教室", text: $room)
                Button("确定") { run(AdjustOp(op: "room", date: key, name: c.name, start: c.startPeriod, location: room), "已换教室") }
                    .disabled(room.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            DisclosureGroup("调到别的时间", isExpanded: bind("move")) {
                DatePicker("日期", selection: $toDate, displayedComponents: .date)
                Stepper("从第 \(toStart) 节", value: $toStart, in: 1...model.maxPeriod)
                    .onChange(of: toStart) { _, v in toEnd = max(toEnd, v) }
                Stepper("到第 \(max(toEnd, toStart)) 节", value: $toEnd, in: toStart...model.maxPeriod)
                TextField("教室（不填就不变）", text: $room)
                Button("确定") {
                    run(AdjustOp(op: "move", date: key, name: c.name, start: c.startPeriod, toDate: Adjustment.key(toDate),
                                 toStart: toStart, toEnd: max(toEnd, toStart), location: room.isEmpty ? nil : room), "已调课")
                }
            }
        }
        .onAppear { toDate = hit.day; toStart = c.startPeriod; toEnd = c.endPeriod }
        if c.adjusted != true, model.termID(of: c) != nil {
            Section { Button("修改整个学期的这门课") { editCourse = t.allCourses.first { $0.id == c.id } } }
        }
    }

    @ViewBuilder private func examBody(_ e: Exam, isExam: Bool) -> some View {
        Section {
            line("时间", e.start.cnDay + "  " + e.timeText)
            line("地点", e.location)
            line("座位号", e.seat)
            line("考试方式", e.mode)
            line("老师", e.teacher)
            line("类型", isExam ? e.kind : nil)
        }
        Section {
            Button("编辑") { draft = isExam ? ItemDraft(exam: e) : ItemDraft(event: e) }
            Button("删除", role: .destructive) {
                model.change("已删除「\(e.name)」") {
                    if isExam { $0.exams?.removeAll { $0.id == e.id } } else { $0.events?.removeAll { $0.id == e.id } }
                }
                dismiss()
            }
        }
    }

    private var key: String { Adjustment.key(hit.day) }
    private func bind(_ m: String) -> Binding<Bool> {
        Binding(get: { mode == m }, set: { mode = $0 ? m : "" })
    }
    private func run(_ op: AdjustOp, _ label: String) {
        model.change(label) { $0 = AdjustCode.apply(AdjustPayload(v: 1, note: nil, ops: [op]), to: $0) }
        dismiss()
    }
}
