import WidgetKit
import SwiftUI
import AppIntents

struct NodesEntry: TimelineEntry { let date: Date; let board: NodeBoard?; let message: String }

struct NodesProvider: TimelineProvider {
    func placeholder(in context: Context) -> NodesEntry { NodesEntry(date: .now, board: .sample(), message: "") }

    func getSnapshot(in context: Context, completion: @escaping (NodesEntry) -> Void) {
        completion(NodesEntry(date: .now, board: NodeFeed.cached ?? (context.isPreview ? .sample() : nil), message: "还没有数据"))
    }

    /// 自己联网取最新的；断网时显示上一份，并标明是几点的
    func getTimeline(in context: Context, completion: @escaping (Timeline<NodesEntry>) -> Void) {
        Task {
            var message = ""
            do { _ = try await NodeFeed.fetch() } catch { message = error.localizedDescription }
            if NodeFeed.config == nil { message = "打开课表 → 设置，填好 AI 收件箱的口令" }
            let board = NodeFeed.cached, now = Date()
            var entries = [NodesEntry(date: now, board: board, message: message)]
            if let staleAt = board?.date.addingTimeInterval(2 * 3600 + 1), staleAt > now {
                entries.append(NodesEntry(date: staleAt, board: board, message: message))
            }
            completion(Timeline(entries: entries, policy: .after(NodeFeed.nextCheck(after: board, now: now))))
        }
    }
}

struct NodesWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NodesEntry
    var body: some View {
        Group {
            if let b = entry.board { NodeBoardView(board: b, style: family == .systemMedium ? .compact : .list, now: entry.date, refresh: AnyView(WidgetRefreshButton(intent: RefreshNodesIntent()))) }
            else { NodeEmptyView(text: entry.message) }
        }
        .containerBackground(for: .widget) { CardBackground() }
        .widgetURL(URL(string: "kebiao://nodes"))
    }
}

/// 点一下马上取最新的。图标小，但可点范围比图标大
struct WidgetRefreshButton<I: AppIntent>: View {
    let intent: I
    var body: some View {
        Button(intent: intent) {
            Image(systemName: "arrow.clockwise").font(.system(size: 10.5, weight: .bold)).opacity(0.6)
                .padding(10).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-10)
        .accessibilityLabel("刷新")
    }
}

struct NodesWidget: Widget {
    private var families: [WidgetFamily] {
        var f: [WidgetFamily] = [.systemMedium, .systemLarge]
        if #available(iOS 27.0, *) { f.append(.systemExtraLargePortrait) }
        return f
    }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NodesWidget", provider: NodesProvider()) { NodesWidgetView(entry: $0) }
            .configurationDisplayName("节点")
            .description("Muse 每小时更新的编号、IP、位置和两个评分")
            .supportedFamilies(families)
    }
}
