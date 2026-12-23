import SwiftUI
import WidgetKit

struct SettingsView: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    @State private var useWeeks = false
    @State private var startDate = Date()
    @State private var jsonText = ""
    @State private var importError = false
    @State private var copied = false

    /// 小组件能不能读到 App 改的数据
    @ViewBuilder private var widgetStatus: some View {
        let groups = TimetableStore.accessibleContainers.map(\.group)
        let hb = TimetableStore.lastWidgetHeartbeat()
        VStack(alignment: .leading, spacing: 4) {
            if groups.isEmpty {
                Label("签名里没有 App Group：小组件读不到 App 的修改，只能显示内置课表。签名时请开启 App Group（或用带 App Group 的描述文件）。",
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
                    Toggle("区分周次（单双周等）", isOn: $useWeeks)
                    if useWeeks {
                        DatePicker("第 1 周的周一", selection: $startDate, displayedComponents: .date)
                        Stepper("学期共 \(model.timetable.totalWeeks) 周",
                                value: $model.timetable.totalWeeks, in: 1...30)
                    }
                } header: { Text("学期") } footer: {
                    Text("开启后，只在课程设定的周次显示该课。")
                }

                Section {
                    Toggle("课程用柔和彩色", isOn: Binding(
                        get: { model.timetable.colorful ?? false },
                        set: { model.timetable.colorful = $0 }))
                } header: { Text("外观") } footer: {
                    Text("关闭时课表为黑白风格（默认）。正在上的课会反白显示，上完的课会变暗。")
                }

                InboxSettingsSection()

                Section("节次时间") {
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
                        if let t = TimetableStore.importJSON(jsonText) { model.timetable = t; jsonText = "" }
                        else { importError = true }
                    }
                    Button("恢复内置课表", role: .destructive) { model.timetable = DefaultSchedule.timetable }
                } header: { Text("备份 / 导入") }

                Section("小组件") {
                    Text("回到桌面，左滑到负一屏（今天视图）→ 底部「编辑」→ 左上角「+」→ 搜索「课表」，添加「周课表」（大号）。长按小组件 →「编辑小组件」可选上午 / 下午 / 晚上；加三个就和截图一样了。")
                        .font(.footnote)
                    widgetStatus
                    Button("刷新小组件") { WidgetCenter.shared.reloadAllTimelines() }
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { apply(); dismiss() } }
            }
            .onAppear {
                useWeeks = model.timetable.semesterStart != nil
                startDate = model.timetable.semesterStart ?? Date()
            }
            .alert("JSON 格式不对", isPresented: $importError) { Button("好") {} }
        }
    }

    private func apply() {
        if useWeeks {
            // 对齐到所选日期所在周的周一
            let cal = Calendar.mondayFirst
            let d = cal.startOfDay(for: startDate)
            let monday = cal.date(byAdding: .day, value: -(d.isoWeekday - 1), to: d)!
            model.timetable.semesterStart = monday
        } else {
            model.timetable.semesterStart = nil
        }
    }
}
