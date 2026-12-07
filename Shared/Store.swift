import Foundation

/// App 与小组件共用的数据读写。
/// 有 App Group 时，App 里改的课表会同步到小组件；
/// 没有（签名工具去掉了 App Group）时，小组件回落到内置课表。
enum TimetableStore {
    static let appGroup = "group.com.kael.kebiao"
    static let fileName = "timetable.json"

    static var sharedURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent(fileName)
    }

    static var localURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(fileName)
    }

    static var isShared: Bool { sharedURL != nil }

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

    static func load() -> Timetable {
        for url in [sharedURL, localURL].compactMap({ $0 }) {
            if let data = try? Data(contentsOf: url),
               let t = try? decoder.decode(Timetable.self, from: data) {
                return t
            }
        }
        return DefaultSchedule.timetable
    }

    static func save(_ t: Timetable) {
        guard let data = try? encoder.encode(t) else { return }
        if let url = sharedURL { try? data.write(to: url, options: .atomic) }
        try? data.write(to: localURL, options: .atomic)
    }

    static func exportJSON(_ t: Timetable) -> String {
        (try? encoder.encode(t)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    static func importJSON(_ s: String) -> Timetable? {
        guard let d = s.data(using: .utf8) else { return nil }
        return try? decoder.decode(Timetable.self, from: d)
    }
}
