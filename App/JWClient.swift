import Foundation

/// 不打开网页，直接向正方教务取数据（后台检查用）。需要已经登录的 Cookie；登录过期就报 needsLogin。
/// 取的内容和 SyncScript.js 一样（少了节次时间和学业进度），输出同一种格式。
struct JWClient {
    enum Problem: Error { case needsLogin, offline }
    /// 例如 https://jwxt.example.edu.cn/jwglxt
    let base: URL
    let session: URLSession

    private func raw(_ path: String, _ form: [String: String]? = nil) async throws -> Data {
        guard let url = URL(string: base.absoluteString + path) else { throw Problem.offline }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        if let form {
            r.httpMethod = "POST"
            r.setValue("application/x-www-form-urlencoded;charset=UTF-8", forHTTPHeaderField: "Content-Type")
            r.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
            var ok = CharacterSet.alphanumerics; ok.insert(charactersIn: "-._")
            r.httpBody = form.map { k, v in
                (k.addingPercentEncoding(withAllowedCharacters: ok) ?? "") + "=" + (v.addingPercentEncoding(withAllowedCharacters: ok) ?? "")
            }.joined(separator: "&").data(using: .utf8)
        }
        do { return try await session.data(for: r).0 } catch { throw Problem.offline }
    }
    /// 登录过期时正方返回的是登录网页，不是 JSON
    private func json(_ path: String, _ form: [String: String]) async throws -> [String: Any] {
        guard let o = try JSONSerialization.jsonObject(with: await raw(path, form), options: .fragmentsAllowed) as? [String: Any] else { throw Problem.needsLogin }
        return o
    }
    private static func page(_ n: Int, _ more: [String: String] = [:]) -> [String: String] {
        ["_search": "false", "nd": String(Int(Date().timeIntervalSince1970 * 1000)), "queryModel.showCount": String(n), "queryModel.currentPage": "1",
         "queryModel.sortName": "", "queryModel.sortOrder": "asc", "time": "0"].merging(more) { $1 }
    }
    private static func pick(_ list: Any?, _ keys: [String]) -> [[String: String]] {
        ((list as? [[String: Any]]) ?? []).map { o in
            var r: [String: String] = [:]
            for k in keys { let v = Importer.str(o, k); if !v.isEmpty { r[k] = v } }
            return r
        }
    }
    private static func match(_ s: String, _ pattern: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern), let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } ?? "" }
    }

    /// 当前学期和下一个学期（3 = 第 1 学期，12 = 第 2 学期）
    static func terms(now: Date) -> [(xnm: String, xqm: String)] {
        let c = Calendar.current.dateComponents([.year, .month], from: now), y = c.year!, m = c.month!
        let cur = m >= 8 ? (y, 3) : (m == 1 ? (y - 1, 3) : (y - 1, 12))
        let next = cur.1 == 3 ? (cur.0, 12) : (cur.0 + 1, 3)
        return [cur, next].map { (String($0.0), String($0.1)) }
    }

    func fetch(now: Date = Date()) async throws -> String {
        var out: [String: Any] = ["ok": true], errors: [String] = [], terms: [[String: Any]] = []
        for (i, t) in Self.terms(now: now).enumerated() {
            let kb: [String: Any]
            do { kb = try await json("/kbcx/xskbcx_cxXsgrkb.html?gnmkdm=N2151", ["xnm": t.xnm, "xqm": t.xqm, "kzlx": "ck", "xsdm": ""]) }
            catch Problem.offline { throw Problem.offline }
            catch { if i == 0 { throw Problem.needsLogin }; errors.append("下学期课表"); continue }
            guard let list = kb["kbList"] as? [[String: Any]] else { if i == 0 { throw Problem.needsLogin }; continue }
            if list.isEmpty && ((kb["sjkList"] as? [Any]) ?? []).isEmpty { continue }
            var term: [String: Any] = ["xnm": t.xnm, "xqm": t.xqm, "sundayFirst": Importer.str(kb, "qsxqj") == "7",
                "kbList": Self.pick(list, ["kcmc", "xm", "cdmc", "xqmc", "xqj", "jcs", "jc", "zcd", "xf", "khfsmc", "kcxz", "kcxszc", "zxs"]),
                "sjkList": Self.pick(kb["sjkList"], ["kcmc", "jsxm", "qsjsz", "xf"])]
            if let w = try? await json("/kbcx/xskbcxMobile_cxXsKb.html?gnmkdm=N2154", ["xnm": t.xnm, "xqm": t.xqm, "zs": "1", "kblx": "1", "doType": "app", "xh": ""]),
               let mon = (w["rqazcList"] as? [[String: Any]])?.first(where: { Importer.str($0, "xqj") == "1" }) { term["week1Monday"] = Importer.str(mon, "rq") }
            terms.append(term)
        }
        out["terms"] = terms
        do { out["exams"] = try await exams(terms) } catch { errors.append("考试") }
        do { out["grades"] = Self.pick(try await json("/cjcx/cjcx_cxXsgrcj.html?doType=query&gnmkdm=N305005", Self.page(500, ["xnm": "", "xqm": ""]))["items"],
                                       ["kcmc", "xnmmc", "xqmmc", "xf", "cj", "bfzcj", "jd", "kcxzmc", "kclbmc", "ksxz", "khfsmc"]) } catch { errors.append("成绩") }
        do { out["notices"] = Self.pick(try await json("/xtgl/index_cxDbsy.html?doType=query", Self.page(60, ["flag": "1"]))["items"], ["cjsj", "xxnr"]) } catch { errors.append("通知") }
        out["errors"] = errors
        return String(data: try JSONSerialization.data(withJSONObject: out), encoding: .utf8) ?? ""
    }

    private func exams(_ terms: [[String: Any]]) async throws -> [[String: String]] {
        var custom: String?, found: [[String: String]] = []
        for t in terms {
            let q = Self.page(100, ["xnm": Importer.str(t, "xnm"), "xqm": Importer.str(t, "xqm")])
            var items = (try? await json("/kwgl/kscx_cxXsksxxIndex.html?doType=query&gnmkdm=N358105", q.merging(["ksmcdmb_id": "", "kch": "", "kc": "", "ksrq": ""]) { $1 }))?["items"] as? [[String: Any]] ?? []
            if items.isEmpty {
                if custom == nil {
                    custom = ""
                    let menu = String(decoding: try await raw("/xtgl/index_initMenu.html"), as: UTF8.self)
                    if let h = Self.match(menu, #"clickMenu\('(\w+)','(/design/viewFunc[^']*)','[^']*考试信息[^']*'"#) {
                        let html = String(decoding: try await raw(h[2] + "?gnmkdm=" + h[1] + "&layout=default"), as: UTF8.self)
                        if let g = Self.match(html, #"func_widget_guid['"]?\s*[:=]\s*['"]?([0-9A-Fa-f]{32})"#) {
                            custom = "/design/funcData_cxFuncDataList.html?func_widget_guid=" + g[1] + "&gnmkdm=" + h[1]
                        }
                    }
                }
                if let c = custom, !c.isEmpty { items = try await json(c, q)["items"] as? [[String: Any]] ?? [] }
            }
            found += Self.pick(items, ["kcmc", "sjbh", "kssj", "ksdd", "cdmc", "ksxq", "cdxqmc", "ksmc", "jsxx", "zwh", "ksfs"])
        }
        return found
    }
}
