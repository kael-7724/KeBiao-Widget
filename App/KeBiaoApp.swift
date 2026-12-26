import SwiftUI
import WidgetKit

@main
struct KeBiaoApp: App {
    @StateObject private var model = TimetableModel()
    @AppStorage("appearance") private var appearance = "system"

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(appearance == "dark" ? .dark : (appearance == "light" ? .light : nil))
                .tint(.primary)
        }
        .backgroundTask(.appRefresh(InboxClient.refreshTaskID)) {
            await InboxClient.backgroundCheck()
        }
    }
}

extension Color {
    /// 主文字色的反色：深色模式是黑，浅色模式是白
    static let inverse = Color(uiColor: .systemBackground)
    /// 开关打开时的底色：深色模式不能用纯白，否则和白色圆钮混在一起
    static let switchOn = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.55, alpha: 1) : .black })
}

@MainActor final class TimetableModel: ObservableObject {
    struct Undo: Equatable { let id = UUID(); let label: String; let previous: Timetable
        static func == (a: Undo, b: Undo) -> Bool { a.id == b.id } }

    @Published var timetable: Timetable { didSet { scheduleSave() } }
    @Published var undo: Undo?
    /// 后台查到、还没确认的教务更新
    @Published var jwNews: JWCheck.Pending?
    @Published var jwChecking = false
    private var saveTask: Task<Void, Never>?
    private var dirty = false

    /// 截图用：带 -demo 启动时只显示虚构的示例数据，不读写真实课表
    static let demo = CommandLine.arguments.contains("-demo")

    init() { timetable = Self.demo ? DefaultSchedule.sample() : TimetableStore.load() }

    /// 连续修改（比如改节次时间时一个字一个字地打）合并成一次保存，不会每敲一下都刷新小组件
    private func scheduleSave() {
        dirty = true
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }
    func flush() {
        guard dirty, !Self.demo else { return }
        dirty = false
        saveTask?.cancel()
        TimetableStore.save(timetable)
        WidgetCenter.shared.reloadAllTimelines()
        Reminders.reschedule(timetable)
    }

    /// 可以撤销的修改：底部会出现「撤销」
    func change(_ label: String, _ body: (inout Timetable) -> Void) {
        let old = timetable
        var t = timetable
        body(&t)
        timetable = t
        withAnimation(.snappy) { undo = Undo(label: label, previous: old) }
        let id = undo?.id
        Task {
            try? await Task.sleep(nanoseconds: 7_000_000_000)
            if undo?.id == id { withAnimation(.snappy) { undo = nil } }
        }
    }
    func performUndo() {
        guard let u = undo else { return }
        timetable = u.previous
        withAnimation(.snappy) { undo = nil }
    }

    /// 马上去教务看一次有没有更新
    func checkJWNow() async {
        guard !jwChecking, !Self.demo else { return }
        jwChecking = true
        defer { jwChecking = false }
        // 单独开一个任务：下拉刷新的手势结束时不会把检查中断
        await Task { _ = await JWCheck.run(timetable, notify: false) }.value
        withAnimation { jwNews = JWCheck.pending }
    }

    var maxPeriod: Int { max(timetable.periods.map(\.index).max() ?? 12, 1) }

    /// 这门课在哪个学期里
    func termID(of c: Course) -> String? {
        timetable.terms.first { $0.courses.contains { $0.id == c.id } }?.id
    }
    func upsert(_ c: Course, termID: String?) {
        change("已保存「\(c.name)」") { t in
            for k in t.terms.indices {
                if let i = t.terms[k].courses.firstIndex(where: { $0.id == c.id }) { t.terms[k].courses[i] = c; return }
            }
            if t.terms.isEmpty { t.terms = [Term(id: "local", name: "本学期")] }
            let k = t.terms.firstIndex { $0.id == termID } ?? t.activeTermIndex(on: Date()) ?? 0
            t.terms[k].courses.append(c)
        }
    }
    func delete(_ c: Course) {
        change("已删除「\(c.name)」") { t in
            for k in t.terms.indices { t.terms[k].courses.removeAll { $0.id == c.id } }
        }
    }
}

/// 五个页面 + 收件箱、调课码、撤销提示
struct RootView: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var feed = FeedModel.shared
    @State private var tab = "today"
    /// 「关注」页显示消息还是节点
    @State private var pane = UserDefaults.standard.string(forKey: "followPane") ?? "feed"
    @State private var pending: PendingOps?
    @State private var queue: [PendingOps] = []

    var body: some View {
        TabView(selection: $tab) {
            TodayView(goto: { go($0) }).tabItem { Label("今天", systemImage: "sun.max") }.tag("today")
            WeekView().tabItem { Label("课表", systemImage: "square.grid.3x3") }.tag("week")
            PlanView().tabItem { Label("日程", systemImage: "calendar") }.tag("plan")
            FollowView(pane: $pane).tabItem { Label("关注", systemImage: "newspaper") }.tag("follow")
            StudyView().tabItem { Label("学业", systemImage: "graduationcap") }.tag("study")
        }
        .overlay(alignment: .bottom) { undoBar }
        .sheet(item: $pending, onDismiss: showNext) { OpsSheet(pending: $0).environmentObject(model) }
        .onOpenURL { url in
            if go(url.host ?? "") {
                let id = url.lastPathComponent // kebiao://feed/<id>：小组件点的那一条
                if url.host == "feed", !id.isEmpty, id != "/" { feed.open(id: id) }
            }
            else if let p = AdjustCode.parse(url.absoluteString) { offer(PendingOps(payload: p)) }
        }
        .onAppear { if TimetableModel.demo { go(UserDefaults.standard.string(forKey: "tab") ?? "today") } }
        .onChange(of: pane) { _, p in if !TimetableModel.demo { UserDefaults.standard.set(p, forKey: "followPane") } }
        .fullScreenCover(item: $feed.opening) { i in if let u = i.link { SafariView(url: u).ignoresSafeArea() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshInbox(); checkJW(); loadFeed(); Reminders.reschedule(model.timetable) }
            if phase != .active { model.flush(); shareFeed() }
            if phase == .background { InboxClient.scheduleRefresh() }
        }
        .task { refreshInbox(); shareFeed(); checkJW(); loadFeed() }
        .modifier(DemoSheet())
        .environment(\.offerOps, OfferOps { offer($0) })
    }

    /// 切到某一页；节点和消息都在「关注」里。认不出来就返回 false
    @discardableResult
    private func go(_ name: String) -> Bool {
        switch name {
        case "today", "week", "plan", "study", "follow": tab = name
        case "feed", "nodes": tab = "follow"; pane = name
        default: return false
        }
        return true
    }
    private func loadFeed() { Task { await feed.load() } }

    @ViewBuilder private var undoBar: some View {
        if let u = model.undo {
            HStack(spacing: 14) {
                Text(u.label).font(.subheadline).lineLimit(1)
                Button("撤销") { model.performUndo() }.font(.subheadline.bold())
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .glassCapsule()
            .padding(.bottom, 66)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func offer(_ p: PendingOps) {
        if pending == nil { pending = p } else { queue.append(p) }
    }
    private func showNext() {
        if !queue.isEmpty { pending = queue.removeFirst() }
    }

    /// 打开 App 时：先显示后台查到的；离上次满半天了就顺便查一次
    private func checkJW() {
        guard !TimetableModel.demo else { return }
        model.jwNews = JWCheck.pending
        guard JWCheck.due() else { return }
        Task { await model.checkJWNow() }
    }

    /// 口令或地址变了，就告诉节点小组件
    private func shareFeed() {
        guard !TimetableModel.demo else { return }
        if NodeFeed.share(url: InboxClient.baseURL, token: InboxClient.token) {
            for k in ["NodesWidget", Feed.widgetKind] { WidgetCenter.shared.reloadTimelines(ofKind: k) }
        }
    }

    private func refreshInbox() {
        guard InboxClient.enabled else { return }
        Task {
            await InboxClient.uploadContext(model.timetable)
            guard let items = try? await InboxClient.fetch() else { return }
            let known = Set(queue.map(\.id) + [pending?.id].compactMap { $0 } + InboxClient.handled)
            for i in items where !known.contains(i.id) { offer(PendingOps(inbox: i)) }
        }
    }
}

/// 子页面用它把调课码交给确认页
struct OfferOps { var call: (PendingOps) -> Void = { _ in }
    init(_ f: @escaping (PendingOps) -> Void = { _ in }) { call = f } }
private struct OfferOpsKey: EnvironmentKey { static let defaultValue = OfferOps() }
extension EnvironmentValues {
    var offerOps: OfferOps { get { self[OfferOpsKey.self] } set { self[OfferOpsKey.self] = newValue } }
}

/// 每页右上角都有的设置按钮
struct SettingsButton: ViewModifier {
    @EnvironmentObject var model: TimetableModel
    @State private var show = false
    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { show = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("设置")
                }
            }
            .sheet(isPresented: $show) { SettingsView().environmentObject(model) }
    }
}

/// "1-8, 10, 12-16" -> [1...8, 10, 12...16]
func parseWeeks(_ text: String) -> [Int] {
    var out: [Int] = []
    let normalized = text.replacingOccurrences(of: "，", with: ",")
        .replacingOccurrences(of: "－", with: "-")
        .replacingOccurrences(of: "—", with: "-")
    for part in normalized.split(separator: ",") {
        let p = part.trimmingCharacters(in: .whitespaces)
        let r = p.split(separator: "-").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        if r.count == 2, r[0] <= r[1] { out += Array(r[0]...r[1]) }
        else if r.count == 1 { out.append(r[0]) }
    }
    return Array(Set(out)).sorted()
}

extension Date {
    /// "12月24日 周四"
    var cnDay: String {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M月d日 EEE"
        return f.string(from: self)
    }
}

struct SectionTitle: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View {
        Text(text).font(.headline).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
    }
}
