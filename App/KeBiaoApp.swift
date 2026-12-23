import SwiftUI
import WidgetKit

@main
struct KeBiaoApp: App {
    @StateObject private var model = TimetableModel()
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .tint(.white)
        }
        .backgroundTask(.appRefresh(InboxClient.refreshTaskID)) {
            await InboxClient.backgroundCheck()
        }
    }
}

final class TimetableModel: ObservableObject {
    @Published var timetable: Timetable {
        didSet {
            TimetableStore.save(timetable)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
    init() { timetable = TimetableStore.load() }

    var maxPeriod: Int { timetable.periods.map(\.index).max() ?? 12 }

    func upsert(_ c: Course) {
        if let i = timetable.courses.firstIndex(where: { $0.id == c.id }) {
            timetable.courses[i] = c
        } else {
            timetable.courses.append(c)
        }
    }
    func delete(_ c: Course) { timetable.courses.removeAll { $0.id == c.id } }
}

let weekdayNames = ["", "周一", "周二", "周三", "周四", "周五", "周六", "周日"]

struct ContentView: View {
    @EnvironmentObject var model: TimetableModel
    @State private var shownDate = Date()
    @State private var editing: Course?
    @State private var showSettings = false
    @State private var showImport = false
    @State private var pendingAdjust: PendingAdjust?
    @State private var inboxQueue: [InboxItem] = []
    @State private var currentInbox: InboxItem?
    @Environment(\.scenePhase) private var scenePhase
    @State private var badCode = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    weekBar
                    WeekGridView(timetable: model.timetable, date: shownDate,
                                 periodRange: 1...model.maxPeriod, glassBlocks: true, showTeacher: true)
                        .frame(height: CGFloat(model.maxPeriod) * 64 + 44)
                        .padding(.vertical, 10)
                        .padding(.horizontal, 4)
                        .glassCard(cornerRadius: 28)

                    if model.timetable.courses.isEmpty || model.timetable.courses.count <= 3 {
                        Button { showImport = true } label: {
                            Label("从教务系统一键导入课表", systemImage: "globe").frame(maxWidth: .infinity)
                        }
                        .glassButtonStyle(prominent: true)
                        .controlSize(.large)
                    }

                    if !model.timetable.upcomingAgenda.isEmpty { agendaSection }

                    if !model.timetable.examList.isEmpty { examSection }

                    AdjustmentList()

                    courseList

                    if !TimetableStore.isShared {
                        Text("提示：当前签名没有 App Group，小组件读不到这里的修改。到「设置 → 小组件」看详情。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .background(AppBackground())
            .navigationTitle("课表")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { pasteCode() } label: { Image(systemName: "wand.and.stars") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showImport = true } label: { Image(systemName: "square.and.arrow.down.on.square") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editing = Course(name: "", teacher: "", location: "", weekday: 1,
                                         startPeriod: 1, endPeriod: 2,
                                         colorHex: Palette.colors.randomElement()!)
                    } label: { Image(systemName: "plus") }
                }
            }
            .sheet(item: $editing) { c in EditCourseView(course: c).environmentObject(model) }
            .sheet(isPresented: $showSettings) { SettingsView().environmentObject(model) }
            .sheet(item: $currentInbox) { item in
                InboxSheet(item: item) { showNextInbox() }.environmentObject(model)
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { refreshInbox() }
                if phase == .background { InboxClient.scheduleRefresh() }
            }
            .task { refreshInbox() }
            .sheet(item: $pendingAdjust) { p in AdjustSheet(payload: p.payload).environmentObject(model) }
            .alert("没识别到调课码", isPresented: $badCode) { Button("好") {} } message: {
                Text("先在 Claude 里复制调课码（KEBIAO1: 开头），再点这个按钮。")
            }
            .onOpenURL { url in
                if let p = AdjustCode.parse(url.absoluteString) { pendingAdjust = PendingAdjust(payload: p) }
            }
            .fullScreenCover(isPresented: $showImport) { WebImportView().environmentObject(model) }
        }
    }

    private func refreshInbox() {
        guard InboxClient.enabled else { return }
        Task {
            await InboxClient.uploadContext(model.timetable)
            guard let items = try? await InboxClient.fetch() else { return }
            await MainActor.run {
                inboxQueue = items
                if currentInbox == nil, pendingAdjust == nil, !items.isEmpty {
                    currentInbox = inboxQueue.removeFirst()
                }
            }
        }
    }

    private func showNextInbox() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if !inboxQueue.isEmpty { currentInbox = inboxQueue.removeFirst() }
        }
    }

    private func pasteCode() {
        if let s = UIPasteboard.general.string, let p = AdjustCode.parse(s) {
            pendingAdjust = PendingAdjust(payload: p)
        } else {
            badCode = true
        }
    }

    private var weekBar: some View {
        let week = model.timetable.weekNumber(for: shownDate)
        return HStack {
            Button { shift(-7) } label: { Image(systemName: "chevron.left") }
            Spacer()
            VStack(spacing: 2) {
                Text(week.map { "第 \($0) 周" } ?? "本周")
                    .font(.headline)
                Button("回到今天") { shownDate = Date() }
                    .font(.caption)
            }
            Spacer()
            Button { shift(7) } label: { Image(systemName: "chevron.right") }
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .glassCapsule()
    }

    private func shift(_ d: Int) {
        shownDate = Calendar.current.date(byAdding: .day, value: d, to: shownDate) ?? shownDate
    }

    /// 日程：方案 C 的倒计时卡片样式，最近的一条白底高亮
    private var agendaSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("日程（长按可删除）").font(.headline)
            ForEach(Array(model.timetable.upcomingAgenda.prefix(20).enumerated()), id: \.element.id) { i, it in
                let n = it.daysFrom(Date())
                let hero = i == 0
                HStack(spacing: 14) {
                    VStack(spacing: 0) {
                        Text(n == 0 ? "今天" : "\(n)")
                            .font(.system(size: n == 0 ? 20 : (hero ? 38 : 30), weight: .bold, design: .rounded).monospacedDigit())
                        if n > 0 { Text(it.isDeadline ? "天截止" : "天后").font(.caption2.weight(.semibold)).opacity(0.6) }
                    }
                    .frame(width: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.kind).font(.caption2.weight(.bold)).opacity(0.5)
                        Text(it.title).font(.body.weight(.semibold))
                        Text((it.day?.formatted(.dateTime.month().day().weekday()) ?? it.date) + "  " + it.timeText
                             + (it.location.isEmpty ? "" : " · " + it.location))
                            .font(.caption).opacity(0.6)
                    }
                    Spacer()
                }
                .padding(14)
                .foregroundStyle(hero ? Color.black : Color.white)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
                    if hero { shape.fill(Color.white) }
                    else if it.isDeadline { shape.strokeBorder(Color.white, lineWidth: 1.2) }
                    else { shape.fill(Color.white.opacity(0.1)) }
                }
                .contextMenu {
                    Button("删除", role: .destructive) { model.timetable.agenda?.removeAll { $0.id == it.id } }
                }
            }
        }
    }

    private var examSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("考试安排（长按可删除）").font(.headline)
            ForEach(model.timetable.examList) { e in
                let past = e.end < Date()
                HStack(spacing: 12) {
                    VStack(spacing: 0) {
                        Text(past ? "已考" : (e.daysLeft <= 0 ? "今天" : "\(e.daysLeft)"))
                            .font(.system(size: past || e.daysLeft <= 0 ? 15 : 24, weight: .heavy).monospacedDigit())
                        if !past && e.daysLeft > 0 { Text("天").font(.caption2) }
                    }
                    .frame(width: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.name).font(.body.bold())
                        Text(e.start.formatted(.dateTime.month().day().weekday()) + "  " + e.timeText)
                            .font(.caption).foregroundStyle(.secondary)
                        Text("@" + e.location).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(12)
                .opacity(past ? 0.45 : 1)
                .glassCard(cornerRadius: 18, tint: !past && e.daysLeft <= 7 ? .white.opacity(0.18) : nil)
                .contextMenu {
                    Button("删除这场考试", role: .destructive) {
                        model.timetable.exams?.removeAll { $0.id == e.id }
                    }
                }
            }
        }
    }

    private var courseList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("全部课程（点按编辑）").font(.headline)
            ForEach(model.timetable.courses.sorted {
                ($0.weekday, $0.startPeriod) < ($1.weekday, $1.startPeriod)
            }) { c in
                Button { editing = c } label: {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 3).fill((model.timetable.colorful ?? false) ? Color(hex: c.colorHex) : Color.white.opacity(0.55)).frame(width: 6)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name).font(.body.bold())
                            Text("\(weekdayNames[c.weekday]) 第\(c.startPeriod)-\(c.endPeriod)节 · \(c.teacher) · \(c.location)")
                                .font(.caption).foregroundStyle(.secondary)
                            if !c.weeks.isEmpty {
                                Text("周次：" + weeksText(c.weeks)).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .padding(12)
                    .glassCard(cornerRadius: 18, interactive: true)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// [1,2,3,5,7] -> "1-3, 5, 7"
func weeksText(_ w: [Int]) -> String {
    let s = Array(Set(w)).sorted()
    var parts: [String] = []
    var i = 0
    while i < s.count {
        var j = i
        while j + 1 < s.count && s[j + 1] == s[j] + 1 { j += 1 }
        parts.append(i == j ? "\(s[i])" : "\(s[i])-\(s[j])")
        i = j + 1
    }
    return parts.joined(separator: ", ")
}

/// "1-8, 10, 12-16" -> [1...8, 10, 12...16]
func parseWeeks(_ text: String) -> [Int] {
    var out: [Int] = []
    let normalized = text.replacingOccurrences(of: "，", with: ",")
        .replacingOccurrences(of: "－", with: "-")
        .replacingOccurrences(of: "—", with: "-")
    for part in normalized.split(separator: ",") {
        let p = part.trimmingCharacters(in: .whitespaces)
        let r = p.split(separator: "-").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        if r.count == 2, r[0] <= r[1] { out += Array(r[0]...r[1]) }
        else if r.count == 1 { out.append(r[0]) }
    }
    return Array(Set(out)).sorted()
}
