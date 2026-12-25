import Foundation
import JavaScriptCore
import Security

/// 不打开网页登录教务（后台检查用）。支持新版正方自己的登录页，和用同一套程序的统一身份认证。
/// 原则：只向保存账号的那个 https 网站提交；每次最多提交一次；要验证码、短信、确认身份，或最近输错过，就不试，留给用户。
struct JWLogin {
    enum Outcome: Equatable { case ok, rejected(String), human(String), unsupported, offline }
    let session: URLSession

    func login(page: URL, user: String, password: String) async -> Outcome {
        guard page.scheme == "https", let host = page.host else { return .unsupported }
        do {
            let (html, at) = try await get(page)
            guard at.scheme == "https", at.host == host else { return .unsupported }
            if html.contains("id=\"yhm\""), let token = Self.value(html, "csrftoken") { return try await zhengfang(html, at, token, user, password) }
            if let lt = Self.value(html, "lt"), html.contains("des.js") { return try await cas(html, at, lt, user, password) }
            return .unsupported
        } catch { return .offline }
    }

    // MARK: 正方自己的登录页

    private func zhengfang(_ html: String, _ page: URL, _ token: String, _ user: String, _ password: String) async throws -> Outcome {
        if Self.value(html, "dlsfbxyzm") == "1" { return .human("要填验证码") }
        if Self.value(html, "dxsyrz") == "1" { return .human("要短信验证") }
        if Self.value(html, "userPolicyOn") == "1" { return .human("要勾选用户协议") }
        guard let cut = page.path.range(of: "/xtgl/") else { return .unsupported }
        let root = "https://" + page.host! + (page.port.map { ":\($0)" } ?? "") + page.path[..<cut.lowerBound]

        // 学校限制连续输错的次数。只要有失败记录就不自动试，把机会留给用户
        if Self.value(html, "mmsrddcshkzfs") == "1" {
            let s = try await post(root + "/xtgl/login_cxDlxgxx.html", ["yhm": user]).0.trimmingCharacters(in: CharacterSet(charactersIn: "\" \n\r"))
            if s == "0" { return .rejected("用户不存在") }
            if let n = Int(s.split(separator: "_").first ?? ""), n > 0 { return .human("最近输错过密码") }
        }
        if try await post(root + "/xtgl/yhgl_cxXxqrCheck.html", ["yhm": user]).0.contains("true") { return .human("要确认身份信息") }

        var secret = password
        if Self.value(html, "mmsfjm") != "0" {
            let k = try await get(URL(string: root + "/xtgl/login_getPublicKey.html?time=\(Int(Date().timeIntervalSince1970 * 1000))")!).0
            guard let o = try? JSONSerialization.jsonObject(with: Data(k.utf8)) as? [String: Any],
                  let e = Self.rsa(password, modulus: o["modulus"] as? String ?? "", exponent: o["exponent"] as? String ?? "") else { return .unsupported }
            secret = e
        }
        // mm 要交两份，和网页一样
        let (back, at) = try await post(root + "/xtgl/login_slogin.html?time=\(Int(Date().timeIntervalSince1970 * 1000))",
                                        ["csrftoken": token, "language": "zh_CN", "ydType": "", "yhm": user, "mm": secret], twice: "mm")
        return at.path.contains("login_slogin") ? .rejected(Self.tip(back)) : .ok
    }

    // MARK: 统一身份认证

    private func cas(_ html: String, _ page: URL, _ lt: String, _ user: String, _ password: String) async throws -> Outcome {
        guard let src = Self.match(html, #"src="([^"]*des\.js[^"]*)""#), let js = URL(string: src, relativeTo: page)?.absoluteURL, js.scheme == "https", js.host == page.host,
              let action = Self.match(html, #"<form[^>]*id="loginForm"[^>]*action="([^"]*)""#)?.replacingOccurrences(of: "&amp;", with: "&"),
              let to = URL(string: action, relativeTo: page)?.absoluteURL, to.scheme == "https", to.host == page.host else { return .unsupported }
        // 用登录页自己的加密脚本；放在没有网络和文件权限的脚本环境里执行
        guard let ctx = JSContext() else { return .unsupported }
        ctx.evaluateScript(try await get(js).0)
        guard let f = ctx.objectForKeyedSubscript("strEnc"), !f.isUndefined,
              let rsa = f.call(withArguments: [user + password + lt, "1", "2", "3"])?.toString(), rsa.count > 16, ctx.exception == nil else { return .unsupported }
        let (back, at) = try await post(to.absoluteString, [
            "rsa": rsa, "ul": String(user.utf16.count), "pl": String(password.utf16.count), "lt": lt,
            "execution": Self.match(html, #"name="execution"\s+value="([^"]*)""#) ?? "e1s1", "_eventId": "submit"])
        return at.host == page.host ? .rejected(Self.tip(back)) : .ok
    }

    // MARK: 网络

    private func get(_ url: URL) async throws -> (String, URL) {
        let (d, r) = try await session.data(for: URLRequest(url: url, timeoutInterval: 12), delegate: NoLeak())
        return (String(decoding: d, as: UTF8.self), r.url ?? url)
    }
    private func post(_ url: String, _ form: [String: String], twice: String? = nil) async throws -> (String, URL) {
        guard let u = URL(string: url) else { throw URLError(.badURL) }
        var r = URLRequest(url: u, timeoutInterval: 12)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        var ok = CharacterSet(charactersIn: "a"..."z"); ok.formUnion(CharacterSet(charactersIn: "A"..."Z")); ok.formUnion(CharacterSet(charactersIn: "0123456789-._"))
        var pairs = form.map { ($0, $1) }
        if let twice, let v = form[twice] { pairs.append((twice, v)) }
        r.httpBody = pairs.map { $0.0 + "=" + ($0.1.addingPercentEncoding(withAllowedCharacters: ok) ?? "") }.joined(separator: "&").data(using: .utf8)
        let (d, resp) = try await session.data(for: r, delegate: NoLeak())
        return (String(decoding: d, as: UTF8.self), resp.url ?? u)
    }

    /// 跳转时如果还带着提交的内容，就不许跳到别的网站
    private final class NoLeak: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            let carries = request.httpMethod == "POST" && (request.url?.host != task.originalRequest?.url?.host || request.url?.scheme != "https")
            completionHandler(carries ? nil : request)
        }
    }

    // MARK: 工具

    static func match(_ s: String, _ pattern: String, group: Int = 1) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range(at: group), in: s) else { return nil }
        return String(s[r])
    }
    /// 隐藏输入框的值，如 <input type="hidden" id="lt" value="…">；正方有的不带引号
    static func value(_ html: String, _ id: String) -> String? {
        match(html, #"<input(?=[^>]*\sid="\#(id)")[^>]*\svalue\s*=\s*"?\s*([^"\s>]*)"#).flatMap { $0.isEmpty ? nil : $0 }
    }
    static func tip(_ html: String) -> String {
        for id in ["tips", "errormsg", "errmsg"] {
            // 取到同名的结束标签为止，里面可能还夹着图标标签
            if let t = match(html, #"<(\w+)[^>]*\sid="\#(id)"[^>]*>(.*?)</\1>"#, group: 2)?
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return String(t.prefix(40)) }
        }
        return "账号或密码可能不对"
    }

    /// 和网页一样的 RSA（PKCS#1 v1.5）
    static func rsa(_ text: String, modulus: String, exponent: String) -> String? {
        guard let m = Data(base64Encoded: modulus), let e = Data(base64Encoded: exponent), m.count > 32, !e.isEmpty else { return nil }
        func len(_ n: Int) -> [UInt8] { n < 128 ? [UInt8(n)] : (n < 256 ? [0x81, UInt8(n)] : [0x82, UInt8(n >> 8), UInt8(n & 255)]) }
        func int(_ d: Data) -> [UInt8] {
            var b = Array(d.drop { $0 == 0 }); if (b.first ?? 0) & 0x80 != 0 { b.insert(0, at: 0) }
            return [2] + len(b.count) + b
        }
        let body = int(m) + int(e)
        let attrs = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary
        guard let key = SecKeyCreateWithData(Data([0x30] + len(body.count) + body) as CFData, attrs, nil),
              let out = SecKeyCreateEncryptedData(key, .rsaEncryptionPKCS1, Data(text.utf8) as CFData, nil) else { return nil }
        return (out as Data).base64EncodedString()
    }
}
