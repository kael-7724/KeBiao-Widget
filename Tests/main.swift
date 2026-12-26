import Foundation

// 逻辑测试（在 macOS 上运行）：课程、老师、教室都是虚构的
var failed = 0
func check(_ ok: Bool, _ name: String) { print((ok ? "✓ " : "✗ ") + name); if !ok { failed += 1 } }
func day(_ s: String) -> Date { Adjustment.date(s)! }
func at(_ s: String, _ h: Int, _ m: Int = 0) -> Date { day(s).addingTimeInterval(Double(h * 60 + m) * 60) }

let P = DefaultSchedule.periods
func course(_ n: String, _ wd: Int, _ a: Int, _ b: Int, _ w: [Int] = [], source: String? = nil) -> Course {
    Course(name: n, teacher: "某老师", location: "主校区 A101", weekday: wd, startPeriod: a, endPeriod: b, weeks: w, colorHex: "3F9187", source: source)
}
// 第 1 周周一 = 2026-08-31，一周从周日开始
var t = Timetable(terms: [
    Term(id: "2026-3", name: "上", start: day("2026-08-31"), totalWeeks: 20, sundayFirst: true, courses: [
        course("甲课", 3, 3, 4, Array(12...18)), course("乙课", 5, 1, 2), course("周日课", 7, 1, 2, [17]),
    ]),
    Term(id: "2026-12", name: "下", start: day("2027-03-01"), totalWeeks: 20, sundayFirst: true, courses: [course("丙课", 1, 5, 6, [1, 2])]),
], periods: P)

// --- 学期与周次
check(t.weekNumber(for: day("2026-12-24")) == 17, "12 月 24 日是第 17 周")
check(t.weekNumber(for: day("2026-12-20")) == 17, "周日算下一周的第一天（12 月 20 日是第 17 周）")
check(t.courses(on: day("2026-12-20")).map(\.name) == ["周日课"], "周日的课按学校的周次")
check(t.courses(on: day("2026-12-23")).map(\.name) == ["甲课"], "第 17 周周三有甲课")
check(t.courses(on: day("2027-01-22")).isEmpty && t.weekNumber(for: day("2027-01-22")) == nil, "学期结束后没有课")
check(t.courses(on: day("2027-03-01")).map(\.name) == ["丙课"], "3 月 1 日自动换成下学期的课")
check(t.term(on: day("2027-02-01")) == nil && t.activeTermIndex(on: day("2027-02-01")) == 1, "寒假里默认编辑下学期")

// --- 旧版本数据能读
let old = """
{"semesterStart":"2026-09-06T16:00:00Z","totalWeeks":18,"periods":[{"index":1,"start":"08:30","end":"09:15"}],
"courses":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","name":"旧课","teacher":"","location":"","weekday":1,"startPeriod":1,"endPeriod":1,"weeks":[],"colorHex":"3F9187"}],
"exams":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FE","name":"旧考试","start":"2027-01-05T06:00:00Z","end":"2027-01-05T08:00:00Z","location":"A","teacher":"","kind":"期末考试"}]}
"""
let m = TimetableStore.importJSON(old)
check(m?.terms.count == 1 && m?.terms[0].courses.first?.name == "旧课" && m?.terms[0].totalWeeks == 18 && m?.exams?.count == 1, "旧版本课表能升级成多学期")
check(m.flatMap { TimetableStore.importJSON(TimetableStore.exportJSON($0)) }?.terms.first?.courses.count == 1, "新格式存取一致")

// --- 考试日、安排日
t.exams = [Exam(name: "期末", start: at("2027-01-05", 14), end: at("2027-01-05", 16), location: "主校区 B1", seat: "12")]
t.events = [Exam(name: "午间会", start: at("2026-12-23", 12, 30), end: at("2026-12-23", 13, 10), location: "图书馆"),
            Exam(name: "夜间讲座", start: at("2026-12-22", 21), end: at("2026-12-22", 22), location: "礼堂")]
check(t.dayItems(on: day("2027-01-05"), agenda: false).map(\.kind) == [.exam], "没有课的考试日，今日列表里有考试")
check(t.dayItems(on: day("2027-01-05"), courses: false).count == 1, "月历小组件能看到考试")

// --- 课表纵向位置：午休、晚上的安排有位置
let wk = (0..<7).map { Calendar.current.date(byAdding: .day, value: $0, to: day("2026-12-21"))! }
let rows = GridRows(timetable: t, days: wk, range: 1...11)
let a = rows.position(12 * 60 + 30), b = rows.position(13 * 60 + 10)
check(b - a > 0.2 && a >= rows.top(of: 4) + 1 && b <= rows.top(of: 5), "12:30–13:10 画在第 4 节和第 5 节之间")
check(rows.position(22 * 60) - rows.position(21 * 60) > 0.2 && rows.position(22 * 60) <= rows.total + 0.001, "21:00–22:00 画在最后一节之后")
check(abs(rows.top(of: 5) - (4 + GridRows.gapRow)) < 0.001, "只在需要的地方多出一行")
let plain = GridRows(timetable: t, days: [day("2027-01-05")], range: 1...11)
check(plain.extra == 0 && abs(plain.position(8 * 60 + 30)) < 0.001 && abs(plain.position(20 * 60 + 45) - 11) < 0.001, "普通的周不变样")
let noon = GridRows(timetable: t, days: wk, range: 1...4), aft = GridRows(timetable: t, days: wk, range: 5...8)
check(noon.extra > 0 && aft.extra == 0 && aft.position(12 * 60 + 30) == aft.position(13 * 60 + 10), "午间安排只出现在上午那块小组件")

// --- 临时调课
let now = at("2026-12-22", 9)
func run(_ x: Timetable, _ ops: [AdjustOp]) -> Timetable { AdjustCode.apply(AdjustPayload(v: 1, note: nil, ops: ops), to: x, now: now) }
var x = run(t, [AdjustOp(op: "move", date: "2026-12-23", name: "甲课", start: 3, toDate: "2026-12-24", toStart: 5, toEnd: 6)])
check(x.courses(on: day("2026-12-23")).isEmpty && x.courses(on: day("2026-12-24")).count == 1, "调课：原来的停、新的加")
x = run(x, [AdjustOp(op: "room", date: "2026-12-24", name: "甲课", location: "主校区 C9")])
check(x.courses(on: day("2026-12-24")).count == 1 && x.courses(on: day("2026-12-24"))[0].location == "主校区 C9", "调过的课再换教室不会重复")
x = run(x, [AdjustOp(op: "cancel", date: "2026-12-24", name: "甲课")])
check(x.courses(on: day("2026-12-24")).isEmpty, "调过的课可以再停掉")
let ps = AdjustCode.problems(AdjustPayload(v: 1, note: nil, ops: [
    AdjustOp(op: "cancel", date: "2026-12-23", name: "甲课"), AdjustOp(op: "cancel", date: "2026-12-24", name: "甲课"),
    AdjustOp(op: "move", date: "2026-12-23", name: "没有的课", toStart: 1), AdjustOp(op: "cancel", date: "坏日期", name: "甲课")]), in: t)
check(ps[0] == nil && ps[1] != nil && ps[2] != nil && ps[3] != nil, "对不上的课会提示")
check(AdjustCode.resolve(AdjustPayload(v: 1, note: nil, ops: [AdjustOp(op: "cancel", date: "2026-12-23", name: "甲")]), in: t).ops[0].name == "甲课", "课名写短了能对上")
x = run(t, [AdjustOp(op: "add", date: "2026-12-23", name: "甲课", start: 7, end: 8), AdjustOp(op: "cancel", date: "2026-12-23", name: "甲课")])
check(x.courses(on: day("2026-12-23")).map(\.startPeriod) == [7], "同一批里先加后停，不会把新加的也停掉")

// --- 放假、调休
x = run(t, [AdjustOp(op: "holiday", date: "2026-12-23", name: "放假"), AdjustOp(op: "swap", date: "2026-12-26", toDate: "2026-12-23")])
check(x.courses(on: day("2026-12-23")).isEmpty && x.courses(on: day("2026-12-26")).map(\.name) == ["甲课"], "放假不上课，调休上那天的课")
Holidays.fill(&x)
check(x.rule(on: day("2027-01-01"))?.name == "元旦" && x.dayRules!.count == 2 + 3 + 9 + 3 + 5 + 1 + 1 + 7, "2027 法定节假日共 29 天")

// --- 同步合并
func json(_ extra: String = "") -> String { """
{"ok":true,"errors":[],"terms":[
 {"xnm":"2026","xqm":"3","sundayFirst":true,"week1Monday":"2026-08-31","kbList":[
  {"kcmc":"甲课","xm":"某老师","cdmc":"A101","xqmc":"主校区","xqj":"3","jcs":"3-4","zcd":"1-8周,12-18周","xf":"2.5","khfsmc":"考试"},
  {"kcmc":"旧课","xm":"","cdmc":"B1","xqmc":"主校区","xqj":"1","jcs":"1-2","zcd":"1-7周(单)","xf":"1","khfsmc":"未安排"}],
  "sjkList":[{"kcmc":"课程设计","jsxm":"某老师","qsjsz":"9-10周","xf":"2"}]},
 {"xnm":"2026","xqm":"12","sundayFirst":true,"week1Monday":"2027-03-01","kbList":[{"kcmc":"丁课","xqj":"2","jcs":"1-4","zcd":"13-16周"}],"sjkList":[]}],
 "periods":[{"jcmc":"1","qssj":"08:30","jssj":"09:15"},{"jcmc":"2","qssj":"09:20","jssj":"10:05"}],
 "exams":[{"sjbh":"甲课(100000001)","kssj":"2027-01-05(14:00-16:00)","ksdd":"B2","ksxq":"主校区","ksmc":"期末考试"}\(extra)],
 "grades":[{"kcmc":"微积分","xnmmc":"2025-2026","xqmmc":"1","xf":"5.0","cj":"88","jd":"3.8"},{"kcmc":"体育","xnmmc":"2025-2026","xqmmc":"1","xf":"1.0","cj":"良","jd":"3.5"}],
 "notices":[{"cjsj":"2026-12-04 15:46:20","xxnr":"调课提醒"}],"progress":{"gpa":"3.75","total":"93","passed":"48"}}
""" }
let r = SyncResult.parse(json())!
check(r.terms.count == 2 && r.terms[0].practices.first?.weeks == [9, 10] && r.exams?.first?.name == "甲课", "同步数据能解析（两个学期 + 实践课 + 考试）")
check(abs((Grade.gpa(r.grades!) ?? 0) - 3.75) < 0.0001, "绩点按学分加权")
var local = m!
local.terms[0].courses.append(course("自己加的课", 6, 1, 2, source: "手动"))
local.exams?.append(Exam(name: "英语四级", start: at("2026-12-26", 9), end: at("2026-12-26", 11), location: ""))
var (s1, d1) = SyncMerge.merge(r, into: local, now: now)
check(s1.terms.map(\.id) == ["2026-3", "2026-12"], "旧的单学期并进当前学期，下学期另存")
check(s1.terms[0].courses.map(\.name).sorted() == ["旧课", "甲课", "自己加的课"].sorted(), "同名旧课被更新，手动加的保留")
check(d1.weekBefore == 16 && d1.weekAfter == 17, "周次差一周会被纠正并提示")
check(s1.exams?.map(\.name).contains("英语四级") == true && s1.exams?.contains { $0.name == "甲课" } == true, "重新同步考试不会删掉手动加的")
let k = s1.terms[0].courses.firstIndex { $0.name == "甲课" }!
s1.terms[0].courses[k].location = "我改的教室"; s1.terms[0].courses[k].edited = true
let (s2, d2) = SyncMerge.merge(r, into: s1, now: now)
check(s2.terms[0].courses.first { $0.name == "甲课" }?.location == "我改的教室" && d2.editedKept.count == 1, "手动改过的课，再同步时保留")
check(SyncMerge.merge(r, into: s1, keepEdits: false, now: now).0.terms[0].courses.first { $0.name == "甲课" }?.location == "主校区 A101", "也可以选择用教务的覆盖")
check(d2.added.isEmpty && d2.removed.isEmpty && d2.newGrades.isEmpty && s2.exams?.count == s1.exams?.count, "没有变化时，再同步不会重复")
check(SyncResult.parse(#"{"ok":false,"errors":["没有登录"]}"#) == nil, "没登录时不会清空数据")
let partial = SyncResult.parse(#"{"ok":true,"errors":["考试"],"terms":[],"exams":[]}"#)!
check(SyncMerge.merge(partial, into: s1, now: now).0.exams?.count == s1.exams?.count && SyncMerge.merge(partial, into: s1, now: now).0.terms.count == 2, "某一项没取到时保留原来的")

// --- 导出日历
let ics = ICS.export(t, from: now)
check(ics.contains("BEGIN:VCALENDAR") && ics.contains("考试：期末") && ics.contains("DTSTART:20270105T060000Z"), "日历文件里的考试时间正确")
check(ics.components(separatedBy: "BEGIN:VEVENT").count == ics.components(separatedBy: "END:VEVENT").count, "日历文件结构完整")
check(ics.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 }, "日历文件每行不超长")

// --- 节点（Muse 投来的数据，格式和 worker/relay.js 返回的一致）
let nd = NodeFeed.parse(#"{"ok":true,"updated":1766649900000,"labels":["延迟","评分"],"units":["ms",""],"rows":[{"no":"3","ips":["203.0.113.3","2001:db8::1"],"place":"日本 东京","a":82.5,"b":null},{"no":"4","ips":["203.0.113.4"],"place":"新加坡","a":76,"b":90}]}"#.data(using: .utf8)!)
check(nd?.rows.count == 2 && nd?.rows[0].b == nil && nd?.rows[0].ipText == "203.0.113.3 等 2 个", "节点数据能解析，空值和多个 IP 都行")
check(NodeBoard.number(82.5) == "82.5" && NodeBoard.number(76) == "76" && NodeBoard.number(nil) == "–", "数字显示")
let nt = nd!.date
check(!nd!.isStale(at: nt.addingTimeInterval(3700)) && nd!.isStale(at: nt.addingTimeInterval(7300)), "两小时没更新算过时")
check(NodeFeed.nextCheck(after: nd, now: nt.addingTimeInterval(60)) == nt.addingTimeInterval(3720)
      && NodeFeed.nextCheck(after: nd, now: nt.addingTimeInterval(9000)) == nt.addingTimeInterval(10800), "小组件在下一份到达后去取，迟到了每半小时看一次")
check(NodeFeed.parse(#"{"ok":false,"error":"密钥不对"}"#.data(using: .utf8)!) == nil, "出错的返回不会当成数据")

// --- 关注（格式和 worker/relay.js 返回的一致）
let fnow = at("2026-12-26", 20)
func ms(_ d: Date) -> Int { Int(d.timeIntervalSince1970 * 1000) }
let fb = Feed.parse("""
{"ok":true,"updated":\(ms(fnow)),"topics":["芯片","考研"],"items":[
 {"id":"a","created":\(ms(at("2026-12-26", 18))),"title":"甲","summary":"","url":"https://example.com/a?x=1","source":"来源","topic":"考研","time":\(ms(at("2026-12-26", 9, 5)))},
 {"id":"b","created":\(ms(at("2026-12-26", 8))),"title":"乙","summary":"摘要","url":"","source":"","topic":"芯片","time":null},
 {"id":"c","created":\(ms(at("2026-12-25", 8))),"title":"丙","summary":"","url":"javascript:alert(1)","source":"来源","topic":"别的","time":\(ms(at("2026-12-25", 7, 30)))},
 {"id":"d","created":\(ms(at("2026-12-20", 8))),"title":"丁","summary":"","url":"ftp://example.com","source":"","topic":"","time":\(ms(at("2026-12-19", 7)))}]}
""".data(using: .utf8)!)!
check(fb.items.count == 4 && fb.days(at: fnow).map(\.title) == ["今天", "昨天", "12月20日 周日"] && fb.days(at: fnow)[0].items.map(\.id) == ["a", "b"], "消息按收到的日期分组")
check(fb.days(at: fnow, topic: "芯片").flatMap(\.items).map(\.id) == ["b"] && fb.usedTopics == ["芯片", "考研", "别的"], "按主题筛选，主题按关注的顺序排")
check(fb.items.map { $0.meta(at: fnow) } == ["来源 · 09:05", "08:00", "来源 · 昨天 07:30", "12月19日"], "来源和时间的写法")
check(fb.items.map { $0.link != nil } == [true, false, false, false], "只打开 http 和 https 网址")
func link(_ u: String, _ src: String = "") -> FeedItem { FeedItem(id: "z", created: Double(ms(fnow)), title: "t", summary: "", url: u, source: src, topic: "", time: nil) }
check(["https://x.com/a/status/12", "https://www.threads.com/@a/post/b", "https://linux.do/t/topic/9", "https://github.com/a/b", "https://notx.com/a", "https://x.com.example.com/a"].map { link($0).site } == ["X", "Threads", "Linux.do", "GitHub", nil, nil], "认得出来自哪个 App")
check(link("https://x.com/a/status/12", "@a").meta(at: fnow) == "X · @a · 20:00" && link("https://github.com/a/b", "GitHub").meta(at: fnow) == "GitHub · 20:00", "来源前面写上 App 名，不重复")
check(link("https://x.com/a/status/12").appLinks.map(\.absoluteString) == ["twitter://status?id=12"] && link("https://x.com/a").appLinks.isEmpty && link("https://example.com/status/1").appLinks.isEmpty, "X 的备用跳转地址")
check(["https://linux.do/t/topic/9/3", "https://linux.do/t/9", "https://linux.do/latest"].map { link($0).appLinks.map(\.absoluteString) } == [["fluxdo://topic/9/3"], ["fluxdo://topic/9"], []], "Linux.do 的备用跳转地址")
check(Feed.unreadFirst(fb.items, read: ["a", "c"]).map(\.id) == ["b", "d", "a", "c"], "没看的排前面")
check(Feed.parse(#"{"ok":false,"error":"密钥不对"}"#.data(using: .utf8)!) == nil, "消息：出错的返回不会当成数据")

// --- 半天检查：和手机里的比，找出更新
let quiet = SyncMerge.merge(r, into: local, now: now).0
check(SyncMerge.news(r, against: quiet, now: now).isEmpty, "没有变化时不通知")
var older = quiet
older.grades?.removeAll { $0.name == "体育" }; older.notices = []; older.exams?.removeAll { $0.name == "甲课" }
let nw = SyncMerge.news(r, against: older, now: now)
check(nw.contains("新成绩：体育") && nw.contains("调课提醒") && nw.contains { $0.hasPrefix("新考试：甲课 01-05") } && nw.count == 3, "新成绩、新通知、新考试都能发现")
check(!nw.joined().contains("良"), "通知里不写分数")
var moved = quiet
if let i = moved.exams?.firstIndex(where: { $0.name == "甲课" }) { moved.exams![i].location = "主校区 C1" }
check(SyncMerge.news(r, against: moved, now: now).first?.hasPrefix("考试有变：甲课") == true, "考试换地方能发现")
var fewer = quiet; fewer.terms[0].courses.removeAll { $0.name == "旧课" }
check(SyncMerge.news(r, against: fewer, now: now) == ["课表有 1 处变动"], "课表变动能发现")

// --- 后台取数据：用假服务器走一遍
final class FakeJW: URLProtocol {
    nonisolated(unsafe) static var expired = false
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        var body = ""
        if let s = request.httpBodyStream { s.open(); var b = [UInt8](repeating: 0, count: 4096); while case let n = s.read(&b, maxLength: 4096), n > 0 { body += String(decoding: b[0..<n], as: UTF8.self) } }
        let u = request.url!.absoluteString
        var t = "{\"items\":[]}"
        if FakeJW.expired { t = "<html>登录</html>" }
        else if u.contains("cxXsgrkb") {
            t = body.contains("xqm=3") ? #"{"qsxqj":"7","kbList":[{"kcmc":"甲课","cdmc":"A101","xqmc":"主校区","xqj":"3","jcs":"3-4","zcd":"1-8周"}],"sjkList":[]}"# : #"{"kbList":[],"sjkList":[]}"#
        } else if u.contains("xskbcxMobile") { t = #"{"rqazcList":[{"xqj":7,"rq":"2026-08-30"},{"xqj":1,"rq":"2026-08-31"}]}"# }
        else if u.contains("initMenu") { t = "<a onclick=\"clickMenu('N9','/design/viewFunc_x.html','【学生】考试信息查询','null')\">" }
        else if u.contains("viewFunc_x") { t = "func_widget_guid = 'EC4C2CEBA4825066E0530100007FBC11'" }
        else if u.contains("funcData") && u.contains("EC4C2CEB") { t = #"{"items":[{"sjbh":"甲课(1)","kssj":"2027-01-05(14:00-16:00)","ksdd":"B2"}]}"# }
        else if u.contains("cxXsgrcj") { t = #"{"items":[{"kcmc":"微积分","xnmmc":"2025-2026","xqmmc":"1","xf":"5.0","cj":"88","jd":"3.8","xh":"不该带出来"}]}"# }
        else if u.contains("cxDbsy") { t = "\"没有访问权限\"" }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: t.data(using: .utf8)!); client?.urlProtocolDidFinishLoading(self)
    }
}
func fetchFake() -> Result<String, Error> {
    let cfg = URLSessionConfiguration.ephemeral; cfg.protocolClasses = [FakeJW.self]
    let c = JWClient(base: URL(string: "https://jw.example.edu.cn/jwglxt")!, session: URLSession(configuration: cfg)), when = now
    let sem = DispatchSemaphore(value: 0); nonisolated(unsafe) var out: Result<String, Error> = .failure(JWClient.Problem.offline)
    Task.detached { do { out = .success(try await c.fetch(now: when)) } catch { out = .failure(error) }; sem.signal() }
    sem.wait(); return out
}
let bg = try? fetchFake().get(), br = bg.flatMap(SyncResult.parse)
check(br?.terms.count == 1 && br?.terms[0].week1Monday == day("2026-08-31") && br?.terms[0].raws.first?.name == "甲课", "后台能取到课表和第 1 周日期")
check(br?.exams?.first?.name == "甲课" && br?.grades?.first?.score == "88", "后台能取到考试（学校自定义页面）和成绩")
check(br?.notices == nil && br?.errors == ["通知"] && bg?.contains("不该带出来") == false, "某一项没权限时跳过，不带学号")
FakeJW.expired = true
if case .failure(JWClient.Problem.needsLogin) = fetchFake() { check(true, "登录过期能认出来") } else { check(false, "登录过期能认出来") }
check(JWClient.terms(now: day("2027-01-10")).map { $0.xnm + "-" + $0.xqm } == ["2026-3", "2026-12"] && JWClient.terms(now: day("2027-03-10")).map { $0.xnm + "-" + $0.xqm } == ["2026-12", "2027-3"], "学期推算")

// --- 后台登录：假的登录网站（页面结构照真实的写，账号是编的）
let pair = SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 1024] as CFDictionary, nil)!
let der = [UInt8](SecKeyCopyExternalRepresentation(SecKeyCopyPublicKey(pair)!, nil)! as Data)
// SEQUENCE(30 81 len) INTEGER(02 81 len) modulus … INTEGER(02 03) exponent
let mLen = Int(der[5]), modB64 = Data(der[6..<(6 + mLen)]).base64EncodedString(), expB64 = Data(der.suffix(3)).base64EncodedString()
final class FakeLogin: URLProtocol {
    nonisolated(unsafe) static var fails = "0_0", accept = true, extra = "", posts: [(String, [String: [String]])] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        var body = ""
        if let s = request.httpBodyStream { s.open(); var b = [UInt8](repeating: 0, count: 8192); while case let n = s.read(&b, maxLength: 8192), n > 0 { body += String(decoding: b[0..<n], as: UTF8.self) } }
        let u = request.url!, a = u.absoluteString
        var at = u, t = ""
        if request.httpMethod == "POST" {
            var f: [String: [String]] = [:]
            for p in body.split(separator: "&") { let kv = p.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init); f[kv[0], default: []].append(kv[1].removingPercentEncoding ?? "") }
            Self.posts.append((a, f))
        }
        let zf = """
        <input type="hidden" name="dlsfbxyzm" id="dlsfbxyzm" value= 0><input type="hidden" name="mmsfjm" id="mmsfjm" value= 1>
        <input type="hidden" name="mmsrddcshkzfs" id="mmsrddcshkzfs" value= 1><input type="hidden" id="csrftoken" name="csrftoken" value="tok-1,tok1"/>
        <input type="text" class="form-control" name="yhm" id="yhm" value="">
        """
        if a.contains("cxDlxgxx") { t = "\"" + Self.fails + "\"" }
        else if a.contains("cxXxqrCheck") { t = "false" }
        else if a.contains("getPublicKey") { t = "{\"modulus\":\"\(modB64)\",\"exponent\":\"\(expB64)\"}" }
        else if a.contains("login_slogin") {
            if request.httpMethod == "POST" && Self.accept { at = URL(string: "https://jw.example.edu.cn/jwglxt/xtgl/index_initMenu.html")! }
            else { t = Self.extra + zf + (request.httpMethod == "POST" ? "<p style=\"display: none;\" id=\"tips\"><span></span>用户名或密码不正确</p>" : "") }
        }
        else if a.contains("des.js") { t = "function strEnc(d,a,b,c){ return 'ENC[' + d + ']' + a + b + c; }" }
        else if a.contains("/cas/login") {
            if request.httpMethod == "POST" && Self.accept { at = URL(string: "https://jw.example.edu.cn/sso/x?ticket=1")! }
            else { t = "<script src=\"/cas/comm/js/des.js\"></script><form id=\"loginForm\" class=\"c\" action=\"/cas/login?service=https%3A%2F%2Fjw.example.edu.cn\" method=\"post\"><input type=\"hidden\" id=\"lt\" name=\"lt\" value=\"LT-9\" /><input type=\"hidden\" name=\"execution\" value=\"e1s1\" /></form>" }
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: at, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: t.data(using: .utf8)!); client?.urlProtocolDidFinishLoading(self)
    }
}
func tryLogin(_ page: String) -> JWLogin.Outcome {
    FakeLogin.posts = []
    let cfg = URLSessionConfiguration.ephemeral; cfg.protocolClasses = [FakeLogin.self]
    let l = JWLogin(session: URLSession(configuration: cfg)), sem = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var out = JWLogin.Outcome.offline
    Task.detached { out = await l.login(page: URL(string: page)!, user: "20990001", password: "Pw+测 1"); sem.signal() }
    sem.wait(); return out
}
let zfPage = "https://jw.example.edu.cn/jwglxt/xtgl/login_slogin.html", casPage = "https://cas.example.edu.cn/cas/login?service=x"
func submitted() -> [[String: [String]]] { FakeLogin.posts.filter { $0.0.contains("login_slogin") || $0.0.contains("/cas/login") }.map(\.1) }
check(tryLogin(zfPage) == .ok && submitted().count == 1, "正方：后台登录成功，只提交一次")
let mm = submitted().first?["mm"] ?? []
let opened = mm.first.flatMap { Data(base64Encoded: $0) }.flatMap { SecKeyCreateDecryptedData(pair, .rsaEncryptionPKCS1, $0 as CFData, nil) as Data? }.map { String(decoding: $0, as: UTF8.self) }
check(mm.count == 2 && opened == "Pw+测 1" && submitted().first?["csrftoken"] == ["tok-1,tok1"], "正方：密码加密正确，能被私钥解开")
FakeLogin.accept = false
check(tryLogin(zfPage) == .rejected("用户名或密码不正确") && submitted().count == 1, "密码错：说出原因，不重试")
FakeLogin.fails = "1_1798000000000"
check(tryLogin(zfPage) == .human("最近输错过密码") && submitted().isEmpty, "有输错记录：不提交，免得被锁")
FakeLogin.fails = "0_0"; FakeLogin.extra = "<input type=\"hidden\" id=\"dxsyrz\" value= 1>"
check(tryLogin(zfPage) == .human("要短信验证") && submitted().isEmpty, "要短信验证：不提交")
FakeLogin.extra = ""; FakeLogin.accept = true
check(tryLogin(casPage) == .ok && submitted().first?["rsa"] == ["ENC[20990001Pw+测 1LT-9]123"] && submitted().first?["ul"] == ["8"] && submitted().first?["pl"] == ["6"] && submitted().first?["pd"] == nil, "统一认证：后台登录成功，不带明文密码")
FakeLogin.accept = false
if case .rejected = tryLogin(casPage) { check(submitted().count == 1, "统一认证：密码错也只试一次") } else { check(false, "统一认证：密码错也只试一次") }
check(tryLogin("http://jw.example.edu.cn/jwglxt/xtgl/login_slogin.html") == .unsupported && FakeLogin.posts.isEmpty, "没加密的登录页：不登录")

print(failed == 0 ? "全部通过" : "失败 \(failed) 项")
exit(failed == 0 ? 0 : 1)
