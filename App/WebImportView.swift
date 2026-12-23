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

    /// 第 0 个是主页面，后面是网页用 window.open / target=_blank 打开的「新标签页」
    var tabs: [WKWebView] = []
    weak var container: UIView?
    var webView: WKWebView? { tabs.last }

    func refresh() {
        tabCount = max(tabs.count, 1)
        canGoBack = (webView?.canGoBack ?? false) || tabs.count > 1
        currentURL = webView?.url?.absoluteString ?? ""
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
        container.backgroundColor = .black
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
            wv.backgroundColor = .black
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
            Text("2. 正常登录（账号密码只在网页里输入，App 不保存）")
            Text("3. 进入「个人课表查询」或「考试信息查询」，选好学年学期并查询")
            Text("4. 识别到课程或考试后，底部会出现「导入」按钮")
            Text("支持正方、强智，以及大多数带「星期一…星期日」表头的课表页面。")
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
            if !state.foundExams.isEmpty {
                Button { showExamPreview = true } label: {
                    Label("识别到 \(state.foundExams.count) 场考试，导入", systemImage: "calendar.badge.exclamationmark")
                        .frame(maxWidth: .infinity)
                }
                .glassButtonStyle(prominent: true)
                .controlSize(.large)
                .tint(.white)
                .foregroundStyle(.black)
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

struct ImportPreviewView: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    let raws: [RawCourse]
    let source: String
    var onDone: () -> Void

    @State private var replace = true
    @State private var setWeek = true
    @State private var currentWeek = 14

    private var courses: [Course] { Importer.toCourses(raws, existing: model.timetable.courses) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("导入方式", selection: $replace) {
                        Text("替换现有课表").tag(true)
                        Text("追加").tag(false)
                    }
                    .pickerStyle(.segmented)
                    Toggle("设置当前周次", isOn: $setWeek)
                    if setWeek {
                        Stepper("今天是第 \(currentWeek) 周", value: $currentWeek, in: 1...30)
                    }
                } footer: {
                    Text("来源：\(source)。设置周次后，单双周、前后半学期的课会只在对应的周显示。")
                }

                ForEach(1...7, id: \.self) { wd in
                    let day = courses.filter { $0.weekday == wd }.sorted { $0.startPeriod < $1.startPeriod }
                    if !day.isEmpty {
                        Section(weekdayNames[wd]) {
                            ForEach(day) { c in
                                HStack(spacing: 10) {
                                    RoundedRectangle(cornerRadius: 3).fill((model.timetable.colorful ?? false) ? Color(hex: c.colorHex) : Color.white.opacity(0.55)).frame(width: 5)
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
                if let w = model.timetable.weekNumber(for: Date()), (1...30).contains(w) { currentWeek = w }
            }
        }
    }

    private func doImport() {
        var t = model.timetable
        t.courses = replace ? courses : t.courses + courses
        // 节次不够就自动补上
        let maxEnd = courses.map(\.endPeriod).max() ?? 0
        var n = (t.periods.map(\.index).max() ?? 0)
        while n < maxEnd { n += 1; t.periods.append(.init(index: n, start: "--:--", end: "--:--")) }
        if let maxW = courses.flatMap(\.weeks).max() { t.totalWeeks = max(t.totalWeeks, maxW) }
        if setWeek {
            let cal = Calendar.mondayFirst
            let today = cal.startOfDay(for: Date())
            let thisMonday = cal.date(byAdding: .day, value: -(today.isoWeekday - 1), to: today)!
            t.semesterStart = cal.date(byAdding: .day, value: -7 * (currentWeek - 1), to: thisMonday)
        }
        model.timetable = t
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
                    Toggle("不导入已经考完的", isOn: $skipPast)
                } footer: {
                    Text("导入后会替换原来的考试安排。考试会画在课表对应的那天，并出现在「考试倒计时」小组件里。")
                }
                Section("\(exams.count) 场考试") {
                    ForEach(exams) { e in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(e.name).bold()
                                Spacer()
                                Text(e.daysLeft <= 0 ? "今天" : "还有 \(e.daysLeft) 天")
                                    .font(.caption.bold())
                                    .foregroundStyle(e.daysLeft <= 7 ? .primary : .secondary)
                            }
                            Text(e.start.formatted(.dateTime.month().day().weekday()) + "  " + e.timeText)
                                .font(.caption).foregroundStyle(.secondary)
                            Text("@" + e.location).font(.caption).foregroundStyle(.secondary)
                        }
                    }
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
                        model.timetable.exams = exams
                        dismiss()
                        onDone()
                    }.bold()
                }
            }
        }
    }
}
