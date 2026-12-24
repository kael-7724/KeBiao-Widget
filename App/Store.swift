import SwiftUI
import IPCore

struct Trouble: LocalizedError { let text: String; init(_ t: String) { text = t }; var errorDescription: String? { text } }

/// 跟网站说话。登录后的 cookie 由系统保存
struct Site {
    static let base = URL(string: Launch.value("-site") ?? "https://ip.kkpcenluv.fun")!
    private static let session: URLSession = { let c = URLSessionConfiguration.default; c.timeoutIntervalForRequest = 25; c.requestCachePolicy = .reloadIgnoringLocalCacheData; return URLSession(configuration: c) }()

    static func call<T: Decodable>(_ path: String, _ query: [String: String] = [:], method: String = "GET", body: (any Encodable)? = nil) async throws -> T {
        var u = URLComponents(url: base.appending(path: "api/" + path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { u.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var r = URLRequest(url: u.url!); r.httpMethod = method
        if let body { r.httpBody = try JSONEncoder().encode(body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let d: Data, res: URLResponse
        do { (d, res) = try await session.data(for: r) } catch is CancellationError { throw CancellationError() } catch let e as URLError where e.code == .cancelled { throw CancellationError() } catch { throw Trouble("没连上服务器，检查网络后再试") }
        let code = (res as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            if code == 429 { throw Busy() }
            throw Trouble((try? JSONDecoder().decode([String: String].self, from: d))?["error"] ?? "服务器返回 \(code)")
        }
        do { return try JSONDecoder().decode(T.self, from: d) } catch { throw Trouble("服务器返回的内容看不懂") }
    }
    struct Busy: LocalizedError { var errorDescription: String? { "查得太频繁，一分钟后再来" } }
    struct Done: Decodable {}

    /// 没登录时每分钟有次数限制，批量查被拦就等一会儿
    static func check(_ ip: String, fresh: Bool = false, patient: Bool = false) async throws -> Report {
        for i in 0... {
            do { return try await call("check", fresh ? ["ip": ip, "fresh": "1"] : ["ip": ip]) }
            catch is Busy where patient && i < 8 { try await Task.sleep(for: .seconds(12)) }
        }
        throw Busy()
    }
}

/// 代理内核（mihomo）。调用会占住线程，放到后台队列
enum Core {
    private static let queue = DispatchQueue(label: "core", qos: .userInitiated, attributes: .concurrent)
    private struct Found: Decodable { let key: String, name: String, type: String, server: String, raw: String }
    struct Exit: Decodable { var ip: String?, loc: String?, ms: Int?, err: String?, why: String? }

    static func parse(_ text: String) async throws -> [Node] {
        try await withCheckedThrowingContinuation { c in
            queue.async {
                var e: NSError?
                let t0 = Date(), s = CoreParse(text, &e)
                NSLog("IPCORE parse %.3f", Date().timeIntervalSince(t0))
                if let e { return c.resume(throwing: Trouble(e.localizedDescription)) }
                let l = (try? JSONDecoder().decode([Found].self, from: Data(s.utf8))) ?? []
                c.resume(returning: l.map { Node(key: $0.key, name: $0.name, type: $0.type, server: $0.server, raw: $0.raw) })
            }
        }
    }
    /// 第一个地址是纯 IPv4，看到的就是 IPv4 出口；连不上再试自己的网站
    private static let urls = "https://1.1.1.1/cdn-cgi/trace " + Site.base.absoluteString + "/api/echo"
    static func exit(_ raw: String) async -> Exit {
        await withCheckedContinuation { c in
            queue.async { c.resume(returning: (try? JSONDecoder().decode(Exit.self, from: Data(CoreProbe(raw, urls, 7000).utf8))) ?? Exit(err: "连不上")) }
        }
    }
    static func rest() { queue.async { CoreFree() } }
}

@MainActor @Observable final class Store {
    var me = Me()
    var recents = UserDefaults.standard.stringArray(forKey: "recents") ?? []
    var subs: [Sub] = []
    /// 正在测的订阅和进度文字
    var working: [String: String] = [:]
    var trouble: [String: String] = [:]
    private var jobs: [String: Task<Void, Never>] = [:]
    private let file = URL.applicationSupportDirectory.appending(path: "subs.json")

    init() {
        if let d = try? Data(contentsOf: file), let s = try? JSONDecoder().decode([Sub].self, from: d) { subs = s }
    }
    func save() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(subs).write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])
    }
    func remember(_ ip: String) {
        recents = Array(([ip] + recents.filter { $0 != ip }).prefix(6)); UserDefaults.standard.set(recents, forKey: "recents")
    }

    // MARK: 登录和同步

    func wake() async {
        if let m: Me = try? await Site.call("me") { me = m }
        if me.login { await sync() }
    }
    func login(_ password: String) async throws {
        let _: Site.Done = try await Site.call("login", method: "POST", body: ["password": password]); await wake()
    }
    func logout() async { let _: Site.Done? = try? await Site.call("logout", method: "POST"); for i in subs.indices { subs[i].synced = false }; save(); await wake() }

    private struct Remote: Codable { let id: String, name: String, url: String }
    private struct Remotes: Codable { let subs: [Remote] }
    private struct One: Codable { let sub: Remote }
    private struct Pack: Codable { var nodes: [Node], at: Double?, tested: Bool?, info: String? }

    func sync() async {
        guard let there: Remotes = try? await Site.call("subs") else { return }
        // 网站上已经删掉的，这边也删；这边新加的，传上去
        subs.removeAll { s in s.synced && !there.subs.contains { $0.id == s.id } && working[s.id] == nil }
        for s in subs where !s.synced && !there.subs.contains(where: { $0.url == s.url }) { await push(s) }
        for r in there.subs {
            if let i = subs.firstIndex(where: { $0.url == r.url }) { subs[i].synced = true; if working[subs[i].id] == nil { subs[i].id = r.id; subs[i].name = r.name } }
            else {
                var s = Sub(id: r.id, name: r.name, url: r.url); s.synced = true
                if let p: Pack = try? await Site.call("nodes", ["id": r.id]) { s.info = p.info; if p.tested == true { s.nodes = p.nodes; s.tested = p.at.map { Date(timeIntervalSince1970: $0 / 1000) } } }
                if !subs.contains(where: { $0.url == r.url }) { subs.append(s) }
            }
        }
        save()
    }
    private func push(_ s: Sub) async {
        guard let o: One = try? await Site.call("subs", method: "POST", body: ["id": s.id, "url": s.url, "name": s.name]), let i = subs.firstIndex(where: { $0.url == s.url }) else { return }
        subs[i].id = o.sub.id; subs[i].synced = true
        if subs[i].tested != nil { await upload(subs[i]) }
    }
    private func upload(_ s: Sub) async {
        let clean = s.nodes.map { n in var n = n; n.raw = nil; n.why = nil; return n }
        let _: Site.Done? = try? await Site.call("nodes", ["id": s.id], method: "PUT", body: Pack(nodes: clean, at: Date().timeIntervalSince1970 * 1000, tested: true, info: s.info))
    }

    // MARK: 订阅

    func add(url: String, name: String) async throws {
        let url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: url), ["http", "https"].contains(u.scheme?.lowercased()), let host = u.host() else { throw Trouble("订阅链接要以 http 或 https 开头") }
        if subs.contains(where: { $0.url == url }) { throw Trouble("这个订阅已经导入过了") }
        var s = Sub(id: UUID().uuidString.lowercased(), name: name.isEmpty ? host : name, url: url)
        let (nodes, info) = try await read(s); s.nodes = nodes; s.info = info
        subs.append(s); save()
        if me.login { await push(s) }
        if let t = subs.first(where: { $0.url == url }) { start(t.id) }
    }
    func remove(_ id: String) {
        stop(id); let s = subs.first { $0.id == id }; subs.removeAll { $0.id == id }; save()
        if s?.synced == true { Task { let _: Site.Done? = try? await Site.call("subs", ["id": id], method: "DELETE") } }
    }
    private func read(_ s: Sub) async throws -> ([Node], String?) {
        var r = URLRequest(url: URL(string: s.url)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20); r.setValue("clash.meta", forHTTPHeaderField: "User-Agent")
        let d: Data, res: URLResponse
        do { (d, res) = try await URLSession.shared.data(for: r) } catch { throw Trouble("机场没有回应，检查网络或链接") }
        let h = res as? HTTPURLResponse
        guard h?.statusCode == 200 else { throw Trouble("机场返回 \(h?.statusCode ?? 0)，链接可能失效了") }
        guard d.count < 8_000_000, let text = String(data: d, encoding: .utf8) else { throw Trouble("订阅内容看不懂") }
        return (try await Core.parse(text), h?.value(forHTTPHeaderField: "subscription-userinfo"))
    }

    // MARK: 测节点

    func start(_ id: String, only key: String? = nil) {
        guard working[id] == nil else { return }
        trouble[id] = nil; working[id] = "正在读取订阅"
        jobs[id] = Task {
            // 切到别的 App 时争取多跑一会儿
            let bg = UIApplication.shared.beginBackgroundTask { [weak self] in Task { @MainActor in self?.stop(id) } }
            do { try await run(id, only: key) } catch is CancellationError {} catch { trouble[id] = error.localizedDescription }
            working[id] = nil; jobs[id] = nil; save(); Core.rest()
            UIApplication.shared.endBackgroundTask(bg)
        }
    }
    func stop(_ id: String) { jobs[id]?.cancel() }
    private func at(_ id: String) -> Int? { subs.firstIndex { $0.id == id } }

    private func run(_ id: String, only key: String?) async throws {
        guard let s = subs.first(where: { $0.id == id }) else { return }
        // 1 重新读订阅，读不到就用手机里存的
        do {
            let (fresh, info) = try await read(s); guard let i = at(id) else { return }
            let old = Dictionary(subs[i].nodes.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            subs[i].nodes = fresh.map { n in guard var o = old[n.key] else { return n }; o.raw = n.raw; return o }
            subs[i].info = info ?? subs[i].info
        } catch { if s.nodes.allSatisfy({ $0.raw == nil }) { throw error }; trouble[id] = error.localizedDescription + "，用的是上次的节点" }
        try Task.checkCancellation()

        // 2 逐个连上去看出口 IP，同时最多 8 个
        guard let list = at(id).map({ subs[$0].nodes.filter { $0.raw != nil && (key == nil || $0.key == key) } }) else { return }
        var done = 0; working[id] = "正在测出口，0 / \(list.count)"
        await withTaskGroup(of: (String, Core.Exit).self) { g in
            var rest = list.makeIterator()
            func next() { if !Task.isCancelled, let n = rest.next(), let raw = n.raw { g.addTask { (n.key, await Core.exit(raw)) } } }
            for _ in 0..<8 { next() }
            for await (k, e) in g {
                done += 1; working[id] = "正在测出口，\(done) / \(list.count)"
                if let i = at(id), let j = subs[i].nodes.firstIndex(where: { $0.key == k }) { withAnimation(.smooth) { note(e, &subs[i].nodes[j]) } }
                next()
            }
        }
        try Task.checkCancellation()

        // 3 出口 IP 去重后查分。IP 没变时，网站会沿用 IPQS 这类次数少的来源的旧结果
        guard let i = at(id) else { return }
        subs[i].tested = .now; save()
        let keys = Set(list.map(\.key)), ips = Array(Set(subs[i].nodes.filter { keys.contains($0.key) }.compactMap(\.exit))).sorted()
        done = 0; working[id] = "正在查分，0 / \(ips.count)"
        var last: Error?
        await withTaskGroup(of: (String, Result<Report, Error>).self) { g in
            var rest = ips.makeIterator()
            func next() { if !Task.isCancelled, let ip = rest.next() { g.addTask { do { return (ip, .success(try await Site.check(ip, patient: true))) } catch { return (ip, .failure(error)) } } } }
            for _ in 0..<3 { next() }
            for await (ip, r) in g {
                done += 1; working[id] = "正在查分，\(done) / \(ips.count)"
                switch r {
                case .success(let r): if let i = at(id) { withAnimation(.smooth) { for j in subs[i].nodes.indices where subs[i].nodes[j].exit == ip { subs[i].nodes[j].take(r) } } }
                case .failure(let e): last = e
                }
                next()
            }
        }
        try Task.checkCancellation(); save()
        if me.login, let i = at(id) { working[id] = "正在同步"; await upload(subs[i]) }
        if let last { throw last }
    }
    private func note(_ e: Core.Exit, _ n: inout Node) {
        n.err = e.err; n.why = e.why
        guard let ip = e.ip else { n.prev = n.exit ?? n.prev; n.changed = nil; n.exit = nil; n.ms = nil; n.score = nil; n.grade = nil; n.net = nil; n.native = nil; n.place = nil; n.org = nil; return }
        let before = n.exit ?? n.prev
        if n.exit != ip { n.score = nil; n.grade = nil; n.net = nil; n.native = nil; n.place = nil; n.org = nil }
        if let before, before != ip { n.prev = before; n.changed = Date().timeIntervalSince1970 * 1000 }
        n.exit = ip; n.loc = e.loc; n.ms = e.ms
    }
}
