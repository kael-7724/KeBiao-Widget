import SwiftUI

/// 学业：绩点、成绩、修读进度、调课通知、空教室
struct StudyView: View {
    @EnvironmentObject var model: TimetableModel
    @State private var showSync = false
    @AppStorage("hideScores") private var hidden = false

    private var t: Timetable { model.timetable }
    private var terms: [String] { Array(Set((t.grades ?? []).map(\.term))).sorted(by: >) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let g = t.grades, !g.isEmpty {
                        summary(g)
                        ForEach(terms, id: \.self) { term in termBlock(term, g.filter { $0.term == term }) }
                    } else {
                        VStack(spacing: 10) {
                            Text("还没有成绩").font(.headline)
                            Text("登录教务系统同步后，这里会显示每学期的成绩和绩点。成绩只存在这台手机里。")
                                .font(.footnote).foregroundStyle(.secondary)
                            Button { showSync = true } label: { Text("从教务系统同步").frame(maxWidth: .infinity) }
                                .glassButtonStyle(prominent: true).controlSize(.large)
                        }
                        .multilineTextAlignment(.center)
                        .padding(18).glassCard(cornerRadius: 24)
                    }
                    if let n = t.notices, !n.isEmpty {
                        NavigationLink { NoticeList() } label: {
                            HStack { Text("调课通知").font(.body.bold()); Spacer(); Text("\(n.count) 条").foregroundStyle(.secondary); Image(systemName: "chevron.right").foregroundStyle(.tertiary) }
                                .padding(16).contentShape(Rectangle()).glassCard(cornerRadius: 20)
                        }
                        .buttonStyle(.plain)
                    }
                    if let d = t.lastSync {
                        Text("上次同步：\(d.cnDay) \(d.formatted(date: .omitted, time: .shortened))")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding()
                .padding(.bottom, 40)
            }
            .background(AppBackground())
            .navigationTitle("学业")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { hidden.toggle() } label: { Image(systemName: hidden ? "eye.slash" : "eye") }
                        .accessibilityLabel(hidden ? "显示分数" : "隐藏分数")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSync = true } label: { Image(systemName: "arrow.triangle.2.circlepath") }.accessibilityLabel("同步教务")
                }
            }
            .modifier(SettingsButton())
            .fullScreenCover(isPresented: $showSync) { WebImportView().environmentObject(model) }
        }
    }

    private func num(_ v: Double?, _ digits: Int = 2) -> String { v.map { String(format: "%.\(digits)f", $0) } ?? "–" }

    private func summary(_ g: [Grade]) -> some View {
        let p = t.progress
        let official = Double(p?.gpa ?? "")
        let credits = g.filter { ($0.point ?? 1) > 0 }.reduce(0) { $0 + $1.credit }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(hidden ? "••••" : num(official ?? Grade.gpa(g))).font(.system(size: 46, weight: .bold, design: .rounded).monospacedDigit())
                    Text(official == nil ? "平均绩点（按学分加权）" : "平均绩点（教务系统给出）").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(credits.formatted()).font(.title2.bold().monospacedDigit())
                    Text("已得学分").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let p, let total = Int(p.total), let passed = Int(p.passed), total > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: Double(min(passed, total)), total: Double(total)).tint(.primary)
                    Text("培养计划 \(total) 门：通过 \(passed)，在读 \(p.taking)，未修 \(p.left)" + (p.failed.isEmpty || p.failed == "0" ? "" : "，未通过 \(p.failed)"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(18)
        .glassCard(cornerRadius: 26)
    }

    private func termBlock(_ term: String, _ list: [Grade]) -> some View {
        DisclosureGroup {
            VStack(spacing: 0) {
                ForEach(list.sorted { $0.credit > $1.credit }) { g in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(g.name).font(.subheadline.weight(.semibold))
                            Text([g.credit.formatted() + " 学分", g.nature, g.examKind == "正常考试" ? "" : g.examKind].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(hidden ? "••" : g.score).font(.body.bold().monospacedDigit())
                        Text(hidden ? "" : num(g.point, 1)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 30, alignment: .trailing)
                    }
                    .padding(.vertical, 8)
                }
            }
            .padding(.top, 6)
        } label: {
            HStack {
                Text(term).font(.body.bold())
                Spacer()
                Text(hidden ? "" : "绩点 " + num(Grade.gpa(list))).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 20)
    }
}

struct NoticeList: View {
    @EnvironmentObject var model: TimetableModel
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                Text("同步时取回的课表已经包含这些变动，不需要再手动调。").font(.footnote).foregroundStyle(.secondary)
                ForEach(model.timetable.notices ?? []) { NoticeRow(notice: $0) }
            }
            .padding()
        }
        .background(AppBackground())
        .navigationTitle("调课通知")
        .navigationBarTitleDisplayMode(.inline)
    }
}
