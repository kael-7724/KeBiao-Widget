import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    @State private var useWeeks = false
    @State private var startDate = Date()
    @State private var jsonText = ""
    @State private var importError = false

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
                    Button("复制当前课表 JSON") {
                        UIPasteboard.general.string = TimetableStore.exportJSON(model.timetable)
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
                    Label(TimetableStore.isShared ? "App Group 正常，修改会同步到小组件" : "没有 App Group，小组件使用内置课表",
                          systemImage: TimetableStore.isShared ? "checkmark.circle" : "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(TimetableStore.isShared ? .green : .orange)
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
