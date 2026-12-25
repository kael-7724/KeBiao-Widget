import SwiftUI

struct SyncBox: Identifiable { let id = UUID(); let result: SyncResult }

/// 一键同步的确认页：先看清楚会变什么，再写入
struct SyncPreview: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    let result: SyncResult
    var onDone: () -> Void
    @State private var keepEdits = true
    @State private var usePeriods = true
    @State private var fillHolidays = true

    var body: some View {
        let (_, diff) = SyncMerge.merge(result, into: model.timetable, keepEdits: keepEdits, usePeriods: usePeriods)
        NavigationStack {
            List {
                Section {
                    ForEach(result.terms, id: \.id) { t in
                        LabeledContent {
                            Text("\(Set(t.raws.map(\.name)).count) 门课" + (t.practices.isEmpty ? "" : " + \(t.practices.count) 门实践课"))
                        } label: {
                            Text(t.name)
                            if let d = t.week1Monday { Text("第 1 周：\(d.cnDay) 起").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    if let w = diff.weekAfter {
                        LabeledContent("今天", value: diff.weekBefore != nil && diff.weekBefore != w ? "第 \(w) 周（原来显示第 \(diff.weekBefore!) 周）" : "第 \(w) 周")
                    }
                } header: { Text("学期") }

                if !diff.added.isEmpty || !diff.removed.isEmpty {
                    Section("和现在的课表比") {
                        ForEach(diff.added, id: \.self) { Label($0, systemImage: "plus") }
                        ForEach(diff.removed, id: \.self) { Label($0, systemImage: "minus").foregroundStyle(.secondary) }
                    }
                    .font(.callout)
                }
                if !diff.editedKept.isEmpty {
                    Section {
                        Toggle("保留我改过的课", isOn: $keepEdits).tint(.switchOn)
                        ForEach(diff.editedKept, id: \.self) { Text($0).font(.callout) }
                    } footer: { Text("关掉后会用教务系统里的内容覆盖。") }
                }
                if !diff.manualKept.isEmpty {
                    Section("手动加的课，会保留") { ForEach(diff.manualKept, id: \.self) { Text($0).font(.callout) } }
                }
                if let ex = result.exams, !ex.isEmpty {
                    Section("\(ex.count) 场考试") { ForEach(ex) { ExamLine(exam: $0) } }
                }
                Section {
                    if let g = result.grades {
                        LabeledContent("成绩", value: "\(g.count) 门" + (diff.newGrades.isEmpty ? "" : "，新出 \(diff.newGrades.count) 门"))
                        ForEach(diff.newGrades) { Text("新：\($0.name)").font(.callout) }
                    }
                    if let n = result.notices { LabeledContent("调课通知", value: "\(n.count) 条") }
                    if diff.periodsDiffer { Toggle("节次时间也用教务的", isOn: $usePeriods).tint(.switchOn) }
                    if !Holidays.isFilled(model.timetable) { Toggle("填入 2027 年法定节假日", isOn: $fillHolidays).tint(.switchOn) }
                } footer: {
                    if !result.errors.isEmpty { Text("这几项没取到，会保留原来的：" + result.errors.joined(separator: "、")) }
                    else { Text("成绩和通知只存在这台手机里。如果开了 AI 收件箱，课程名、时间和教室会发到你自己的服务器，用来帮助识别。") }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle("确认同步")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("写入") {
                        let fill = fillHolidays && !Holidays.isFilled(model.timetable)
                        JWCheck.synced(); model.jwNews = nil
                        if JWCheck.enabled { InboxClient.requestNotificationPermission() }
                        model.change("已同步教务") { t in
                            t = SyncMerge.merge(result, into: t, keepEdits: keepEdits, usePeriods: usePeriods).0
                            if fill { Holidays.fill(&t) }
                        }
                        dismiss(); onDone()
                    }.bold()
                }
            }
        }
    }
}

/// 空教室：借用浏览器里已经登录的教务页面查询
struct RoomFinder: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var state: WebState

    struct Option: Codable, Identifiable, Hashable { var id: String; var name: String }
    struct Options: Codable { var ok: Bool; var campuses: [Option]?; var buildings: [Option]? }
    struct Room: Codable, Hashable { var name: String; var seats: Int; var kind: String; var building: String }
    struct Rooms: Codable { var ok: Bool; var rooms: [Room]? }

    @AppStorage("roomCampus") private var campus = ""
    @AppStorage("roomBuilding") private var building = ""
    @State private var options: Options?
    @State private var day = Date()
    @State private var from = 1
    @State private var to = 2
    @State private var rooms: [Room]?
    @State private var busy = false
    @State private var failed = false

    private var term: Term? { model.timetable.term(on: day).flatMap { $0.id.contains("local") ? nil : $0 } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let o = options {
                        Picker("校区", selection: $campus) { ForEach(o.campuses ?? []) { Text($0.name).tag($0.id) } }
                        Picker("教学楼", selection: $building) {
                            Text("全部").tag("")
                            ForEach(o.buildings ?? []) { Text($0.name).tag($0.id) }
                        }
                    }
                    DatePicker("日期", selection: $day, displayedComponents: .date)
                    Stepper("从第 \(from) 节  \(model.timetable.period(from)?.start ?? "")", value: $from, in: 1...model.maxPeriod)
                    Stepper("到第 \(max(from, to)) 节  \(model.timetable.period(max(from, to))?.end ?? "")", value: $to, in: from...model.maxPeriod)
                    Button { search() } label: {
                        HStack { Text(busy ? "查询中…" : "查询"); if busy { Spacer(); ProgressView() } }
                    }
                    .disabled(busy || term == nil || options == nil)
                } footer: {
                    if term == nil { Text("这一天不在已同步的学期里，请先「一键同步」。") }
                    else if failed { Text("没查到，可能登录过期了，请回到网页重新登录。") }
                }
                if let rooms {
                    Section("\(rooms.count) 间空闲") {
                        ForEach(rooms, id: \.self) { r in
                            LabeledContent(r.name, value: "\(r.seats) 座" + (r.kind.isEmpty ? "" : " · " + r.kind))
                        }
                    }
                }
            }
            .navigationTitle("空教室")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .onChange(of: from) { _, v in to = max(to, v) }
            .task {
                // 默认查现在（或接下来）这节
                let m = Date().minutesOfDay
                if let p = model.timetable.periods.first(where: { $0.endMinutes > m }) { from = p.index; to = min(p.index + 1, model.maxPeriod) }
                if let s = await state.runScript("RoomScript", args(mode: "options")), let d = s.data(using: .utf8),
                   let o = try? JSONDecoder().decode(Options.self, from: d), o.ok {
                    options = o
                    if !(o.campuses ?? []).contains(where: { $0.id == campus }) { campus = o.campuses?.first?.id ?? "" }
                    if !(o.buildings ?? []).contains(where: { $0.id == building }) { building = "" }
                } else { failed = true }
            }
        }
    }

    private func args(mode: String) -> [String: Any] {
        let parts = (term?.id ?? "").split(separator: "-").map(String.init)
        return ["mode": mode, "campus": campus, "building": building,
                "xnm": parts.first ?? "", "xqm": parts.count > 1 ? parts[1] : "",
                "week": term?.rawWeek(for: day) ?? 1, "weekday": day.isoWeekday, "from": from, "to": max(from, to)]
    }

    private func search() {
        busy = true; failed = false
        Task {
            defer { busy = false }
            if let s = await state.runScript("RoomScript", args(mode: "query")), let d = s.data(using: .utf8),
               let r = try? JSONDecoder().decode(Rooms.self, from: d), r.ok { rooms = r.rooms ?? [] }
            else { rooms = nil; failed = true }
        }
    }
}
