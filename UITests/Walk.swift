import XCTest

final class Walk: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false; app = XCUIApplication(); app.launchArguments = ["-AppleLanguages", "(zh-Hans)"] }
    private func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }
    private func has(_ s: String, _ t: TimeInterval = 20) -> Bool { app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", s)).firstMatch.waitForExistence(timeout: t) }

    func test1Lookup() {
        app.launch(); let f = app.textFields["ip"]; XCTAssert(f.waitForExistence(timeout: 15)); sleep(3); shot("home")
        f.tap(); f.typeText("185.220.101.1\n"); XCTAssert(has("高危", 30)); sleep(4); shot("report")
        XCTAssertEqual(app.staticTexts["score"].label, "10")
        app.swipeUp(); sleep(1); shot("report2"); app.swipeUp(); sleep(1); shot("report3")
        app.navigationBars.buttons["回到首页"].tap(); XCTAssert(app.buttons["185.220.101.1"].waitForExistence(timeout: 5)); shot("home2")
        f.tap(); f.typeText("999\n"); XCTAssert(has("不是有效的 IP"))
    }
    func test2Batch() {
        app.launch(); XCTAssert(app.buttons["批量查询"].waitForExistence(timeout: 15)); app.buttons["批量查询"].tap()
        let t = app.textViews["ips"]; XCTAssert(t.waitForExistence(timeout: 5)); t.tap(); t.typeText("1.1.1.1 , 73.162.10.20 x 193.47.62.149 10.0.0.1"); sleep(1); shot("paste")
        app.buttons["查询 4 个"].tap(); XCTAssert(has("按分数从高到低", 60)); sleep(1); shot("batch")
        XCTAssert(has("内网"))
        app.buttons.containing(NSPredicate(format: "label CONTAINS '193.47.62.149'")).firstMatch.tap(); sleep(4); shot("batch-report")
    }
    func test3Nodes() {
        app.launch(); app.tabBars.buttons["节点"].tap(); XCTAssert(app.buttons["导入订阅"].waitForExistence(timeout: 10)); sleep(1); shot("nodes-empty")
        app.buttons["导入订阅"].tap(); let u = app.textFields["url"]; XCTAssert(u.waitForExistence(timeout: 5)); u.tap(); u.typeText("http://localtest.me:8099/sub.yaml")
        app.textFields["name"].tap(); app.textFields["name"].typeText("Test"); shot("add"); let t0 = Date(); app.buttons["导入"].tap()
        XCTAssert(app.buttons["停下"].waitForExistence(timeout: 90) || app.buttons["测一遍"].exists); print("SEEN import", Date().timeIntervalSince(t0))
        let ok = has("6 个节点，5 个能连上", 120); print("SEEN scan", Date().timeIntervalSince(t0)); sleep(1); shot("nodes")
        if !ok { app.terminate(); app.launchArguments += ["-why", "1"]; app.launch(); app.tabBars.buttons["节点"].tap(); sleep(2) }
        for t in app.staticTexts.allElementsBoundByIndex.map(\.label) { print("SEEN", t) }
        for t in app.buttons.allElementsBoundByIndex.map(\.label) { print("SEEN btn", t) }
        XCTAssert(ok); XCTAssert(has("拒绝连接"))
        app.terminate(); app.launch(); app.tabBars.buttons["节点"].tap(); XCTAssert(has("5 个能连上", 10))   // 重开后还在
        app.buttons.containing(NSPredicate(format: "label CONTAINS '日本'")).firstMatch.tap(); sleep(5); shot("node-report")
        app.navigationBars.buttons.firstMatch.tap(); sleep(1); app.buttons["测一遍"].tap(); sleep(1); shot("nodes-busy"); XCTAssert(has("6 个节点，5 个能连上", 90))
    }
    func test4Settings() {
        app.launch(); app.tabBars.buttons["设置"].tap(); XCTAssert(has("接入来源")); sleep(2); shot("settings"); app.swipeUp(); sleep(1); shot("settings2")
        app.buttons["评分标准"].tap(); sleep(1); shot("rules")
    }
    /// 连本机上带密码的网站：登录，把前面导入的订阅传上去，测完节点再同步
    func test6Sync() {
        app.launchArguments += ["-site", "http://localhost:8790"]; app.launch(); app.tabBars.buttons["设置"].tap()
        let p = app.secureTextFields.firstMatch; XCTAssert(p.waitForExistence(timeout: 15)); p.tap(); p.typeText("nope\n"); XCTAssert(has("密码不对"))
        p.tap(); p.typeText("local-test\n"); XCTAssert(has("已登录", 20)); sleep(2); shot("login")
        app.tabBars.buttons["节点"].tap(); XCTAssert(app.buttons["测一遍"].waitForExistence(timeout: 10)); app.buttons["测一遍"].tap()
        XCTAssert(app.buttons["停下"].waitForExistence(timeout: 5)); XCTAssert(app.buttons["测一遍"].waitForExistence(timeout: 120)); XCTAssert(has("5 个能连上")); shot("synced")
        app.terminate(); app.launch(); app.tabBars.buttons["设置"].tap(); XCTAssert(has("已登录", 20))
    }
    func test5Dark() {
        app.launchArguments += ["-dark", "1"]; app.launch(); let f = app.textFields["ip"]; XCTAssert(f.waitForExistence(timeout: 15)); sleep(2); shot("dark-home")
        f.tap(); f.typeText("193.47.62.149\n"); XCTAssert(has("可信度", 30)); sleep(4); shot("dark-report"); app.tabBars.buttons["节点"].tap(); sleep(2); shot("dark-nodes"); app.tabBars.buttons["设置"].tap(); sleep(1); shot("dark-settings")
    }
}
