import SwiftUI
import AppKit

// 在 macOS 上把周课表网格渲染成 PNG，用来检查小组件外观
@main
struct Render {
    @MainActor static func main() {
        let cal = Calendar.current
        // 周三 10:40，全部是虚构的示例数据
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 9, hour: 10, minute: 40))!
        var t = DefaultSchedule.sample(around: now)
        t.adjustments = [
            Adjustment(kind: .cancel, date: "2026-12-10", name: "体育", startPeriod: 7),
            Adjustment(kind: .add, date: "2026-12-10", name: "体育", startPeriod: 9, endPeriod: 10, location: "主校区 体育馆"),
        ]

        func save(_ v: some View, _ w: CGFloat, _ h: CGFloat, _ name: String, _ scheme: ColorScheme = .dark) {
            let card = v.frame(width: w, height: h)
                .background(CardBackground())
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .padding(20).background(scheme == .dark ? Color.black : Color(white: 0.85))
                .environment(\.colorScheme, scheme)
            let r = ImageRenderer(content: card); r.scale = 3
            if let img = r.nsImage, let tiff = img.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: "preview-\(name).png"))
                print("wrote \(name)")
            }
        }
        save(WeekGridView(timetable: t, date: now, periodRange: 1...4, now: now), 364, 382, "large-morning")
        save(WeekGridView(timetable: t, date: now, periodRange: 5...8, now: now), 364, 382, "large-afternoon")
        save(WeekGridView(timetable: t, date: now, periodRange: 1...11, now: now), 364, 382, "large-allday")
        save(WeekGridView(timetable: t, date: now, periodRange: 1...11, now: now), 364, 600, "xl-portrait")
        save(WeekGridView(timetable: t, date: now, periodRange: 1...11, now: now), 364, 600, "xl-light", .light)
        save(WeekGridView(timetable: t, date: now, periodRange: 1...4, now: now), 364, 382, "large-light", .light)
        t.dayRules = [DayRule(date: "2026-12-31", name: "校庆")]
        let today = now, sel = "2026-12-14"
        save(AgendaWidgetView(timetable: t, now: today, selectedKey: sel).padding(16), 364, 600, "agenda-xl")
        save(AgendaWidgetView(timetable: t, now: today, selectedKey: sel).padding(16), 364, 600, "agenda-xl-light", .light)
        save(AgendaWidgetView(timetable: t, now: today).padding(16), 364, 382, "agenda-large")
        let nodes = NodeBoard.sample(now: now)
        save(NodeBoardView(board: nodes, now: now).padding(16), 364, 382, "nodes-large")
        save(NodeBoardView(board: nodes, now: now).padding(16), 364, 382, "nodes-large-light", .light)
        save(NodeBoardView(board: nodes, style: .compact, now: now, refresh: AnyView(Image(systemName: "arrow.clockwise").font(.system(size: 10.5, weight: .bold)).opacity(0.6))).padding(16), 364, 170, "nodes-medium")
        save(NodeBoardView(board: nodes, style: .compact, now: now).padding(16), 338, 158, "nodes-medium-light", .light)
        save(NodeBoardView(board: nodes, now: now.addingTimeInterval(3 * 3600)).padding(16), 364, 600, "nodes-xl-stale")
        let feed = FeedBox.sample(now: now)
        save(FeedBoardView(box: feed, read: ["s2"], now: now, links: false).padding(16), 364, 382, "feed-large")
        save(FeedBoardView(box: feed, read: ["s2"], now: now, links: false).padding(16), 364, 382, "feed-large-light", .light)
        save(FeedBoardView(box: feed, read: ["s0"], now: now, compact: true, links: false).padding(16), 364, 170, "feed-medium")
        save(FeedBoardView(box: feed, now: now, compact: true, links: false).padding(16), 338, 158, "feed-medium-light", .light)
        var c = t; c.colorful = true
        save(WeekGridView(timetable: c, date: now, periodRange: 1...11, now: now), 364, 600, "xl-colorful")
    }
}
