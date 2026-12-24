import SwiftUI

/// 等待确认的一批操作：来自调课码，或 AI 收件箱
struct PendingOps: Identifiable {
    var id = UUID().uuidString
    var payload: AdjustPayload
    var inboxID: String?
    var hasEstimate = false

    init(payload: AdjustPayload) { self.payload = payload }
    init(inbox i: InboxItem) {
        id = i.id; inboxID = i.id
        payload = AdjustPayload(v: 1, note: i.note, ops: i.ops)
        hasEstimate = (i.summary ?? []).contains { $0.contains("估计") }
    }
}

/// 确认页：每一条都能单独勾选、修改；课表里对不上的会标出来，默认不勾
struct OpsSheet: View {
    @EnvironmentObject var model: TimetableModel
    @Environment(\.dismiss) private var dismiss
    let pending: PendingOps
    @State private var ops: [AdjustOp] = []
    @State private var on: [Bool] = []
    @State private var editing: Int?

    private var issues: [String?] { AdjustCode.problems(AdjustPayload(v: 1, note: nil, ops: ops), in: model.timetable) }
    private var chosen: [AdjustOp] { zip(ops, on).filter(\.1).map(\.0) }

    var body: some View {
        let issues = self.issues
        NavigationStack {
            List {
                if let note = pending.payload.note, !note.isEmpty {
                    Section(pending.inboxID == nil ? "说明" : "截图内容") { Text(note) }
                }
                Section {
                    ForEach(ops.indices, id: \.self) { i in
                        HStack(alignment: .top, spacing: 12) {
                            Button { on[i].toggle() } label: {
                                Image(systemName: on[i] ? "checkmark.circle.fill" : "circle").font(.title3)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(on[i] ? "取消选择" : "选择")
                            VStack(alignment: .leading, spacing: 3) {
                                Text(AdjustCode.describe(ops[i])).font(.callout)
                                if i < issues.count, let p = issues[i] {
                                    Label(p, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                            if canEdit(ops[i]) {
                                Button("改") { editing = i }.buttonStyle(.borderless).font(.callout.bold())
                            }
                        }
                        .opacity(on[i] ? 1 : 0.5)
                    }
                } header: { Text("选中 \(chosen.count) / \(ops.count) 项") } footer: {
                    if issues.contains(where: { $0 != nil }) { Text("带感叹号的和课表对不上，默认不执行。确认没问题可以手动勾上。") }
                    else if pending.hasEstimate { Text("部分结束时间是 AI 估计的，可以点「改」调整。") }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .navigationTitle(pending.inboxID == nil ? "确认调课" : "AI 识别的日程")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if let id = pending.inboxID {
                        Menu("稍后") {
                            Button("稍后再看") { dismiss() }
                            Button("忽略并删除", role: .destructive) { finish(id); dismiss() }
                        }
                    } else { Button("取消") { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        let list = chosen
                        model.change("已应用 \(list.count) 项") { $0 = AdjustCode.apply(AdjustPayload(v: 1, note: nil, ops: list), to: $0) }
                        if let id = pending.inboxID { finish(id) }
                        dismiss()
                    }
                    .bold().disabled(chosen.isEmpty)
                }
            }
            .sheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
                if let i = editing { OpEditor(op: ops[i]) { ops[i] = $0; on[i] = true } }
            }
            .onAppear {
                guard ops.isEmpty else { return }
                let p = AdjustCode.resolve(pending.payload, in: model.timetable)
                ops = p.ops
                on = AdjustCode.problems(p, in: model.timetable).map { $0 == nil }
            }
        }
        .interactiveDismissDisabled(pending.inboxID != nil)
    }

    private func finish(_ id: String) {
        InboxClient.markHandled(id)
        Task { await InboxClient.done(id) }
    }
    private func canEdit(_ o: AdjustOp) -> Bool { ["addAgenda", "addEvent", "addExam"].contains(o.op) }
}

/// 修改一条 AI 识别出来的日程
struct OpEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ItemDraft
    private let op: AdjustOp
    private let onSave: (AdjustOp) -> Void

    init(op: AdjustOp, onSave: @escaping (AdjustOp) -> Void) {
        self.op = op; self.onSave = onSave
        let times = (op.time ?? "").replacingOccurrences(of: "–", with: "-").split(separator: "-").map(String.init)
        var d = ItemDraft(agenda: AgendaItem(title: op.name ?? "", date: op.date ?? Adjustment.key(Date()), start: times.first,
                                             end: times.count > 1 ? times[1] : nil, kind: op.kind ?? "活动",
                                             location: op.location ?? "", note: op.note ?? ""))
        if op.op == "addExam" { d.kind = "考试" }
        if op.op == "addEvent" { d.kind = "课表安排" }
        _draft = State(initialValue: d)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("名称", text: $draft.title)
                Picker("类型", selection: $draft.kind) { ForEach(ItemDraft.kinds, id: \.self) { Text($0) } }
                DatePicker("日期", selection: $draft.day, displayedComponents: .date)
                Toggle("全天", isOn: $draft.allDay).tint(.switchOn)
                if !draft.allDay {
                    DatePicker(draft.kind == "截止" ? "截止时间" : "开始", selection: $draft.start, displayedComponents: .hourAndMinute)
                    if draft.kind != "截止" {
                        Toggle("有结束时间", isOn: $draft.hasEnd).tint(.switchOn)
                        if draft.hasEnd { DatePicker("结束", selection: $draft.end, displayedComponents: .hourAndMinute) }
                    }
                }
                TextField("地点", text: $draft.location)
            }
            .navigationTitle("修改")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("完成") { onSave(result()); dismiss() } }
            }
        }
    }

    private func result() -> AdjustOp {
        func hm(_ d: Date) -> String { String(format: "%02d:%02d", d.minutesOfDay / 60, d.minutesOfDay % 60) }
        var o = op
        o.op = draft.kind == "考试" ? "addExam" : (draft.kind == "课表安排" ? "addEvent" : "addAgenda")
        o.kind = o.op == "addAgenda" ? draft.kind : nil
        o.name = draft.title; o.date = Adjustment.key(draft.day); o.location = draft.location.isEmpty ? nil : draft.location
        if draft.allDay { o.time = nil }
        else { o.time = hm(draft.start) + (draft.kind != "截止" && draft.hasEnd && draft.end > draft.start ? "-" + hm(draft.end) : "") }
        return o
    }
}
