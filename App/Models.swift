import Foundation

struct Report: Codable, Identifiable, Hashable {
    struct Cap: Codable, Hashable { let n: Double, why: String }
    struct Step: Codable, Hashable, Identifiable { let id: String, name: String, cut: Double, why: String }
    struct Profile: Codable, Hashable { var place = "", org = "", asn = "", host = "", prefix = "" }
    struct Source: Codable, Hashable, Identifiable {
        let id: String, name: String, group: String, state: String, say: String
        var anon: Double?, abuse: Double?, list: Double?, rpki: String?, seen: Double?, cc: String?, kept: Double?, need: Bool?
        var ok: Bool { state == "ok" }
        var bad: Bool { (anon ?? 0) >= 0.4 || (abuse ?? 0) >= 0.2 || (list ?? 0) > 0 || rpki == "invalid" || (seen ?? 1) < 0.5 }
        /// 沿用以前的结果时写上日期
        var words: String {
            guard let kept else { return say }
            return say + "，" + Date(timeIntervalSince1970: kept / 1000).formatted(.dateTime.month(.defaultDigits).day().locale(Locale(identifier: "zh_CN"))) + " 查的"
        }
    }
    let ip: String, score: Int?, grade: String, cap: Cap?, net: String, confidence: String, used: Int, total: Int
    let steps: [Step], cc: String?, native: Bool?, profile: Profile, sources: [Source]
    var id: String { ip }

    /// 扣分项，封顶也算一项
    var cuts: [Step] {
        guard let cap, let score else { return steps }
        let left = 100 - steps.reduce(0) { $0 + $1.cut }
        return steps + [Step(id: "cap", name: "封顶", cut: ((left - Double(score)) * 10).rounded() / 10, why: "\(cap.why)，最高 \(Int(cap.n)) 分")]
    }
}

struct Me: Codable { var ip = "", login = false, password = false; var keys: [String]? = [] }

struct Node: Codable, Identifiable, Hashable {
    var key: String, name: String, type: String, server: String
    /// 连接用的完整配置，只留在手机里，不会上传
    var raw: String?
    var exit: String?, prev: String?, changed: Double?, loc: String?, ms: Int?, err: String?, why: String?
    var score: Int?, grade: String?, net: String?, native: Bool?, place: String?, org: String?
    var id: String { key }
    var moved: Bool { prev != nil && prev != exit && Date().timeIntervalSince1970 * 1000 - (changed ?? 0) < 3 * 864e5 }
    mutating func take(_ r: Report) { score = r.score; grade = r.grade; net = r.net.isEmpty ? nil : r.net; native = r.native; place = r.profile.place; org = r.profile.org }
}

struct Sub: Codable, Identifiable, Hashable {
    var id: String, name: String, url: String
    var info: String?, nodes: [Node] = [], tested: Date?, synced = false
    /// 机场给的流量和到期时间
    var usage: String {
        var v: [String: Double] = [:]
        for p in (info ?? "").split(separator: ";") { let k = p.split(separator: "=").map { $0.trimmingCharacters(in: .whitespaces) }; if k.count == 2 { v[k[0].lowercased()] = Double(k[1]) } }
        var out: [String] = []
        if let t = v["total"], t > 0 { out.append("剩 \(Int(max(0, t - (v["upload"] ?? 0) - (v["download"] ?? 0)) / 1_073_741_824)) GB") }
        if let e = v["expire"], e > 0 { out.append(Date(timeIntervalSince1970: e).formatted(.dateTime.year().month(.defaultDigits).day().locale(Locale(identifier: "zh_CN"))) + " 到期") }
        return out.joined(separator: "，")
    }
    var sorted: [Node] { nodes.enumerated().sorted { a, b in rank(a.element) != rank(b.element) ? rank(a.element) > rank(b.element) : a.offset < b.offset }.map(\.element) }
    private func rank(_ n: Node) -> Int { n.score ?? (n.exit != nil ? -1 : n.err == nil ? -2 : -3) }
}

enum Scan {
    /// 从一段文字里挑出 IP
    static func ips(_ text: String) -> [String] {
        var out: [String] = []
        for w in text.components(separatedBy: CharacterSet(charactersIn: "0123456789abcdefABCDEF.:").inverted) {
            let s = w.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
            guard s.contains(".") || s.filter({ $0 == ":" }).count > 1 else { continue }
            var a = in_addr(), b = in6_addr()
            if inet_pton(AF_INET, s, &a) == 1 || inet_pton(AF_INET6, s, &b) == 1, !out.contains(s) { out.append(s) }
        }
        return out
    }
}
