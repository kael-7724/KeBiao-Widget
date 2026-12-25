#if canImport(AppIntents) && os(iOS)
import AppIntents
import WidgetKit

/// 刷新节点：小组件上的按钮和「快捷指令」共用
struct RefreshNodesIntent: AppIntent {
    static let title: LocalizedStringResource = "刷新节点"
    static let description = IntentDescription("取回 Muse 最新投来的节点数据，并刷新小组件。")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        .result(value: await NodeFeed.refresh())
    }
}
#endif
