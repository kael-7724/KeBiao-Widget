import SwiftUI
import WidgetKit

/// 节点：Muse 每小时投来的一份
struct NodesView: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("inboxToken") private var token = ""
    @State private var board: NodeBoard? = TimetableModel.demo ? .sample() : NodeFeed.cached
    @State private var problem: String?
    @State private var copied: String?

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { ctx in
                ScrollView {
                    VStack(spacing: 10) {
                        if let b = board {
                            header(b, ctx.date)
                            ForEach(b.rows) { row($0, b) }
                        } else { empty }
                    }
                    .padding()
                    .padding(.bottom, 40)
                }
                .refreshable { await load() }
            }
            .background(AppBackground())
            .navigationTitle("节点")
            .modifier(SettingsButton())
            // 停在这一页时每 5 分钟看一次有没有新的；切走就停
            .task(id: "\(token)-\(scenePhase == .active)") {
                guard scenePhase == .active, !TimetableModel.demo else { return }
                while !Task.isCancelled {
                    await load()
                    try? await Task.sleep(nanoseconds: 300_000_000_000)
                }
            }
        }
    }

    private func load() async {
        guard !TimetableModel.demo else { return }
        NodeFeed.share(url: InboxClient.baseURL, token: InboxClient.token)
        guard InboxClient.enabled else { board = nil; problem = nil; return }
        do {
            let new = try await NodeFeed.fetch()
            if new.updated != board?.updated { WidgetCenter.shared.reloadTimelines(ofKind: "NodesWidget") }
            withAnimation { board = new; problem = nil }
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch { problem = error.localizedDescription }
    }

    private func header(_ b: NodeBoard, _ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(b.updatedText(at: now) + "，共 \(b.rows.count) 组").monospacedDigit()
                Spacer()
            }
            .foregroundStyle(.secondary)
            if b.isStale(at: now) { Text("超过两小时没有新数据了，看看 Muse 有没有停。").fontWeight(.semibold) }
            if let problem { Text("刚才没刷新成功：\(problem)").foregroundStyle(.secondary) }
        }
        .font(.subheadline)
    }

    private func row(_ r: NodeBoard.Row, _ b: NodeBoard) -> some View {
        Button { copy(r) } label: {
            HStack(spacing: 14) {
                Text(r.no).font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .frame(width: 42, height: 42)
                    .background(Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(r.place).font(.body.weight(.semibold)).lineLimit(1)
                    ForEach(copied == r.no ? ["已复制"] : r.ips, id: \.self) { ip in
                        Text(ip).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer(minLength: 4)
                value(r.a, 0, b); value(r.b, 1, b)
            }
            .padding(14)
            .contentShape(Rectangle())
            .glassCard(cornerRadius: 20, interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityHint("复制 IP")
    }

    private func value(_ v: Double?, _ i: Int, _ b: NodeBoard) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            (Text(NodeBoard.number(v)).font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
             + Text(v == nil ? "" : b.unit(i)).font(.caption2).foregroundStyle(.secondary))
                .opacity(v == nil ? 0.35 : 1)
            if !b.label(i).isEmpty { Text(b.label(i)).font(.caption2).foregroundStyle(.secondary) }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .frame(width: 56, alignment: .trailing)
    }

    private func copy(_ r: NodeBoard.Row) {
        UIPasteboard.general.string = r.ips.joined(separator: "\n")
        withAnimation { copied = r.no }
        Task {
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            if copied == r.no { withAnimation { copied = nil } }
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Text(InboxClient.enabled ? "还没有数据" : "还没有填口令").font(.headline)
            Text(InboxClient.enabled ? (problem ?? "正在取…") : "到设置里的「AI 收件箱」填好访问口令，这里和小组件会自动显示。")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity).padding(22).glassCard(cornerRadius: 22)
    }
}
