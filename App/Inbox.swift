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
    static let defaultURL = "https://kebiao.kkpcenluv.luv"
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

    static func done(_ id: String) async {
        _ = try? await request("/inbox/\(id)/done", method: "POST")
    }

    /// 把当前课表（课名、时间、节次时间）告诉服务器，识别时能对上课程名和节次
    static func uploadContext(_ t: Timetable) async {
        guard enabled else { return }
        var lines = ["节次时间：" + t.periods.map { "第\($0.index)节 \($0.start)-\($0.end)" }.joined(separator: "，")]
        if let w = t.weekNumber(for: Date()) { lines.append("今天是第 \(w) 周") }
        lines.append("课程：")
        for c in t.courses.sorted(by: { ($0.weekday, $0.startPeriod) < ($1.weekday, $1.startPeriod) }) {
            var s = "- \(c.name)｜\(weekdayNames[c.weekday]) 第\(c.startPeriod)-\(c.endPeriod)节"
            if !c.location.isEmpty { s += "｜\(c.location)" }
            if !c.weeks.isEmpty { s += "｜第\(weeksText(c.weeks))周" }
            lines.append(s)
        }
        _ = try? await request("/context", method: "POST", body: lines.joined(separator: "\n").data(using: .utf8))
    }

    // MARK: 后台检查 + 本地通知

    static func scheduleRefresh() {
        guard enabled else { return }
        let req = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }

    static func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// 后台被唤醒时：有新的待确认就发一条通知（同一条只提醒一次）
    static func backgroundCheck() async {
        scheduleRefresh()
        guard let items = try? await fetch(), !items.isEmpty else { return }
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

/// 一条待确认日程的确认页
struct InboxSheet: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    let item: InboxItem
    var onFinish: () -> Void

    var body: some View {
        NavigationStack {
            List {
                if let note = item.note, !note.isEmpty {
                    Section("截图内容") { Text(note) }
                }
                Section("将要添加 \(item.ops.count) 项") {
                    ForEach(Array(item.ops.enumerated()), id: \.offset) { _, o in
                        Text(AdjustCode.describe(o)).font(.callout)
                    }
                }
                if let s = item.summary, s.contains(where: { $0.contains("估计") }) {
                    Section { Text("部分结束时间是 AI 估计的，可以导入后在首页长按删除再手动调整。").font(.footnote) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("AI 识别的日程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("忽略", role: .destructive) {
                        Task { await InboxClient.done(item.id) }
                        onFinish(); dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        model.timetable = AdjustCode.apply(AdjustPayload(v: 1, note: item.note, ops: item.ops),
                                                           to: model.timetable)
                        Task { await InboxClient.done(item.id) }
                        onFinish(); dismiss()
                    }.bold()
                }
            }
            .interactiveDismissDisabled()
        }
    }
}

/// 设置页里的「AI 收件箱」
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
            Text("用快捷指令把截图发到服务器，DeepSeek 识别出的日程会出现在这里等你确认。App 在后台会不定期检查并发通知（时间由系统决定）。")
        }
    }
}
