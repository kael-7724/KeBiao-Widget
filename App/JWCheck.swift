import SwiftUI
import UserNotifications
import WebKit

/// 每半天去教务看一次有没有新成绩、调课通知、考试变动。
/// 有就发通知，内容先放着，等你在 App 里确认才写进课表。
enum JWCheck {
    static let interval: TimeInterval = 12 * 3600
    private static let d = UserDefaults.standard

    static var enabled: Bool { d.object(forKey: "jwCheck") as? Bool ?? true }
    /// 上次在 App 里同步成功的教务地址，如 https://jwxt.example.edu.cn/jwglxt
    static var base: URL? { d.string(forKey: "jwBase").flatMap(URL.init(string:)) }
    static func remember(_ page: URL?) {
        guard let page, page.scheme == "https", let host = page.host,
              let root = page.pathComponents.dropFirst().first, root.hasSuffix("jwglxt") else { return }
        d.set("https://" + host + (page.port.map { ":\($0)" } ?? "") + "/" + root, forKey: "jwBase")
    }

    static var last: Date? { d.object(forKey: "jwCheckLast") as? Date }
    static var status: String { d.string(forKey: "jwCheckStatus") ?? "" }
    /// 满半天，而且离上次尝试至少两小时（没查成时不会一直重试）
    static func due(_ now: Date = Date()) -> Bool {
        let tried = d.object(forKey: "jwCheckTried") as? Date
        return enabled && base != nil && (last.map { now.timeIntervalSince($0) >= interval } ?? true) && (tried.map { now.timeIntervalSince($0) >= 2 * 3600 } ?? true)
    }
    static var nextDue: Date { (last ?? Date()).addingTimeInterval(interval) }

    // MARK: 待确认的更新

    struct Pending: Codable { var lines: [String]; var json: String; var result: SyncResult? { SyncResult.parse(json) } }
    private static var file: URL { TimetableStore.localURL.deletingLastPathComponent().appendingPathComponent("jw-pending.json") }
    static var pending: Pending? { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Pending.self, from: $0) } }
    static func clear() { try? FileManager.default.removeItem(at: file) }

    // MARK: 检查

    /// 返回这次有没有真的查成
    @discardableResult
    static func run(_ t: Timetable, notify: Bool) async -> Bool {
        guard let base, t.lastSync != nil else { return false }
        d.set(Date(), forKey: "jwCheckTried")
        let cfg = URLSessionConfiguration.ephemeral
        for c in await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        where base.host.map({ $0 == c.domain || $0.hasSuffix("." + c.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))) }) == true {
            cfg.httpCookieStorage?.setCookie(c)
        }
        let session = URLSession(configuration: cfg)
        defer { session.finishTasksAndInvalidate() }
        do {
            let client = JWClient(base: base, session: session)
            let text: String
            do { text = try await client.fetch() } catch JWClient.Problem.needsLogin {
                guard try await login(base, session, notify: notify) else { return false }
                text = try await client.fetch()
            }
            guard let r = SyncResult.parse(text) else { throw JWClient.Problem.needsLogin }
            d.set(Date(), forKey: "jwCheckLast")
            let lines = SyncMerge.news(r, against: t)
            d.set(lines.isEmpty ? "没有更新" : "有 \(lines.count) 项更新", forKey: "jwCheckStatus")
            if lines.isEmpty { clear() } else {
                if let data = try? JSONEncoder().encode(Pending(lines: lines, json: text)) { try? data.write(to: file, options: .atomic) }
                if notify { await send(lines) }
            }
            return true
        } catch JWClient.Problem.needsLogin {
            d.set("登录过期了，没查成。存一个自动登录的账号，以后就能自己查", forKey: "jwCheckStatus")
        } catch {
            d.set("网络不通，没查成", forKey: "jwCheckStatus")
        }
        return false
    }

    /// 用保存的账号登录，只试一次。没成功时把原因写进 status，返回 false
    private static func login(_ base: URL, _ session: URLSession, notify: Bool) async throws -> Bool {
        guard let host = base.host else { return false }
        // 只用和这个教务有关的账号：教务自己的登录页，或登录后会跳回这个教务的统一认证
        let all = LoginVault.hosts().compactMap { h in LoginVault.load(h).map { (h, $0) } }
        guard let (site, saved) = all.first(where: { $0.0 == host }) ?? all.first(where: { $0.1.page?.contains(host) == true }) else { throw JWClient.Problem.needsLogin }
        guard saved.paused != true else { d.set("自动登录已停用，没查成。请更新保存的密码", forKey: "jwCheckStatus"); return false }
        guard let page = saved.page.flatMap(URL.init(string:)), page.host == site else { throw JWClient.Problem.needsLogin }
        switch await JWLogin(session: session).login(page: page, user: saved.user, password: saved.password) {
        case .ok: return true
        case .offline: throw JWClient.Problem.offline
        case .unsupported: throw JWClient.Problem.needsLogin
        case .human(let why): d.set("这次\(why)，没查成。你登录一次教务就好", forKey: "jwCheckStatus")
        case .rejected(let why):
            var v = saved; v.paused = true
            LoginVault.save(v, site)
            d.set("自动登录没成功：\(why)。已停用，请更新保存的密码", forKey: "jwCheckStatus")
            if notify {
                let c = UNMutableNotificationContent()
                c.title = "教务自动登录已停用"; c.body = "\(why)。打开课表更新密码后会继续检查。"; c.sound = .default
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "jw-login", content: c, trigger: nil))
            }
        }
        return false
    }

    /// 同一条更新只通知一次。锁屏上只写课名，不写分数
    private static func send(_ lines: [String]) async {
        let told = Set(d.stringArray(forKey: "jwNotified") ?? []), fresh = lines.filter { !told.contains($0) }
        guard !fresh.isEmpty else { return }
        let c = UNMutableNotificationContent()
        c.title = "教务有 \(fresh.count) 项更新"
        c.body = fresh.prefix(4).joined(separator: "\n")
        c.sound = .default
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "jw-news", content: c, trigger: nil))
        d.set(Array((Array(told) + fresh).suffix(300)), forKey: "jwNotified")
    }
}

/// 「今天」页顶上的提示卡
struct JWNewsCard: View {
    @EnvironmentObject var model: TimetableModel
    @State private var show: SyncBox?
    var body: some View {
        Group {
            if let p = model.jwNews {
                VStack(alignment: .leading, spacing: 8) {
                    Text("教务有更新").font(.headline)
                    ForEach(p.lines.prefix(4), id: \.self) { Text($0).font(.subheadline) }
                    if p.lines.count > 4 { Text("还有 \(p.lines.count - 4) 项").font(.caption).foregroundStyle(.secondary) }
                    HStack {
                        Button { if let r = p.result { show = SyncBox(result: r) } } label: { Text("查看并更新").frame(maxWidth: .infinity) }.glassButtonStyle(prominent: true)
                        Button("忽略") { JWCheck.clear(); withAnimation { model.jwNews = nil } }.glassButtonStyle()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16).glassCard(cornerRadius: 22)
            }
        }
        .sheet(item: $show) { SyncPreview(result: $0.result) {}.environmentObject(model) }
    }
}
