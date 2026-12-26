import SwiftUI
import SafariServices
import WidgetKit

/// 关注的消息：几个页面共用一份
@MainActor final class FeedModel: ObservableObject {
    static let shared = FeedModel()

    @Published var box: FeedBox?
    @Published var read: Set<String>
    @Published var problem: String?
    /// 跳不到别的 App 时，在课表里打开网页
    @Published var opening: FeedItem?
    private var wanted: String?

    private init() {
        box = TimetableModel.demo ? .sample() : Feed.cached
        read = TimetableModel.demo ? ["s2", "s4"] : Feed.readIDs
    }

    func isRead(_ i: FeedItem) -> Bool { read.contains(i.id) }
    var unread: [FeedItem] { (box?.items ?? []).filter { !read.contains($0.id) } }

    func load() async {
        guard !TimetableModel.demo else { return }
        NodeFeed.share(url: InboxClient.baseURL, token: InboxClient.token)
        guard InboxClient.enabled else { box = nil; problem = nil; return }
        do {
            let new = try await Feed.fetch()
            let changed = new.items != box?.items
            withAnimation { box = new; problem = nil }
            // 服务器上已经没有的，不用再记着读过
            let kept = read.intersection(new.items.map(\.id))
            if kept != read { read = kept; Feed.saveRead(kept) }
            if changed { WidgetCenter.shared.reloadTimelines(ofKind: Feed.widgetKind) }
            if let w = wanted { wanted = nil; if let i = new.items.first(where: { $0.id == w }) { open(i) } }
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch { problem = error.localizedDescription }
    }

    func open(_ i: FeedItem) {
        mark([i.id])
        guard let u = i.link else { return }
        Task {
            // 先按网址直接跳到装好的 App（X、Threads、Linux.do、GitHub 都认自己的网址）
            if await UIApplication.shared.open(u, options: [.universalLinksOnly: true]) { return }
            for s in i.appLinks { if await UIApplication.shared.open(s) { return } }
            opening = i // 没装那个 App，或者是普通网站：在课表里打开网页
        }
    }
    /// 从小组件点进来
    func open(id: String) {
        if let i = (box?.items ?? []).first(where: { $0.id == id }) ?? Feed.cached?.items.first(where: { $0.id == id }) { open(i) } else { wanted = id }
    }
    func mark(_ ids: [String]) {
        let new = read.union(ids)
        guard new != read else { return }
        withAnimation { read = new }
        guard !TimetableModel.demo else { return }
        Feed.saveRead(new)
        WidgetCenter.shared.reloadTimelines(ofKind: Feed.widgetKind)
    }

    /// 不感兴趣：先从列表拿掉；服务器没成功就放回来
    func hide(_ i: FeedItem) {
        guard let old = box else { return }
        withAnimation { box?.items.removeAll { $0.id == i.id } }
        guard !TimetableModel.demo else { return }
        Task {
            do {
                try await Feed.hide(i.id)
                if let b = box { Feed.cache(b) }
                WidgetCenter.shared.reloadTimelines(ofKind: Feed.widgetKind)
            } catch {
                withAnimation { box = old; problem = "没隐藏成功：" + error.localizedDescription }
            }
        }
    }

    func saveTopics(_ topics: [String]) async throws {
        guard !TimetableModel.demo else { box?.topics = topics; return }
        let saved = try await Feed.saveTopics(topics)
        var b = box ?? FeedBox(updated: nil, topics: [], items: [])
        b.topics = saved
        box = b
        Feed.cache(b)
    }
}

/// 关注：消息和节点，都是 Muse 投来的
struct FollowView: View {
    @Binding var pane: String
    @State private var topics = false

    var body: some View {
        NavigationStack {
            Group {
                if pane == "nodes" { NodesPane { picker } } else { FeedPane(editTopics: { topics = true }) { picker } }
            }
            .background(AppBackground())
            .navigationTitle("关注")
            .toolbar {
                if pane != "nodes" && (InboxClient.enabled || TimetableModel.demo) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { topics = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("关注的主题")
                    }
                }
            }
            .modifier(SettingsButton())
            .sheet(isPresented: $topics) { TopicsView() }
        }
    }

    private var picker: some View {
        Picker("显示", selection: $pane) {
            Text("消息").tag("feed")
            Text("节点").tag("nodes")
        }
        .pickerStyle(.segmented)
    }
}

private struct FeedPane<Top: View>: View {
    var editTopics: () -> Void
    @ViewBuilder var top: Top
    @ObservedObject private var feed = FeedModel.shared
    @AppStorage("inboxToken") private var token = ""
    @State private var topic: String?

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            ScrollView {
                LazyVStack(spacing: 10) {
                    top
                    if let b = feed.box, !b.items.isEmpty {
                        if b.usedTopics.count > 1 { chips(b) }
                        status(b)
                        ForEach(b.days(at: ctx.date, topic: shown(b)), id: \.title) { d in
                            SectionTitle(d.title)
                            ForEach(d.items) { FeedCard(item: $0, now: ctx.date) }
                        }
                    } else { empty }
                }
                .padding()
                .padding(.bottom, 40)
            }
            .refreshable { await feed.load() }
        }
        .task(id: token) { await feed.load() }
    }

    /// 选中的主题已经没有消息时，回到全部
    private func shown(_ b: FeedBox) -> String? { topic.flatMap { b.usedTopics.contains($0) ? $0 : nil } }

    private func chips(_ b: FeedBox) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("全部", on: shown(b) == nil) { topic = nil }
                ForEach(b.usedTopics, id: \.self) { t in chip(t, on: shown(b) == t) { topic = t } }
            }
        }
        .scrollClipDisabled()
    }
    private func chip(_ t: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { act() } } label: {
            Text(t).font(.subheadline.weight(.semibold)).lineLimit(1)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(on ? Color.inverse : Color.primary)
                .background(on ? Color.primary : Color.primary.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func status(_ b: FeedBox) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                let n = feed.unread.count
                Text(n == 0 ? "都看过了" : "\(n) 条没看").monospacedDigit()
                Spacer()
                if n > 0 { Button("全部已读") { feed.mark(b.items.map(\.id)) }.fontWeight(.semibold).foregroundStyle(.primary) }
            }
            if let p = feed.problem { Text("刚才没刷新成功：\(p)") }
        }
        .font(.subheadline).foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var empty: some View {
        if !InboxClient.enabled {
            note("还没有填口令", "到设置里的「AI 收件箱」填好访问口令，这里就能收到 Muse 投来的消息。")
        } else if let p = feed.problem {
            note("没取到", p)
        } else if let b = feed.box {
            if b.topics.isEmpty {
                note("先写下你想关注什么", "Muse 会按这些主题去找新消息，投到这里。") {
                    Button { editTopics() } label: { Text("添加主题").frame(maxWidth: .infinity) }
                        .glassButtonStyle(prominent: true).controlSize(.large)
                }
            } else {
                note("还没有消息", "主题已经存好。把投递站上「关注的消息」那段话发给 Muse，它就会开始收集。") { MuseLink() }
            }
        } else { note("正在取…", "") }
    }
    private func note(_ title: String, _ text: String, @ViewBuilder _ action: () -> some View = { EmptyView() }) -> some View {
        VStack(spacing: 10) {
            Text(title).font(.headline)
            if !text.isEmpty { Text(text).font(.footnote).foregroundStyle(.secondary) }
            action()
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity).padding(22).glassCard(cornerRadius: 22)
    }
}

private struct FeedCard: View {
    let item: FeedItem
    let now: Date
    @ObservedObject private var feed = FeedModel.shared

    var body: some View {
        let seen = feed.isRead(item)
        Button { feed.open(item) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if !seen { Circle().fill(Color.primary).frame(width: 7, height: 7).accessibilityLabel("没看") }
                    Text(item.meta(at: now)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.trailing, 34)
                Text(item.title).font(.body.weight(.semibold))
                if !item.summary.isEmpty { Text(item.summary).font(.subheadline).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(seen ? 0.55 : 1)
            .padding(16)
            .contentShape(Rectangle())
            .glassCard(cornerRadius: 20, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityHint(item.site.map { "在 \($0) 里看原文" } ?? "看原文")
        .overlay(alignment: .topTrailing) {
            Menu {
                if let u = item.link {
                    ShareLink(item: u) { Label("分享", systemImage: "square.and.arrow.up") }
                    Button { UIPasteboard.general.url = u } label: { Label("复制链接", systemImage: "link") }
                }
                Button { feed.hide(item) } label: { Label("不感兴趣", systemImage: "hand.thumbsdown") }
            } label: {
                Image(systemName: "ellipsis").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("更多")
        }
    }
}

/// 「今天」页：最近两天没看的，最多三条
struct FeedTodaySection: View {
    let now: Date
    var more: () -> Void
    @ObservedObject private var feed = FeedModel.shared

    var body: some View {
        let list = feed.unread.filter { now.timeIntervalSince($0.arrived) < 2 * 86400 }
        if !list.isEmpty {
            HStack {
                SectionTitle("关注")
                Button("全部") { more() }.font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                ForEach(Array(list.prefix(3).enumerated()), id: \.element.id) { n, i in
                    if n > 0 { Divider().padding(.leading, 16) }
                    Button { feed.open(i) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(i.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                            Text(i.meta(at: now)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .glassCard(cornerRadius: 20)
        }
    }
}

/// 编辑关注的主题。存在服务器上，Muse 每次收集前会读
struct TopicsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var feed = FeedModel.shared
    @State private var topics: [String]?
    @State private var text = ""
    @State private var saving = false
    @State private var problem: String?
    @FocusState private var typing: Bool

    /// 还没从服务器取到时不让改，免得把已有的主题盖掉
    private var list: [String]? { topics ?? feed.box?.topics }

    var body: some View {
        NavigationStack {
            Form {
                if let list {
                    Section {
                        ForEach(list, id: \.self) { t in
                            HStack {
                                Text(t)
                                Spacer()
                                Button { withAnimation { topics = list.filter { $0 != t } } } label: { Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
                                    .buttonStyle(.borderless).accessibilityLabel("删掉\(t)")
                            }
                        }
                        HStack {
                            TextField("比如：芯片行业的重要新闻", text: $text).focused($typing).submitLabel(.done).onSubmit { add(); typing = true }
                            Button("添加") { add() }.buttonStyle(.borderless).fontWeight(.semibold).disabled(trimmed.isEmpty)
                        }
                    } footer: {
                        Text("写得越具体，找来的越准。改完存好，Muse 下一次收集就按新的来。")
                    }
                    Section { MuseLink() } footer: { Text("第一次用要把投递站上「关注的消息」那段话发给 Muse。以后改主题不用再发。") }
                } else {
                    Section { Text(feed.problem ?? "正在取…").foregroundStyle(.secondary) }
                }
                if let problem { Section { Text("没存上：\(problem)") } }
            }
            .navigationTitle("关注的主题")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(saving ? "正在存…" : "存") { save() }.disabled(saving || list == nil) }
            }
            .task { if feed.box == nil { await feed.load() } }
        }
    }

    private var trimmed: String { String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100)) }
    private func add() {
        guard !trimmed.isEmpty, let list else { return }
        withAnimation { topics = list.contains(trimmed) ? list : list + [trimmed] }
        text = ""
    }
    private func save() {
        add() // 输入框里还没点「添加」的也算
        guard let list else { return }
        saving = true; problem = nil
        Task {
            do { try await feed.saveTopics(list); dismiss() } catch { problem = error.localizedDescription }
            saving = false
        }
    }
}

/// 打开投递站，上面有发给 Muse 的话
struct MuseLink: View {
    var body: some View {
        if let u = URL(string: InboxClient.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) + "/relay/") {
            Link(destination: u) { Label("打开投递站", systemImage: "arrow.up.right").font(.body.weight(.semibold)) }
        }
    }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ c: SFSafariViewController, context: Context) {}
}
