import AppIntents
import SwiftUI

/// 给「快捷指令」用的动作：到点由系统触发，不用打开 App
struct CheckJWIntent: AppIntent {
    static let title: LocalizedStringResource = "检查教务更新"
    static let description = IntentDescription("登录教务看有没有新成绩、调课通知、考试和课表变动，有就发通知。")
    static let openAppWhenRun = false

    /// 返回结果文字，不弹对话框；没查成也不报错，免得自动化每次都提示失败
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let t = TimetableStore.load()
        guard JWCheck.base != nil, t.lastSync != nil else { return .result(value: "请先打开课表，从教务同步一次") }
        await JWCheck.run(t, notify: true)
        // 顺便刷新节点和关注小组件
        _ = await NodeFeed.refresh()
        _ = await Feed.refresh()
        return .result(value: JWCheck.status)
    }
}

struct KeBiaoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CheckJWIntent(), phrases: ["用\(.applicationName)检查教务更新"], shortTitle: "检查教务更新", systemImageName: "graduationcap")
        AppShortcut(intent: RefreshNodesIntent(), phrases: ["用\(.applicationName)刷新节点"], shortTitle: "刷新节点", systemImageName: "arrow.clockwise")
        AppShortcut(intent: RefreshFeedIntent(), phrases: ["用\(.applicationName)刷新关注"], shortTitle: "刷新关注", systemImageName: "newspaper")
    }
}

/// 设置 → 提醒 里的说明
struct ShortcutGuide: View {
    var body: some View {
        Form {
            Section("在「快捷指令」里设置一次") {
                step("1", "打开快捷指令，点下面的「自动化」（Automation），再点 +")
                step("2", "选「特定时间」（Time of Day），设成 8:00、每天（Daily）")
                step("3", "选「立即运行」（Run Immediately），点「下一步」")
                step("4", "在列表里选课表的「检查教务更新」；没看到就新建空白自动化，搜「教务」")
                step("5", "再照样做一个 20:00 的")
            }
            Section { ShortcutsLink().frame(maxWidth: .infinity) } footer: {
                Text("到点由系统运行，不用打开课表。手机要开着并且有网。结果会写在上一页的「上次」那里。")
            }
        }
        .navigationTitle("准点检查")
        .navigationBarTitleDisplayMode(.inline)
    }
    private func step(_ n: String, _ s: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(n).font(.system(.body, design: .rounded).bold().monospacedDigit()).foregroundStyle(.secondary)
            Text(s)
        }
    }
}
