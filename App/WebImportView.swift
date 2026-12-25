import SwiftUI
import WebKit

/// 内置浏览器：登录教务系统 → 打开「我的课表」→ 自动识别 → 导入
@MainActor final class WebState: ObservableObject {
    @Published var found: [RawCourse] = []
    @Published var foundExams: [RawExam] = []
    @Published var source = ""
    @Published var loading = false
    @Published var canGoBack = false
    @Published var currentURL = ""
    @Published var tabCount = 1
    /// 当前在正方教务里、而且不是登录页：可以一键同步
    @Published var canSync = false
    @Published var syncing = false
    /// 现在停在这个网站的登录页（没停在登录页 = nil）
    @Published var loginHost: String?
    @Published var hasSavedLogin = false
    @Published var loggingIn = false
    @Published var loginNote: String?
    private var gate = LoginGate()

    /// 第 0 个是主页面，后面是网页用 window.open / target=_blank 打开的「新标签页」
    var tabs: [WKWebView] = []
    weak var container: UIView?
    var webView: WKWebView? { tabs.last }

    func refresh() {
        tabCount = max(tabs.count, 1)
        canGoBack = (webView?.canGoBack ?? false) || tabs.count > 1
        currentURL = webView?.url?.absoluteString ?? ""
        let path = webView?.url?.path ?? ""
        canSync = path.contains("jwglxt/") && !path.contains("login") && !path.contains("/sso/")
    }

    /// 在隔离环境里执行脚本（正方的网页改写过 Array 的方法，不能直接在页面环境里跑）
    func runScript(_ name: String, _ args: [String: Any] = [:]) async -> String? {
        guard let wv = webView, let url = Bundle.main.url(forResource: name, withExtension: "js"),
              let js = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return try? await wv.callAsyncJavaScript(js, arguments: args, in: nil, contentWorld: .defaultClient) as? String
    }

    // MARK: 自动登录

    private struct Probe: Decodable { var form: Bool; var human: String; var tip: String }
    private func login(_ mode: String, _ host: String, _ saved: SavedLogin? = nil) async -> Probe? {
        guard let s = await runScript("LoginScript", ["mode": mode, "host": host, "user": saved?.user ?? "", "password": saved?.password ?? ""]),
              let d = s.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Probe.self, from: d)
    }

    /// 每次页面加载完看一眼是不是登录页；存过账号就自动填
    func checkLogin() async {
        guard let url = webView?.url, url.scheme == "https", let host = url.host, let p = await login("probe", host) else {
            loginHost = nil; loggingIn = false; return
        }
        guard webView?.url?.host == host else { return } // 等结果时已经跳走了
        let saved = p.form ? LoginVault.load(host) : nil
        loginHost = p.form ? host : nil
        hasSavedLogin = saved != nil
        switch gate.next(host: host, form: p.form, saved: saved) {
        case .none: loggingIn = false; if canSync { loginNote = nil }
        case .offer: loggingIn = false; loginNote = nil
        case .paused: loginNote = "上次自动登录没成功，已停用。改好密码，或自己登录。"
        case .failed: fail(host, p.tip)
        case .fill:
            loggingIn = true; loginNote = nil
            let r = await login("fill", host, saved)
            if let h = r?.human, !h.isEmpty { loggingIn = false; loginNote = "账号密码填好了，\(h)，请你完成后点登录。"; return }
            // 有些错误不会跳转页面，过一会儿还停在登录页、并且有提示，就算失败
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard loggingIn, webView?.url?.host == host else { return }
            if let q = await login("probe", host), q.form, !q.tip.isEmpty { fail(host, q.tip) } else { loggingIn = false }
        }
    }
    private func fail(_ host: String, _ tip: String) {
        loggingIn = false
        // 手动输错时不动保存的账号；只有自动登录失败才停用
        if var v = LoginVault.load(host), v.paused != true { v.paused = true; LoginVault.save(v, host) }
        loginNote = "自动登录没成功" + (tip.isEmpty ? "" : "：\(tip)") + "。不会再自动重试，免得账号被锁。"
    }
    /// 现在这个登录页的网址；正方的登录页去掉后面的时间参数
    var loginPage: String? {
        guard let u = webView?.url, var c = URLComponents(url: u, resolvingAgainstBaseURL: false) else { return nil }
        c.fragment = nil
        if u.path.contains("login_slogin") { c.query = nil }
        return c.string
    }
    /// 刚存好账号：再检查一次，马上登录
    func retryLogin(_ host: String) { gate.reset(host); loginNote = nil; Task { await checkLogin() } }

    func sync() async -> SyncResult? {
        syncing = true
        defer { syncing = false }
        let page = webView?.url
        guard let text = await runScript("SyncScript"), let r = SyncResult.parse(text) else { return nil }
        JWCheck.remember(page)
        JWCheck.loggedIn()
        return r
    }

    func goBack() {
        if let wv = webView, wv.canGoBack { wv.goBack() }
        else if tabs.count > 1 { close(tabs[tabs.count - 1]) }
        refresh()
    }

    func close(_ wv: WKWebView) {
        guard tabs.count > 1, let i = tabs.firstIndex(of: wv), i > 0 else { return }
        wv.stopLoading()
        wv.removeFromSuperview()
        tabs.remove(at: i)
        refresh()
    }

    func closePopups() {
        while tabs.count > 1 { close(tabs[tabs.count - 1]) }
    }

    func offer(_ raws: [RawCourse], from src: String) {
        guard !raws.isEmpty else { return }
        // 接口数据比网页表格更完整，优先保留
        if found.isEmpty || src == "教务接口" || raws.count > found.count {
            found = raws
            source = src
        }
    }

    func offerExams(_ raws: [RawExam]) {
        guard !raws.isEmpty else { return }
        if raws.count >= foundExams.count { foundExams = raws }
    }

    func scrapeNow(manual: Bool = false, completion: ((Int) -> Void)? = nil) {
        // 所有标签页都读一遍，从最上面的开始
        let pages = Array(tabs.reversed())
        guard !pages.isEmpty else { completion?(0); return }
        var total = 0, pending = pages.count * 2
        for wv in pages {
            wv.evaluateJavaScript(ImportScripts.scrapeExams) { [weak self] result, _ in
                guard let self else { return }
                if let s = result as? String, let d = s.data(using: .utf8),
                   let rows = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] {
                    let exams = rows.compactMap { r in
                        Importer.examFrom(fields: r.mapValues { ($0 as? String) ?? "\($0)" })
                    }
                    total += exams.count
                    self.offerExams(exams)
                }
                pending -= 1
                if pending == 0 { completion?(total) }
            }
            wv.evaluateJavaScript(ImportScripts.scrape) { [weak self] result, _ in
                guard let self else { return }
                if let s = result as? String, let d = s.data(using: .utf8),
                   let raws = try? JSONDecoder().decode([RawCourse].self, from: d) {
                    total += raws.count
                    self.offer(raws, from: "网页表格")
                }
                pending -= 1
                if pending == 0 { completion?(total) }
            }
        }
    }
}

private let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

struct JWWebView: UIViewRepresentable {
    @ObservedObject var state: WebState
    let url: URL?
    let desktop: Bool

    func makeCoordinator() -> Coordinator { Coordinator(state: state) }

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .systemBackground
        let ucc = WKUserContentController()
        ucc.addUserScript(WKUserScript(source: ImportScripts.hook, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        ucc.add(WeakHandler(context.coordinator), name: "kb")
        let cfg = WKWebViewConfiguration()
        cfg.userContentController = ucc
        cfg.websiteDataStore = .default() // 保留登录状态
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true
        let wv = context.coordinator.setUp(WKWebView(frame: container.bounds, configuration: cfg), desktop: desktop)
        container.addSubview(wv)
        state.container = container
        state.tabs = [wv]
        if let url { wv.load(URLRequest(url: url)) }
        context.coordinator.lastURL = url
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        let ua = desktop ? desktopUA : nil
        context.coordinator.desktop = desktop
        for wv in state.tabs where wv.customUserAgent != ua { wv.customUserAgent = ua; wv.reload() }
        if let url, url != context.coordinator.lastURL {
            context.coordinator.lastURL = url
            let state = self.state
            DispatchQueue.main.async {
                state.closePopups()
                state.tabs.first?.load(URLRequest(url: url))
            }
        }
    }

    static func dismantleUIView(_ container: UIView, coordinator: Coordinator) {
        coordinator.state.tabs.first?.configuration.userContentController.removeScriptMessageHandler(forName: "kb")
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        let state: WebState
        var lastURL: URL?
        var desktop = true
        init(state: WebState) { self.state = state }

        func setUp(_ wv: WKWebView, desktop: Bool) -> WKWebView {
            self.desktop = desktop
            wv.navigationDelegate = self
            wv.uiDelegate = self
            wv.allowsBackForwardNavigationGestures = true
            wv.customUserAgent = desktop ? desktopUA : nil
            wv.isOpaque = false
            wv.backgroundColor = .systemBackground
            wv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            return wv
        }

        // MARK: 新标签页（window.open / target=_blank）

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            guard let container = state.container else {
                webView.load(navigationAction.request)
                return nil
            }
            // 必须用系统传进来的 configuration，这样登录 Cookie、注入脚本、window.opener 都保留
            let popup = setUp(WKWebView(frame: container.bounds, configuration: configuration), desktop: desktop)
            container.addSubview(popup)
            state.tabs.append(popup)
            state.refresh()
            return popup
        }

        func webViewDidClose(_ webView: WKWebView) {
            state.close(webView)
        }

        // MARK: 网页弹窗（alert / confirm）

        private var presenter: UIViewController? {
            var vc = state.container?.window?.rootViewController
            while let p = vc?.presentedViewController { vc = p }
            return vc
        }

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable () -> Void) {
            guard let p = presenter else { completionHandler(); return }
            let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
            p.present(a, animated: true)
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                     initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor @Sendable (Bool) -> Void) {
            guard let p = presenter else { completionHandler(true); return }
            let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
            a.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
            p.present(a, animated: true)
        }

        // MARK: 识别

        func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let text = message.body as? String else { return }
            if text.contains("kbList") {
                let raws = Importer.parseZhengFangJSON(text)
                DispatchQueue.main.async { self.state.offer(raws, from: "教务接口") }
            }
            if text.contains("\"kssj\"") {
                let exams = Importer.parseExamJSON(text)
                DispatchQueue.main.async { self.state.offerExams(exams) }
            }
        }

        func webView(_ wv: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            state.loading = true
        }
        func webView(_ wv: WKWebView, didFinish navigation: WKNavigation!) {
            state.loading = false
            state.refresh()
            if wv === state.webView { Task { await self.state.checkLogin() } }
            // 课表常常是加载完再用 JS 画出来的，稍等一下再读
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.state.scrapeNow() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { self.state.scrapeNow() }
        }
        func webView(_ wv: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            state.loading = false
            state.refresh()
        }
        func webView(_ wv: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            state.loading = false
            state.refresh()
        }
    }
}

/// 避免 WKUserContentController 强引用造成循环
@MainActor final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ t: WKScriptMessageHandler) { target = t }
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(ucc, didReceive: message)
    }
}

struct WebImportView: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("jwURL") private var savedURL = ""
    @AppStorage("jwDesktop") private var desktop = true
    @StateObject private var state = WebState()
    @State private var input = ""
    @State private var loadURL: URL?
    @State private var showPreview = false
    @State private var showExamPreview = false
    @State private var toast: String?
    @State private var synced: SyncBox?
    @State private var showRooms = false
    @State private var loginForm: SavedLoginsView.HostBox?
    @AppStorage("jwAutoSync") private var autoSync = true
    /// 每次打开只自动同步一次
    @State private var autoSynced = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                if loadURL != nil {
                    JWWebView(state: state, url: loadURL, desktop: desktop)
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    guide
                }
                bottomBar
            }
            .background(AppBackground())
            .navigationTitle("从教务系统导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Toggle("电脑版网页", isOn: $desktop)
                        Button("刷新") { state.webView?.reload() }
                        if state.tabCount > 1 {
                            Button("关闭当前标签页（共 \(state.tabCount) 个）") {
                                if let wv = state.webView { state.close(wv) }
                            }
                        }
                        if let h = state.loginHost, state.hasSavedLogin {
                            Button("修改自动登录的账号") { loginForm = .init(id: h) }
                        }
                        if !state.currentURL.isEmpty {
                            Button("把当前页设为默认") { savedURL = state.currentURL }
                        }
                    } label: { Image(systemName: "ellipsis") }
                }
            }
            .safeAreaInset(edge: .top) { addressBar }
            .sheet(isPresented: $showExamPreview) {
                ExamImportView(raws: state.foundExams) { dismiss() }
                    .environmentObject(model)
            }
            .sheet(isPresented: $showPreview) {
                ImportPreviewView(raws: state.found, source: state.source) { dismiss() }
                    .environmentObject(model)
            }
            .sheet(item: $synced) { SyncPreview(result: $0.result) { dismiss() }.environmentObject(model) }
            .sheet(isPresented: $showRooms) { RoomFinder(state: state).environmentObject(model) }
            .sheet(item: $loginForm) { h in AutoLoginForm(host: h.id, page: state.loginPage) { state.retryLogin(h.id) } }
            // 存过账号的，登录进去后直接开始同步
            .onChange(of: state.canSync) { _, ok in
                guard ok, autoSync, !autoSynced, !LoginVault.hosts().isEmpty else { return }
                autoSynced = true
                startSync()
            }
            .onAppear {
                input = savedURL
                if let u = normalized(savedURL) { loadURL = u }
            }
        }
    }

    private var addressBar: some View {
        HStack(spacing: 8) {
            Image(systemName: state.loading ? "hourglass" : "globe")
                .foregroundStyle(.secondary)
            TextField("教务系统网址，如 jwxt.xxx.edu.cn", text: $input)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit(go)
            if !input.isEmpty {
                Button(action: go) { Image(systemName: "arrow.right.circle.fill") }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .glassCapsule()
        .padding(.horizontal).padding(.bottom, 6)
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("怎么导入", systemImage: "wand.and.stars").font(.title3.bold())
            Text("1. 在上面输入学校教务系统的网址并打开")
            Text("2. 正常登录。想以后不用再输，点底部的「以后自动登录」，账号只存在这台手机里")
            Text("3. 登录后点底部的「一键同步」，课表（含下学期）、考试、成绩、调课通知和节次时间会一起取回来")
            Text("一键同步支持新版正方。其他教务系统请打开课表页面，识别到课程后点「导入」。")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(20)
        .glassCard(cornerRadius: 26)
        .padding()
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            if let toast {
                Text(toast).font(.footnote)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .glassCapsule()
                    .transition(.opacity)
            }
            if state.loginHost != nil || state.loggingIn { loginBar }
            if state.canSync {
                HStack(spacing: 10) {
                    Button { startSync() } label: {
                        HStack(spacing: 8) {
                            if state.syncing { ProgressView().tint(Color.inverse) }
                            Text(state.syncing ? "正在同步…" : "一键同步")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .glassButtonStyle(prominent: true)
                    .disabled(state.syncing)
                    Button { showRooms = true } label: { Text("空教室") }
                        .glassButtonStyle()
                }
                .controlSize(.large)
            }
            if !state.foundExams.isEmpty && !state.canSync {
                Button { showExamPreview = true } label: {
                    Label("识别到 \(state.foundExams.count) 场考试，导入", systemImage: "calendar.badge.exclamationmark")
                        .frame(maxWidth: .infinity)
                }
                .glassButtonStyle(prominent: true)
                .controlSize(.large)
            }
            HStack(spacing: 10) {
                Button { state.goBack() } label: {
                    Image(systemName: "chevron.left").frame(width: 22, height: 22)
                }
                .glassButtonStyle()
                .disabled(!state.canGoBack)

                if state.found.isEmpty {
                    Button {
                        state.scrapeNow(manual: true) { n in
                            withAnimation { toast = n > 0 ? nil : "这一页没找到课表或考试，先打开对应页面再试" }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { withAnimation { toast = nil } }
                        }
                    } label: {
                        Label("识别本页", systemImage: "text.viewfinder").frame(maxWidth: .infinity)
                    }
                    .glassButtonStyle()
                } else {
                    Button { showPreview = true } label: {
                        Label("识别到 \(Set(state.found.map(\.name)).count) 门课，导入", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                    }
                    .glassButtonStyle(prominent: true)
                }
            }
            .controlSize(.large)
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
        .animation(.spring, value: state.found.count)
        .animation(.spring, value: state.foundExams.count)
    }

    @ViewBuilder private var loginBar: some View {
        VStack(spacing: 10) {
            if state.loggingIn {
                HStack(spacing: 8) { ProgressView(); Text("正在自动登录…") }.font(.subheadline)
            } else {
                if let n = state.loginNote { Text(n).font(.footnote).multilineTextAlignment(.center) }
                if let h = state.loginHost, !state.hasSavedLogin || state.loginNote?.contains("没成功") == true {
                    Button { loginForm = .init(id: h) } label: {
                        Text(state.hasSavedLogin ? "修改账号密码" : "以后自动登录").frame(maxWidth: .infinity)
                    }
                    .glassButtonStyle(prominent: true).controlSize(.large)
                }
            }
        }
        .padding(state.loggingIn || state.loginNote != nil ? 14 : 0)
        .modifier(CardIf(on: state.loggingIn || state.loginNote != nil, radius: 22))
    }

    private func startSync() {
        Task {
            if let r = await state.sync(), !r.terms.isEmpty || r.exams != nil || r.grades != nil { synced = SyncBox(result: r) }
            else {
                withAnimation { toast = "没取到数据，请确认已经登录，再试一次" }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                withAnimation { toast = nil }
            }
        }
    }

    private func go() {
        guard let u = normalized(input) else { return }
        savedURL = u.absoluteString
        state.found = []
        state.foundExams = []
        if loadURL == u { state.closePopups(); state.webView?.load(URLRequest(url: u)) } else { loadURL = u }
    }

    private func normalized(_ s: String) -> URL? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        return URL(string: t.contains("://") ? t : "https://" + t)
    }
}

/// 从网页表格识别到的课表（非正方，或手动打开了课表页面）
struct ImportPreviewView: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    let raws: [RawCourse]
    let source: String
    var onDone: () -> Void

    @State private var replace = true
    /// 导入到哪个学期；"new" = 新建
    @State private var target = "new"
    @State private var firstMonday = WeekGridView.monday(of: Date())
    @State private var useWeeks = true

    private var courses: [Course] { Importer.toCourses(raws, existing: model.timetable.allCourses) }
    private var detected: String? { raws.first?.term }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("导入到", selection: $target) {
                        ForEach(model.timetable.terms) { Text($0.name).tag($0.id) }
                        Text("新学期").tag("new")
                    }
                    if target != "new" {
                        Picker("导入方式", selection: $replace) {
                            Text("替换这学期的课").tag(true)
                            Text("追加").tag(false)
                        }
                        .pickerStyle(.segmented)
                    }
                    Toggle("区分周次", isOn: $useWeeks).tint(.switchOn)
                    if useWeeks {
                        DatePicker("第 1 周的周一", selection: $firstMonday, displayedComponents: .date)
                    }
                } footer: {
                    if useWeeks { Text("来源：\(source)。按这个日期，今天是第 \(week) 周，请核对一下。") } else { Text("来源：\(source)") }
                }

                ForEach(1...7, id: \.self) { wd in
                    let day = courses.filter { $0.weekday == wd }.sorted { $0.startPeriod < $1.startPeriod }
                    if !day.isEmpty {
                        Section(weekdayNames[wd]) {
                            ForEach(day) { c in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.name).bold()
                                    Text("第\(c.startPeriod)-\(c.endPeriod)节 · \(c.teacher) · \(c.location)")
                                        .font(.caption).foregroundStyle(.secondary)
                                    if !c.weeks.isEmpty {
                                        Text("第 \(weeksText(c.weeks)) 周").font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("确认导入 \(courses.count) 条")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("导入", action: doImport).bold() }
            }
            .onAppear {
                let t = model.timetable
                if let d = detected { target = t.terms.contains { $0.id == d } ? d : (t.terms.count == 1 && t.terms[0].id == "local" ? "local" : "new") }
                else { target = t.activeTermIndex(on: Date()).map { t.terms[$0].id } ?? "new" }
                loadStart()
            }
            .onChange(of: target) { loadStart() }
        }
    }

    private var week: Int { Term(id: "", name: "", start: WeekGridView.monday(of: firstMonday)).rawWeek(for: Date()) ?? 1 }

    private func loadStart() {
        if let term = model.timetable.terms.first(where: { $0.id == target }) {
            if let s = term.start { firstMonday = s }
        }
    }

    private func doImport() {
        let list = courses
        model.change("已导入 \(list.count) 条课") { t in
            var i = t.terms.firstIndex { $0.id == target }
            if i == nil {
                let parts = (detected ?? "").split(separator: "-").map(String.init)
                let name = parts.count == 2 ? Term.name(xnm: parts[0], xqm: parts[1]) : "新学期"
                t.terms.append(Term(id: detected ?? "local-" + UUID().uuidString.prefix(6), name: name))
                i = t.terms.count - 1
            }
            let k = i!
            t.terms[k].courses = replace ? list + t.terms[k].courses.filter { $0.source == "手动" } : t.terms[k].courses + list
            t.terms[k].start = useWeeks ? WeekGridView.monday(of: firstMonday) : nil
            if let w = list.flatMap(\.weeks).max() { t.terms[k].totalWeeks = max(t.terms[k].totalWeeks, w) }
            // 节次不够就自动补上
            let maxEnd = list.map(\.endPeriod).max() ?? 0
            var n = t.periods.map(\.index).max() ?? 0
            while n < maxEnd { n += 1; t.periods.append(.init(index: n, start: "--:--", end: "--:--")) }
            t.terms.removeAll { $0.id == "local" && $0.courses.isEmpty }
        }
        dismiss()
        onDone()
    }
}

struct ExamImportView: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    let raws: [RawExam]
    var onDone: () -> Void
    @State private var skipPast = true

    private var exams: [Exam] {
        let all = Importer.toExams(raws)
        return skipPast ? all.filter { $0.end > Date() } : all
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("不导入已经考完的", isOn: $skipPast).tint(.switchOn)
                } footer: {
                    Text("会更新之前从教务导入的考试，你手动加的考试会保留。")
                }
                Section("\(exams.count) 场考试") {
                    ForEach(exams) { ExamLine(exam: $0) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("确认导入考试")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") {
                        let list = exams
                        model.change("已导入 \(list.count) 场考试") { $0.exams = SyncMerge.mergeExams(list, old: $0.exams ?? []) }
                        dismiss()
                        onDone()
                    }.bold()
                }
            }
        }
    }
}

struct ExamLine: View {
    let exam: Exam
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(exam.name).bold()
                Spacer()
                Text(exam.end < Date() ? "已考" : (exam.daysLeft <= 0 ? "今天" : "还有 \(exam.daysLeft) 天"))
                    .font(.caption.bold()).foregroundStyle(.secondary)
            }
            Text(exam.start.cnDay + "  " + exam.timeText + " · " + exam.location).font(.caption).foregroundStyle(.secondary)
        }
    }
}
