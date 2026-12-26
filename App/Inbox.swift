import SwiftUI
import BackgroundTasks
import UserNotifications

/// AI 收件箱：快捷指令把截图发到 Cloudflare Worker，DeepSeek 识别出日程后放在这里等确认
struct InboxItem: Codable, Identifiable, Hashable {
    var id: String
    var created: String
    var note: String?
    var summary: [String]?
    var ops: [AdjustOp]
}

enum InboxClient {
    static let defaultURL = "https://kebiao.kkpcenluv.fun"
    static let refreshTaskID = "com.kael.kebiao.inbox"

    static var baseURL: String {
        let s = UserDefaults.standard.string(forKey: "inboxURL") ?? ""
        return s.isEmpty ? defaultURL : s
    }
    static var token: String { UserDefaults.standard.string(forKey: "inboxToken") ?? "" }
    static var enabled: Bool { !token.isEmpty }

    private static func request(_ path: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        guard let url = URL(string: baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) + path) else {
            throw URLError(.badURL)
        }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.httpMethod = method
        r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        if let body { r.httpBody = body; r.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type") }
        let (data, resp) = try await URLSession.shared.data(for: r)
        if let h = resp as? HTTPURLResponse, h.statusCode >= 300 {
            throw NSError(domain: "Inbox", code: h.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: String(data: data, encoding: .utf8) ?? "HTTP \(h.statusCode)"])
        }
        return data
    }

    struct List: Codable { var items: [InboxItem] }

    static func fetch() async throws -> [InboxItem] {
        guard enabled else { return [] }
        return try JSONDecoder().decode(List.self, from: try await request("/inbox")).items
    }

    /// 已经处理过、但服务器可能还没删掉的，避免重复弹出
    static var handled: [String] { UserDefaults.standard.stringArray(forKey: "inboxHandled") ?? [] }
    static func markHandled(_ id: String) {
        UserDefaults.standard.set(Array((handled + [id]).suffix(200)), forKey: "inboxHandled")
    }

    static func done(_ id: String) async {
        _ = try? await request("/inbox/\(id)/done", method: "POST")
    }

    /// 把当前课表（课名、时间、节次时间）告诉服务器，识别时能对上课程名和节次
    static func uploadContext(_ t: Timetable) async {
        guard enabled else { return }
        var lines = ["节次时间：" + t.periods.map { "第\($0.index)节 \($0.start)-\($0.end)" }.joined(separator: "，")]
        if let w = t.weekNumber(for: Date()) { lines.append("今天是第 \(w) 周") }
        lines.append("课程：")
        let term = t.activeTermIndex(on: Date()).map { t.terms[$0] }
        for c in (term?.courses ?? []).sorted(by: { ($0.weekday, $0.startPeriod) < ($1.weekday, $1.startPeriod) }) {
            var s = "- \(c.name)｜\(weekdayNames[c.weekday]) 第\(c.startPeriod)-\(c.endPeriod)节"
            if !c.location.isEmpty { s += "｜\(c.location)" }
            if !c.weeks.isEmpty { s += "｜第\(weeksText(c.weeks))周" }
            lines.append(s)
        }
        _ = try? await request("/context", method: "POST", body: lines.joined(separator: "\n").data(using: .utf8))
    }

    // MARK: 后台检查 + 本地通知

    static func scheduleRefresh() {
        let jw = JWCheck.enabled && JWCheck.base != nil
        guard enabled || Reminders.enabled || jw else { return }
        let req = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        let soon = Date(timeIntervalSinceNow: 15 * 60)
        req.earliestBeginDate = enabled ? soon : (jw ? max(soon, JWCheck.nextDue) : Date(timeIntervalSinceNow: 6 * 3600))
        try? BGTaskScheduler.shared.submit(req)
    }

    static func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// 后台被唤醒时：有新的待确认就发一条通知（同一条只提醒一次）
    static func backgroundCheck() async {
        scheduleRefresh()
        Reminders.reschedule(TimetableStore.load())
        if JWCheck.due() { await JWCheck.run(TimetableStore.load(), notify: true) }
        guard enabled, let items = try? await fetch(), !items.isEmpty else { return }
        var notified = Set(UserDefaults.standard.stringArray(forKey: "inboxNotified") ?? [])
        let fresh = items.filter { !notified.contains($0.id) }
        guard !fresh.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = "课表收到 \(fresh.count) 条待确认日程"
        content.body = fresh.flatMap { $0.summary ?? [$0.note ?? ""] }.prefix(3).joined(separator: "\n")
        content.sound = .default
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "inbox-\(fresh[0].id)", content: content, trigger: nil))
        fresh.forEach { notified.insert($0.id) }
        UserDefaults.standard.set(Array(notified.suffix(200)), forKey: "inboxNotified")
    }
}

struct InboxSettingsSection: View {
    @AppStorage("inboxURL") private var url = ""
    @AppStorage("inboxToken") private var token = ""
    @State private var status: String?

    var body: some View {
        Section {
            TextField(InboxClient.defaultURL, text: $url)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField("访问口令", text: $token)
            Button("测试连接") {
                status = "连接中…"
                Task {
                    do {
                        let items = try await InboxClient.fetch()
                        status = "✓ 连接成功，待确认 \(items.count) 条"
                        InboxClient.requestNotificationPermission()
                        InboxClient.scheduleRefresh()
                    } catch {
                        status = "✗ " + error.localizedDescription
                    }
                }
            }
            if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
        } header: { Text("AI 收件箱") } footer: {
            Text("用快捷指令把截图发到服务器，DeepSeek 识别出的日程会出现在这里等你确认。App 在后台会不定期检查并发通知（时间由系统决定）。「关注」页和它的小组件也用这个口令取数据。")
        }
    }
}
