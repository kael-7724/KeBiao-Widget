import SwiftUI
import WidgetKit

struct SettingsView: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance = "system"
    @State private var confirmReset = false
    @State private var jsonText = ""
    @State private var importError = false
    @State private var copied = false

    /// 小组件能不能读到 App 改的数据
    @ViewBuilder private var widgetStatus: some View {
        let groups = TimetableStore.accessibleContainers.map(\.group)
        let hb = TimetableStore.lastWidgetHeartbeat()
        VStack(alignment: .leading, spacing: 4) {
            if groups.isEmpty {
                Label("签名里没有 App Group：小组件读不到 App 的修改，只能显示空课表。签名时请开启 App Group（或用带 App Group 的描述文件）。",
                      systemImage: "exclamationmark.triangle").foregroundStyle(.primary)
            } else if let hb {
                Label("小组件已连接（上次刷新 \(hb.date.formatted(date: .omitted, time: .shortened))）",
                      systemImage: "checkmark.circle").foregroundStyle(.primary)
            } else {
                Label("App 已写入共享区，但还没收到小组件的回应。先把小组件加到负一屏，再点「刷新小组件」，回到这里看看。如果一直这样，说明签名时 App 和小组件被分到了不同的 Group。",
                      systemImage: "questionmark.circle").foregroundStyle(.secondary)
            }
            Text("App Group：" + (groups.isEmpty ? "无" : groups.joined(separator: ", ")))
                .foregroundStyle(.secondary)
        }
        .font(.footnote)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(model.timetable.terms) { term in
                        NavigationLink { TermEditor(id: term.id) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(term.name)
                                Text((term.start.map { "第 1 周：" + $0.cnDay + " 起" } ?? "不区分周次") + " · \(Set(term.courses.map(\.name)).count) 门课")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button("新建一个学期") {
                        model.timetable.terms.append(Term(id: "local-" + UUID().uuidString.prefix(6), name: "新学期", start: WeekGridView.monday(of: Date())))
                    }
                } header: { Text("学期") } footer: {
                    Text("可以同时存多个学期，课表和小组件会按日期自动切换。从教务同步时会自动填好。")
                }

                Section {
                    NavigationLink("放假与调休") { DayRulesView() }
                    NavigationLink("提醒") { ReminderSettings() }
                    NavigationLink("教务自动登录") { SavedLoginsView() }
                }

                Section {
                    Picker("深浅色", selection: $appearance) {
                        Text("跟随系统").tag("system"); Text("浅色").tag("light"); Text("深色").tag("dark")
                    }
                    Toggle("课程用柔和彩色", isOn: Binding(
                        get: { model.timetable.colorful ?? false },
                        set: { model.timetable.colorful = $0 })).tint(.switchOn)
                } header: { Text("外观") } footer: {
                    Text("深浅色只影响 App，小组件始终跟随系统。")
                }

                InboxSettingsSection()

                Section {
                    NavigationLink("节次时间") {
                    Form {
                    ForEach($model.timetable.periods) { $p in
                        HStack {
                            Text("第 \(p.index) 节").frame(width: 64, alignment: .leading)
                            TextField("开始", text: $p.start).keyboardType(.numbersAndPunctuation)
                            Text("–")
                            TextField("结束", text: $p.end).keyboardType(.numbersAndPunctuation)
                        }
                        .font(.body.monospacedDigit())
                    }
                    Button("添加一节") {
                        let n = (model.timetable.periods.map(\.index).max() ?? 0) + 1
                        model.timetable.periods.append(.init(index: n, start: "00:00", end: "00:45"))
                    }
                    if model.timetable.periods.count > 1 {
                        Button("删除最后一节", role: .destructive) { model.timetable.periods.removeLast() }
                    }
                    }
                    .navigationTitle("节次时间")
                    }
                }

                Section {
                    if let url = icsFile { ShareLink(item: url) { Label("导出到系统日历（.ics）", systemImage: "calendar.badge.plus") } }
                } footer: { Text("包含今天之后的课、考试和日程。导出后课表再有变动，需要重新导出一次。") }

                Section {
                    Button {
                        UIPasteboard.general.string = TimetableStore.exportJSON(model.timetable)
                        withAnimation { copied = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { withAnimation { copied = false } }
                    } label: {
                        Label(copied ? "已复制到剪贴板" : "复制当前课表 JSON",
                              systemImage: copied ? "checkmark.circle.fill" : "doc.on.doc")
                    }
                    ShareLink(item: TimetableStore.exportJSON(model.timetable)) {
                        Label("分享 / 存到文件", systemImage: "square.and.arrow.up")
                    }
                    TextEditor(text: $jsonText).frame(height: 100).font(.caption.monospaced())
                    Button("从上面的 JSON 导入") {
                        if let t = TimetableStore.importJSON(jsonText) { model.change("已从 JSON 导入") { $0 = t }; jsonText = "" }
                        else { importError = true }
                    }
                    Button("清空全部数据", role: .destructive) { confirmReset = true }
                        .confirmationDialog("清空课表、考试、日程和成绩？", isPresented: $confirmReset, titleVisibility: .visible) {
                            Button("清空", role: .destructive) { model.change("已清空") { $0 = DefaultSchedule.timetable } }
                        }
                } header: { Text("备份 / 导入") }

                Section("小组件") {
                    Text("回到桌面，左滑到负一屏（今天视图）→ 底部「编辑」→ 左上角「+」→ 搜索「课表」，添加周课表、月历日程、今日课程或考试倒计时。「今日课程」和「考试倒计时」也能放到锁屏。")
                        .font(.footnote)
                    widgetStatus
                    Button("刷新小组件") { WidgetCenter.shared.reloadAllTimelines() }
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { model.flush(); dismiss() } }
            }
            .alert("JSON 格式不对", isPresented: $importError) { Button("好") {} }
        }
    }

    private var icsFile: URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("课表.ics")
        do { try ICS.export(model.timetable).write(to: url, atomically: true, encoding: .utf8); return url } catch { return nil }
    }
}

/// 一个学期的名字、第 1 周日期、周数
struct TermEditor: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var confirm = false

    private var index: Int? { model.timetable.terms.firstIndex { $0.id == id } }

    var body: some View {
        Form {
            if let i = index {
                let term = model.timetable.terms[i]
                Section {
                    TextField("名称", text: Binding(get: { term.name }, set: { v in set { $0.name = v } }))
                    Toggle("区分周次（单双周等）", isOn: Binding(
                        get: { term.start != nil },
                        set: { v in set { $0.start = v ? WeekGridView.monday(of: Date()) : nil } })).tint(.switchOn)
                    if let start = term.start {
                        DatePicker("第 1 周的周一", selection: Binding(
                            get: { start }, set: { v in set { $0.start = WeekGridView.monday(of: v) } }), displayedComponents: .date)
                        Stepper("共 \(term.totalWeeks) 周", value: Binding(get: { term.totalWeeks }, set: { v in set { $0.totalWeeks = v } }), in: 1...30)
                    }
                } footer: {
                    if let w = term.rawWeek(for: Date()), term.contains(Date()) { Text("按这个设置，今天是第 \(w) 周。") }
                    else if term.start != nil { Text("今天不在这个学期里。") }
                }
                Section {
                    Button("删除这个学期", role: .destructive) { confirm = true }
                        .confirmationDialog("删除「\(term.name)」和里面的 \(term.courses.count) 条课？", isPresented: $confirm, titleVisibility: .visible) {
                            Button("删除", role: .destructive) {
                                model.change("已删除「\(term.name)」") { $0.terms.removeAll { $0.id == id } }
                                dismiss()
                            }
                        }
                }
            }
        }
        .navigationTitle("学期")
    }
    private func set(_ f: (inout Term) -> Void) {
        if let i = index { f(&model.timetable.terms[i]) }
    }
}

struct DayRulesView: View {
    @EnvironmentObject var model: TimetableModel
    @State private var name = "放假"
    @State private var from = Date()
    @State private var to = Date()
    @State private var makeup = false
    @State private var follow = Date()

    var body: some View {
        Form {
            if !Holidays.isFilled(model.timetable) {
                Section {
                    Button("填入 2027 年法定节假日") { model.change("已填入节假日") { Holidays.fill(&$0) } }
                } footer: { Text("只填放假的日子。调休那天补哪天的课由学校通知，在下面手动加。") }
            }
            Section("添加") {
                Picker("类型", selection: $makeup) { Text("放假").tag(false); Text("调休上课").tag(true) }.pickerStyle(.segmented)
                TextField("名称", text: $name)
                DatePicker(makeup ? "哪天上课" : "从", selection: $from, displayedComponents: .date)
                if makeup { DatePicker("上哪天的课", selection: $follow, displayedComponents: .date) }
                else { DatePicker("到", selection: $to, in: from..., displayedComponents: .date) }
                Button("添加") {
                    let op = AdjustOp(op: makeup ? "swap" : "holiday", date: Adjustment.key(from), name: name,
                                      toDate: Adjustment.key(makeup ? follow : max(to, from)))
                    model.change("已添加") { $0 = AdjustCode.apply(AdjustPayload(v: 1, note: nil, ops: [op]), to: $0) }
                }
            }
            if let rules = model.timetable.dayRules, !rules.isEmpty {
                Section("已设置") {
                    ForEach(rules) { r in
                        LabeledContent(Adjustment.date(r.date)?.cnDay ?? r.date,
                                       value: r.follow.map { r.name + "，上 " + (Adjustment.date($0)?.cnDay ?? $0) + " 的课" } ?? r.name)
                    }
                    .onDelete { idx in model.change("已删除") { $0.dayRules?.remove(atOffsets: idx) } }
                }
            }
        }
        .navigationTitle("放假与调休")
        .onChange(of: makeup) { _, v in if name == "放假" || name == "调休" { name = v ? "调休" : "放假" } }
        .onChange(of: from) { _, v in if to < v { to = v } }
    }
}

struct ReminderSettings: View {
    @EnvironmentObject var model: TimetableModel
    @AppStorage("remindClass") private var lead = 0
    @AppStorage("remindExam") private var exam = false
    @AppStorage("remindDeadline") private var deadline = false
    @AppStorage("jwCheck") private var jwCheck = true
    @AppStorage("jwCheckStatus") private var jwStatus = ""
    @State private var checking = false
    @State private var denied = false

    var body: some View {
        Form {
            Section {
                Toggle("教务有更新时通知我", isOn: $jwCheck).tint(.switchOn)
                if jwCheck, JWCheck.base != nil {
                    Button(checking ? "正在检查…" : "现在检查一次") {
                        checking = true
                        Task {
                            await JWCheck.run(model.timetable, notify: false)
                            model.jwNews = JWCheck.pending; checking = false
                        }
                    }
                    .disabled(checking)
                }
                NavigationLink("准点检查（用快捷指令）") { ShortcutGuide() }
            } footer: {
                Text("大约每半天看一次新成绩、调课通知、考试和课表变动，具体时间由系统决定。"
                     + (JWCheck.base == nil ? "先从教务同步一次才会开始。" : (jwStatus.isEmpty ? "" : "\n上次：" + (JWCheck.last.map { $0.cnDay + " " + $0.formatted(date: .omitted, time: .shortened) + "，" } ?? "") + jwStatus)))
            }
            Section {
                Picker("课前提醒", selection: $lead) {
                    Text("关").tag(0)
                    ForEach([5, 10, 15, 20, 30, 45], id: \.self) { Text("提前 \($0) 分钟").tag($0) }
                }
                Toggle("考试提醒", isOn: $exam).tint(.switchOn)
                Toggle("截止提醒", isOn: $deadline).tint(.switchOn)
            } footer: {
                Text("考试：前一天 20:00 和开考前 1 小时。截止：前一天 20:00 和截止前 2 小时。系统最多排 64 条，课前提醒大约能排两周，偶尔打开一次 App 就会续上。")
            }
            if denied {
                Section { Text("通知权限没有打开，请到「系统设置 → 课表 → 通知」里允许。").foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("提醒")
        .onChange(of: lead) { changed() }
        .onChange(of: exam) { changed() }
        .onChange(of: deadline) { changed() }
        .onChange(of: jwCheck) { _, on in if on { Task { denied = !(await Reminders.requestPermission()) } } }
    }

    private func changed() {
        Task {
            if Reminders.enabled { denied = !(await Reminders.requestPermission()) }
            Reminders.reschedule(model.timetable)
        }
    }
}
