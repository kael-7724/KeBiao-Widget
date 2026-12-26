import SwiftUI
import WidgetKit

/// Muse 按你关注的主题收集来的一条消息
struct FeedItem: Codable, Hashable, Identifiable {
    var id: String
    /// 收到的时间，毫秒
    var created: Double
    var title: String
    var summary: String
    var url: String
    var source: String
    var topic: String
    /// 原文发布时间，毫秒
    var time: Double?

    /// 只打开 http(s) 网址
    var link: URL? {
        guard let u = URL(string: url), let s = u.scheme?.lowercased(), s == "http" || s == "https", u.host != nil else { return nil }
        return u
    }
    /// 来自哪个 App：X、Threads、Linux.do、GitHub；别的网站是 nil
    var site: String? {
        guard let h = link?.host?.lowercased() else { return nil }
        let host = h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
        return ["x.com": "X", "twitter.com": "X", "threads.com": "Threads", "threads.net": "Threads", "linux.do": "Linux.do", "github.com": "GitHub"][host]
    }
    /// 网址没能直接跳到官方 App 时，再试的备用地址
    var appLinks: [URL] {
        guard let u = link, let site else { return [] }
        let p = u.pathComponents.filter { $0 != "/" }
        switch site {
        case "X":
            guard let i = p.firstIndex(of: "status"), i + 1 < p.count, p[i + 1].allSatisfy(\.isNumber) else { return [] }
            return [URL(string: "twitter://status?id=\(p[i + 1])")!]
        case "Linux.do":
            // /t/123、/t/标题/123，后面可以再跟楼层。官方 App 没装时试 FluxDO
            guard p.first == "t", let i = p.firstIndex(where: { !$0.isEmpty && $0.allSatisfy(\.isNumber) }), i <= 2 else { return [] }
            return [URL(string: "fluxdo://topic/" + p[i...].prefix(2).filter { $0.allSatisfy(\.isNumber) }.joined(separator: "/"))!]
        default: return []
        }
    }
    var arrived: Date { Date(timeIntervalSince1970: created / 1000) }

    /// 「14:05」「昨天 9:30」「12月24日」
    func timeText(at now: Date) -> String {
        let d = Date(timeIntervalSince1970: (time ?? created) / 1000), cal = Calendar.current
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = cal.isDate(d, inSameDayAs: now) ? "HH:mm" : Feed.isYesterday(d, now) ? "昨天 HH:mm" : "M月d日"
        return f.string(from: d)
    }
    func meta(at now: Date) -> String { [site ?? "", source.caseInsensitiveCompare(site ?? "") == .orderedSame ? "" : source, timeText(at: now)].filter { !$0.isEmpty }.joined(separator: " · ") }
}

struct FeedBox: Codable, Equatable {
    /// Muse 上次投递的时间，毫秒
    var updated: Double?
    var topics: [String]
    var items: [FeedItem]
    /// 这份是什么时候从服务器取的（本机写的）
    var fetched: Double?

    /// 按收到的日期分组，新的在前
    func days(at now: Date, topic: String? = nil) -> [(title: String, items: [FeedItem])] {
        var out: [(title: String, items: [FeedItem])] = []
        for i in items where topic == nil || i.topic == topic {
            let t = Feed.dayTitle(i.arrived, now)
            if out.last?.title == t { out[out.count - 1].items.append(i) } else { out.append((title: t, items: [i])) }
        }
        return out
    }
    /// 有消息的主题，按关注列表的顺序排
    var usedTopics: [String] {
        var seen = Set<String>()
        let used = items.map(\.topic).filter { !$0.isEmpty && seen.insert($0).inserted }
        return topics.filter(used.contains) + used.filter { !topics.contains($0) }
    }

    /// 示例，都是编的
    static func sample(now: Date = Date()) -> FeedBox {
        let d: [(String, String, String, String, Double, String)] = [
            ("某晶圆厂公布下一代制程的量产时间", "预计明年下半年开始试产，先用在手机芯片上。公司说良率已经接近目标，但没有给出具体数字。", "@example", "芯片行业", 1, "https://x.com/example/status/1"),
            ("有人整理了数学大纲的两处调整", "新增一个考点，删去一个。题型和分值不变，已经在复习的内容基本不受影响。", "示例用户", "考研", 2, "https://linux.do/t/topic/1"),
            ("开源模拟电路仿真工具更新，支持在浏览器里运行", "", "example/spice", "芯片行业", 3, "https://github.com/example/spice"),
            ("图书馆期末延长开放到晚上十一点", "从下周一开始，持续到考试周结束。自习座位仍然要提前预约。", "@example", "校园", 26, "https://www.threads.com/@example/post/1"),
            ("一篇综述讲清楚低功耗设计的常用方法", "从电路、架构到系统三层分别举例，适合刚入门的人读。", "示例期刊", "芯片行业", 27, "https://example.com/4"),
            ("英语阅读：城市为什么需要更多的树", "难度中等偏上，约八百词，话题常见于考试阅读。", "示例周刊", "考研", 28, "https://example.com/5"),
        ]
        return FeedBox(updated: now.addingTimeInterval(-3600).timeIntervalSince1970 * 1000, topics: ["芯片行业", "考研", "校园"],
                       items: d.enumerated().map { n, x in
            let t = now.addingTimeInterval(-3600 * x.4).timeIntervalSince1970 * 1000
            return FeedItem(id: "s\(n)", created: t, title: x.0, summary: x.1, url: x.5, source: x.2, topic: x.3, time: t)
        })
    }
}

/// 从服务器取消息。和节点共用同一个地址和口令
enum Feed {
    static let cacheName = "feed.json", readName = "feed-read.json", widgetKind = "FeedWidget"

    static func isYesterday(_ d: Date, _ now: Date) -> Bool {
        let cal = Calendar.current
        return cal.date(byAdding: .day, value: -1, to: now).map { cal.isDate(d, inSameDayAs: $0) } ?? false
    }
    static func dayTitle(_ d: Date, _ now: Date) -> String {
        if Calendar.current.isDate(d, inSameDayAs: now) { return "今天" }
        if isYesterday(d, now) { return "昨天" }
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M月d日 EEE"
        return f.string(from: d)
    }

    static func parse(_ data: Data) -> FeedBox? { try? JSONDecoder().decode(FeedBox.self, from: data) }

    static var cached: FeedBox? { NodeFeed.read(FeedBox.self, cacheName).max { ($0.fetched ?? 0) < ($1.fetched ?? 0) } }
    static func cache(_ b: FeedBox) { NodeFeed.write(b, cacheName) }
    static var readIDs: Set<String> { Set(NodeFeed.read([String].self, readName).flatMap { $0 }) }
    static func saveRead(_ ids: Set<String>) { NodeFeed.write(Array(ids), readName) }

    static func fetch() async throws -> FeedBox {
        guard var b = parse(try await NodeFeed.request("/relay/feed")) else { throw NodeFeed.Problem(text: "服务器返回的内容看不懂") }
        b.fetched = Date().timeIntervalSince1970 * 1000
        cache(b)
        return b
    }
    /// 取最新的并刷新小组件，返回一句结果；没取到就说明原因，不抛错
    static func refresh() async -> String {
        do {
            let b = try await fetch(), n = b.items.filter { !readIDs.contains($0.id) }.count
            WidgetCenter.shared.reloadTimelines(ofKind: widgetKind)
            return n == 0 ? "没有没看的消息" : "\(n) 条没看"
        } catch { return error.localizedDescription }
    }
    static func saveTopics(_ topics: [String]) async throws -> [String] {
        struct Reply: Decodable { var topics: [String] }
        let data = try await NodeFeed.request("/relay/interests", method: "POST", body: try JSONEncoder().encode(["topics": topics]))
        return try JSONDecoder().decode(Reply.self, from: data).topics
    }
    static func hide(_ id: String) async throws { _ = try await NodeFeed.request("/relay/feed/\(id)/hide", method: "POST") }

    /// 没读过的排前面，各自保持原来的顺序
    static func unreadFirst(_ items: [FeedItem], read: Set<String>) -> [FeedItem] {
        items.filter { !read.contains($0.id) } + items.filter { read.contains($0.id) }
    }
}

// MARK: - 小组件外观（黑白，和课表一致）

struct FeedBoardView: View {
    let box: FeedBox
    var read: Set<String> = []
    var now: Date = Date()
    /// 中号：标题只占一行
    var compact = false
    /// 预览图渲染不了 Link，关掉就只画内容
    var links = true
    var refresh: AnyView? = nil

    @Environment(\.colorScheme) private var scheme
    private var th: Theme { Theme(scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("关注").font(.system(size: 13, weight: .bold))
                Text("  " + count).font(.system(size: 10.5, weight: .medium).monospacedDigit()).foregroundStyle(th.fg.opacity(0.45))
                if let refresh { refresh.padding(.leading, 5) }
                Spacer(minLength: 0)
            }
            .padding(.bottom, 5)
            GeometryReader { geo in
                let fit = max(Int(geo.size.height / (compact ? 33 : 60)), 1)
                let list = Array(Feed.unreadFirst(box.items, read: read).prefix(fit))
                let h = min(geo.size.height / CGFloat(max(fit, 1)), compact ? 44 : 72)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(list) { i in
                        Group { if links { Link(destination: URL(string: "kebiao://feed/\(i.id)")!) { row(i) } } else { row(i) } }
                            .frame(maxWidth: .infinity, minHeight: h, maxHeight: h, alignment: .leading)
                            .overlay(alignment: .top) { Rectangle().fill(th.fg.opacity(0.09)).frame(height: 0.5) }
                    }
                }
            }
        }
        .foregroundStyle(th.fg)
    }

    private var count: String {
        let n = box.items.filter { !read.contains($0.id) }.count
        return n == 0 ? "都看过了" : "\(n) 条没看"
    }

    private func row(_ i: FeedItem) -> some View {
        let seen = read.contains(i.id)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(th.fg.opacity(seen ? 0 : 1)).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2.5 }
            VStack(alignment: .leading, spacing: 2) {
                Text(i.title).font(.system(size: compact ? 12.5 : 13.5, weight: .semibold)).lineLimit(compact ? 1 : 2)
                    .multilineTextAlignment(.leading)
                Text(i.meta(at: now)).font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundStyle(th.fg.opacity(0.5)).lineLimit(1)
            }
            .opacity(seen ? 0.5 : 1)
        }
    }
}
