import SwiftUI
import WidgetKit

/// Muse 每小时投来的一份节点数据
struct NodeBoard: Codable, Equatable {
    struct Row: Codable, Hashable, Identifiable {
        var no: String
        var ips: [String]
        var place: String
        var a: Double?
        var b: Double?
        var id: String { no }
        var ipText: String { ips.count > 1 ? "\(ips[0]) 等 \(ips.count) 个" : (ips.first ?? "") }
    }
    /// 毫秒时间戳
    var updated: Double
    var labels: [String]
    var units: [String]
    var rows: [Row]

    var date: Date { Date(timeIntervalSince1970: updated / 1000) }
    var hasLabels: Bool { labels.contains { !$0.isEmpty } }
    func label(_ i: Int) -> String { i < labels.count ? labels[i] : "" }
    func unit(_ i: Int) -> String { i < units.count ? units[i] : "" }
    /// 正常一小时一次，超过两小时没来就提醒
    func isStale(at now: Date) -> Bool { now.timeIntervalSince(date) > 2 * 3600 }

    static func number(_ v: Double?) -> String {
        guard let v else { return "–" }
        return v == v.rounded() && abs(v) < 1e9 ? String(Int(v)) : String(format: "%.1f", v)
    }

    /// 「14:05 更新」；不是今天的带上日期
    func updatedText(at now: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = Calendar.current.isDate(date, inSameDayAs: now) ? "HH:mm" : "M月d日 HH:mm"
        return f.string(from: date) + " 更新"
    }

    /// 示例（文档专用的保留 IP 段，不是真实地址）
    static func sample(now: Date = Date()) -> NodeBoard {
        let d: [(String, Double?, Double?)] = [("日本 东京", 95, 92), ("新加坡", 91, 88), ("中国香港", 72, 64), ("美国 洛杉矶", 78, 81), ("韩国 首尔", 86, 90),
                                               ("德国 法兰克福", 83, 77), ("英国 伦敦", 80, nil), ("日本 大阪", 89, 85), ("加拿大 多伦多", 74, 70), ("澳大利亚 悉尼", 100, 95)]
        return NodeBoard(updated: now.addingTimeInterval(-720).timeIntervalSince1970 * 1000, labels: ["评分 1", "评分 2"], units: ["", ""],
                         rows: d.enumerated().map { i, x in Row(no: "\(i + 1)", ips: i == 3 ? ["198.51.100.24", "198.51.100.25"] : ["203.0.113.\(17 * i + 8)"], place: x.0, a: x.1, b: x.2) })
    }
}

/// 从服务器取数据。App 和小组件都用：小组件自己会联网刷新，不用等 App 打开
enum NodeFeed {
    struct Config: Codable, Equatable { var url: String; var token: String }
    static let cacheName = "nodes.json", configName = "nodes-config.json"

    // MARK: 本地存取（App Group 里各写一份）

    private static func dirs() -> [URL] {
        TimetableStore.accessibleContainers.map(\.url) + [TimetableStore.localURL.deletingLastPathComponent()]
    }
    static func write<T: Encodable>(_ v: T, _ name: String) {
        guard let d = try? JSONEncoder().encode(v) else { return }
        for u in dirs() { try? d.write(to: u.appendingPathComponent(name), options: .atomic) }
    }
    static func read<T: Decodable>(_ type: T.Type, _ name: String) -> [T] {
        dirs().compactMap { try? Data(contentsOf: $0.appendingPathComponent(name)) }.compactMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    static var cached: NodeBoard? { read(NodeBoard.self, cacheName).max { $0.updated < $1.updated } }
    static var config: Config? { read(Config.self, configName).first { !$0.token.isEmpty } }

    /// App 把服务器地址和口令交给小组件；口令清空时一起删掉。返回有没有变化
    @discardableResult
    static func share(url: String, token: String) -> Bool {
        let new = Config(url: url, token: token)
        guard config != (token.isEmpty ? nil : new) else { return false }
        if token.isEmpty { for u in dirs() { for n in [configName, cacheName, Feed.cacheName, Feed.readName] { try? FileManager.default.removeItem(at: u.appendingPathComponent(n)) } } }
        else { write(new, configName) }
        return true
    }

    // MARK: 联网

    struct Problem: LocalizedError { var text: String; var errorDescription: String? { text } }
    private struct Failure: Decodable { var error: String }

    static func parse(_ data: Data) -> NodeBoard? { try? JSONDecoder().decode(NodeBoard.self, from: data) }

    /// 带口令访问服务器，出错时把服务器说的原因抛出来
    static func request(_ path: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        guard let c = config else { throw Problem(text: "还没有填访问口令") }
        guard let url = URL(string: c.url.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) + path) else { throw Problem(text: "服务器地址不对") }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        r.httpMethod = method
        r.httpBody = body
        if body != nil { r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        r.setValue("Bearer " + c.token, forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: r)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw Problem(text: (try? JSONDecoder().decode(Failure.self, from: data))?.error ?? "服务器没有返回数据")
        }
        return data
    }

    static func fetch() async throws -> NodeBoard {
        guard let board = parse(try await request("/relay/nodes")) else { throw Problem(text: "服务器返回的内容看不懂") }
        write(board, cacheName)
        return board
    }

    /// 取最新的并刷新小组件，返回一句结果；没取到就说明原因，不抛错
    static func refresh() async -> String {
        do {
            let b = try await fetch()
            WidgetCenter.shared.reloadTimelines(ofKind: "NodesWidget")
            return "\(b.rows.count) 组，" + b.updatedText(at: Date())
        } catch { return error.localizedDescription }
    }

    /// 小组件下次什么时候来取：下一份预计到达后两分钟；已经迟到就半小时后再看
    static func nextCheck(after board: NodeBoard?, now: Date = Date()) -> Date {
        guard let board else { return now.addingTimeInterval(1800) }
        let due = board.date.addingTimeInterval(62 * 60)
        return due > now.addingTimeInterval(300) ? due : now.addingTimeInterval(1800)
    }
}

// MARK: - 小组件外观（黑白，和课表一致）

struct NodeBoardView: View {
    enum Style { case list, compact }
    let board: NodeBoard
    var style: Style = .list
    var now: Date = Date()
    /// 小组件里放刷新按钮
    var refresh: AnyView? = nil

    @Environment(\.colorScheme) private var scheme
    private var th: Theme { Theme(scheme) }
    private let numW: CGFloat = 54

    var body: some View {
        VStack(spacing: 0) {
            header
            if style == .list { list } else { compact }
        }
        .foregroundStyle(th.fg)
    }

    private var stale: Bool { board.isStale(at: now) }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("节点").font(.system(size: 13, weight: .bold))
            Text("  " + board.updatedText(at: now) + (stale ? "，已过时" : ""))
                .font(.system(size: 10.5, weight: stale ? .bold : .medium).monospacedDigit())
                .foregroundStyle(th.fg.opacity(stale ? 0.9 : 0.45))
                .lineLimit(1)
            if let refresh { refresh.padding(.leading, 5) }
            Spacer(minLength: 4)
            if style == .list {
                ForEach(0..<2, id: \.self) { i in
                    Text(board.label(i)).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(th.fg.opacity(0.45))
                        .lineLimit(1).minimumScaleFactor(0.7).frame(width: numW, alignment: .trailing)
                }
            } else if board.hasLabels {
                Text(board.labels.filter { !$0.isEmpty }.joined(separator: " / "))
                    .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(th.fg.opacity(0.45)).lineLimit(1)
            }
        }
        .padding(.bottom, 5)
    }

    private func badge(_ no: String, _ size: CGFloat) -> some View {
        Text(no).font(.system(size: size * 0.52, weight: .bold, design: .rounded).monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.6)
            .frame(width: size, height: size)
            .background(th.blockFill, in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
    }

    // 大号：每组一行，放得下 IP
    private var list: some View {
        GeometryReader { geo in
            let n = max(board.rows.count, 1)
            let fit = min(n, max(Int(geo.size.height / 28), 1))
            let h = min(geo.size.height / CGFloat(fit), 50)
            VStack(spacing: 0) {
                ForEach(board.rows.prefix(fit)) { r in
                    HStack(spacing: 9) {
                        badge(r.no, min(h - 7, 28))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(r.place).font(.system(size: h > 38 ? 14 : 12.5, weight: .semibold))
                            Text(r.ipText).font(.system(size: h > 38 ? 11 : 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(th.fg.opacity(0.5)).truncationMode(.middle)
                        }
                        .lineLimit(1)
                        Spacer(minLength: 4)
                        HStack(spacing: 0) { value(r.a, 0, h); value(r.b, 1, h) }
                    }
                    .frame(height: h)
                    .overlay(alignment: .top) { Rectangle().fill(th.fg.opacity(0.09)).frame(height: 0.5) }
                }
            }
        }
    }

    private func value(_ v: Double?, _ i: Int, _ h: CGFloat) -> some View {
        (Text(NodeBoard.number(v)).font(.system(size: h > 38 ? 18 : 15, weight: .bold, design: .rounded).monospacedDigit())
         + Text(v == nil ? "" : board.unit(i)).font(.system(size: 9, weight: .medium)).foregroundStyle(th.fg.opacity(0.5)))
            .foregroundStyle(th.fg.opacity(v == nil ? 0.3 : 1))
            .lineLimit(1).minimumScaleFactor(0.6)
            .frame(width: numW, alignment: .trailing)
    }

    // 中号：两列，每列五组
    private var compact: some View {
        let rows = Array(board.rows.prefix(10)), half = (rows.count + 1) / 2
        return HStack(spacing: 14) {
            column(Array(rows.prefix(half)), of: half)
            Rectangle().fill(th.fg.opacity(0.12)).frame(width: 0.5)
            column(Array(rows.dropFirst(half)), of: half)
        }
    }
    private func column(_ rows: [NodeBoard.Row], of count: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { r in
                HStack(spacing: 6) {
                    badge(r.no, 17)
                    Text(r.place.split(separator: " ").last.map(String.init) ?? r.place)
                        .font(.system(size: 11.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 2)
                    Text(NodeBoard.number(r.a)).frame(width: 27, alignment: .trailing)
                    Text(NodeBoard.number(r.b)).frame(width: 27, alignment: .trailing)
                }
                .font(.system(size: 12.5, weight: .bold, design: .rounded).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxHeight: .infinity)
            }
            if rows.count < count { ForEach(0..<(count - rows.count), id: \.self) { _ in Color.clear.frame(maxHeight: .infinity) } }
        }
    }
}

struct NodeEmptyView: View {
    let text: String
    var icon = "network"
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title2)
            Text(text).font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
