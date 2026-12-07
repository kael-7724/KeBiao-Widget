import Foundation

/// App 与小组件共用的数据读写。
///
/// 自签名工具经常把 App Group 改名（比如换成证书自己的 group.xxx），
/// 所以这里不只认写死的 Group ID，还会读包里 embedded.mobileprovision 里真正签进去的 Group，
/// App 往所有能访问的 Group 里都写一份，小组件从能访问的 Group 里读最新那份。
enum TimetableStore {
    static let defaultGroup = "group.com.kael.kebiao"
    static let fileName = "timetable.json"
    static let heartbeatName = "widget-heartbeat.json"

    // MARK: 找 App Group

    /// 从某个 .app / .appex 目录里的描述文件读 application-groups
    static func provisionedGroups(in bundleURL: URL) -> [String] {
        let url = bundleURL.appendingPathComponent("embedded.mobileprovision")
        guard let data = try? Data(contentsOf: url),
              let s = String(data: data, encoding: .isoLatin1),
              let a = s.range(of: "<?xml"), let b = s.range(of: "</plist>"),
              let xml = String(s[a.lowerBound..<b.upperBound]).data(using: .isoLatin1),
              let plist = try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any],
              let ent = plist["Entitlements"] as? [String: Any] else { return [] }
        if let g = ent["com.apple.security.application-groups"] as? [String] { return g }
        if let g = ent["com.apple.security.application-groups"] as? String { return [g] }
        return []
    }

    /// 本进程（App 或小组件）所有候选 Group：写死的 + 自己描述文件里的 + 另一方描述文件里的
    static var candidateGroups: [String] {
        let me = Bundle.main.bundleURL
        var urls = [me]
        if me.pathExtension == "appex" {
            urls.append(me.deletingLastPathComponent().deletingLastPathComponent()) // 宿主 App
        } else if let plugins = Bundle.main.builtInPlugInsURL,
                  let items = try? FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil) {
            urls += items.filter { $0.pathExtension == "appex" }
        }
        var out = [defaultGroup]
        for u in urls { out += provisionedGroups(in: u) }
        var seen = Set<String>()
        return out.filter { !$0.contains("*") && seen.insert($0).inserted }
    }

    /// 本进程真正能访问的 Group 容器
    static var accessibleContainers: [(group: String, url: URL)] {
        candidateGroups.compactMap { g in
            guard let u = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: g) else { return nil }
            return (g, u)
        }
    }

    static var localURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(fileName)
    }

    static var isShared: Bool { !accessibleContainers.isEmpty }

    // MARK: 编解码

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }
    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    // MARK: 读写

    static func load() -> Timetable {
        // 所有能读到的副本里挑最新的
        var files = accessibleContainers.map { $0.url.appendingPathComponent(fileName) }
        files.append(localURL)
        let newest = files
            .compactMap { u -> (URL, Date)? in
                guard let d = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                else { return nil }
                return (u, d)
            }
            .sorted { $0.1 > $1.1 }
        for (u, _) in newest {
            if let data = try? Data(contentsOf: u), let t = try? decoder.decode(Timetable.self, from: data) {
                return t
            }
        }
        return DefaultSchedule.timetable
    }

    static func save(_ t: Timetable) {
        guard let data = try? encoder.encode(t) else { return }
        for c in accessibleContainers {
            try? data.write(to: c.url.appendingPathComponent(fileName), options: .atomic)
        }
        try? data.write(to: localURL, options: .atomic)
    }

    static func exportJSON(_ t: Timetable) -> String {
        (try? encoder.encode(t)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    static func importJSON(_ s: String) -> Timetable? {
        guard let d = s.data(using: .utf8) else { return nil }
        return try? decoder.decode(Timetable.self, from: d)
    }

    // MARK: 小组件连通性检测

    struct Heartbeat: Codable { var date: Date; var groups: [String]; var periods: Int }

    /// 小组件每次刷新时调用：在它能访问的容器里留个记号
    static func widgetHeartbeat(_ t: Timetable) {
        let hb = Heartbeat(date: Date(), groups: accessibleContainers.map(\.group), periods: t.periods.count)
        guard let data = try? encoder.encode(hb) else { return }
        for c in accessibleContainers {
            try? data.write(to: c.url.appendingPathComponent(heartbeatName), options: .atomic)
        }
    }

    /// App 里读：小组件最近一次是否在共享容器里出现过
    static func lastWidgetHeartbeat() -> Heartbeat? {
        accessibleContainers
            .compactMap { try? Data(contentsOf: $0.url.appendingPathComponent(heartbeatName)) }
            .compactMap { try? decoder.decode(Heartbeat.self, from: $0) }
            .max { $0.date < $1.date }
    }
}
