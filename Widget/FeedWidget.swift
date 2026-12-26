import WidgetKit
import SwiftUI
import AppIntents

struct FeedEntry: TimelineEntry { let date: Date; let box: FeedBox?; let read: Set<String>; let message: String }

struct FeedProvider: TimelineProvider {
    func placeholder(in context: Context) -> FeedEntry { FeedEntry(date: .now, box: .sample(), read: [], message: "") }

    func getSnapshot(in context: Context, completion: @escaping (FeedEntry) -> Void) {
        completion(FeedEntry(date: .now, box: Feed.cached ?? (context.isPreview ? .sample() : nil), read: Feed.readIDs, message: "还没有消息"))
    }

    /// 自己联网取；断网时显示上一份
    func getTimeline(in context: Context, completion: @escaping (Timeline<FeedEntry>) -> Void) {
        Task {
            var message = "还没有消息"
            do { _ = try await Feed.fetch() } catch { message = error.localizedDescription }
            if NodeFeed.config == nil { message = "打开课表 → 设置，填好 AI 收件箱的口令" }
            let now = Date(), midnight = Calendar.current.startOfDay(for: now).addingTimeInterval(86400)
            completion(Timeline(entries: [FeedEntry(date: now, box: Feed.cached, read: Feed.readIDs, message: message)],
                                policy: .after(min(now.addingTimeInterval(3600), max(midnight, now.addingTimeInterval(600))))))
        }
    }
}

struct FeedWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FeedEntry
    var body: some View {
        Group {
            if let b = entry.box, !b.items.isEmpty {
                FeedBoardView(box: b, read: entry.read, now: entry.date, compact: family == .systemMedium, refresh: AnyView(WidgetRefreshButton(intent: RefreshFeedIntent())))
            } else { NodeEmptyView(text: entry.message, icon: "newspaper") }
        }
        .containerBackground(for: .widget) { CardBackground() }
        .widgetURL(URL(string: "kebiao://feed"))
    }
}

struct FeedWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Feed.widgetKind, provider: FeedProvider()) { FeedWidgetView(entry: $0) }
            .configurationDisplayName("关注")
            .description("Muse 按你关注的主题收集来的消息")
            .supportedFamilies([.systemMedium] + weekFamilies)
    }
}
