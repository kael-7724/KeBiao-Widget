import SwiftUI

struct ReportBody: View {
    let ip: String
    let report: Report?
    var body: some View {
        VStack(spacing: 12) {
            ScoreCard(ip: ip, report: report).id(report?.ip ?? "wait")
            if let r = report {
                facts(r)
                ForEach([("risk", "代理与信誉"), ("list", "黑名单"), ("route", "路由与注册"), ("geo", "归属地")], id: \.0) { g in SourceCard(title: g.1, group: g.0, report: r) }
                Text("归属地数据包含 [IP Geolocation by DB-IP](https://db-ip.com)").font(.footnote).foregroundStyle(Tone.quiet).padding(.top, 4)
            }
        }
    }
    private func facts(_ r: Report) -> some View {
        let l = [("归属", r.native.map { $0 ? "原生 IP" : "广播 IP" } ?? ""), ("类型", r.net), ("运营商", r.profile.org), ("自治系统", r.profile.asn), ("网段", r.profile.prefix), ("主机名", r.profile.host)].filter { !$0.1.isEmpty }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), alignment: .top)], spacing: 12) {
            ForEach(l, id: \.0) { k, v in
                VStack(alignment: .leading, spacing: 4) { Text(k).font(.system(size: 14)).foregroundStyle(Tone.quiet); Text(v).font(.system(size: 16, weight: .semibold)).lineLimit(3) }
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .topLeading).sheetCard(17).textSelection(.enabled)
            }
        }
    }
}

/// 大数字从 100 开始，一项一项扣下来
private struct ScoreCard: View {
    @Environment(\.accessibilityReduceMotion) private var still
    let ip: String, report: Report?
    @State private var stage = 0
    @State private var breathe = false
    @State private var touched: String?

    var body: some View {
        let cuts = report?.cuts ?? [], hit = cuts.filter { $0.cut > 0 }
        let now = max(0, 100 - hit.prefix(stage).reduce(0) { $0 + $1.cut })
        VStack(alignment: .leading, spacing: 0) {
            (Text(ip).fontWeight(.semibold) + Text(report.map { "  " + $0.profile.place } ?? "").foregroundStyle(.secondary)).font(.system(size: 16)).monospacedDigit().textSelection(.enabled)
            HStack(alignment: .center, spacing: 18) {
                Text(number(now, done: stage >= hit.count)).font(fat(118)).foregroundStyle(Tone.ink).contentTransition(.numericText(value: now)).fixedSize().frame(height: 112)
                    .opacity(report == nil ? 0.12 : 1).accessibilityIdentifier("score")
                VStack(alignment: .leading, spacing: 6) {
                    Text(report?.grade ?? "正在查").font(.system(size: 28, weight: .bold))
                    Text(words).font(.system(size: 14.5)).foregroundStyle(Tone.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }.padding(.top, 10)
            meter(hit, now).frame(height: 28).padding(.vertical, 12).accessibilityHidden(true)
            ForEach(cuts) { s in
                VStack(alignment: .leading, spacing: 3) {
                    HStack { Text(s.name).fontWeight(.semibold); Spacer(); Text(s.cut > 0 ? "−" + s.cut.formatted(.number.precision(.fractionLength(0...1))) : "0").fontWeight(s.cut > 0 ? .bold : .regular).foregroundStyle(s.cut > 0 ? Tone.ink : Tone.quiet).monospacedDigit() }
                    Text(s.why).font(.system(size: 15)).foregroundStyle(Tone.quiet)
                }
                .font(.system(size: 16)).padding(.vertical, 8).contentShape(Rectangle())
                .onTapGesture { withAnimation(.spring(duration: 0.35, bounce: 0.4)) { touched = touched == s.id ? nil : s.id } }
                .accessibilityElement(children: .combine)
            }
        }
        .sheetCard(22)
        .task {
            guard let r = report else { withAnimation(.easeInOut(duration: 1).repeatForever()) { breathe = true }; return }
            let n = r.cuts.filter { $0.cut > 0 }.count
            if still || r.score == nil { stage = n; return }
            for i in 0..<n { try? await Task.sleep(for: .milliseconds(i == 0 ? 250 : 330)); withAnimation(.spring(duration: 0.5, bounce: 0.15)) { stage = i + 1 } }
        }
    }
    private var words: String {
        guard let r = report else { return "正在问 32 个来源" }
        return r.score == nil ? "能用的来源太少，这次先不打分。到设置里接入更多来源，再查就有分了。" : "可信度\(r.confidence)，\(r.total) 个来源里有 \(r.used) 个给了结果。"
    }
    private func number(_ now: Double, done: Bool) -> String {
        guard let r = report else { return "100" }
        guard let s = r.score else { return "?" }
        return String(done ? s : Int(now.rounded()))
    }
    private func meter(_ hit: [Report.Step], _ now: Double) -> some View {
        GeometryReader { g in
            let gap: CGFloat = 4, w = g.size.width - gap * CGFloat(min(stage, hit.count))
            HStack(spacing: gap) {
                Capsule().fill(Tone.ink).frame(width: max(8, w * now / 100)).opacity(report == nil ? (breathe ? 0.5 : 0.12) : 1)
                ForEach(Array(hit.prefix(stage))) { s in
                    Capsule().fill(touched == s.id ? Tone.quiet : Tone.gone).frame(width: max(6, w * s.cut / 100)).scaleEffect(y: touched == s.id ? 1.25 : 1).transition(.scale(scale: 0.3, anchor: .leading).combined(with: .opacity))
                }
            }.frame(width: g.size.width, alignment: .leading).clipped(antialiased: false)
        }
    }
}

/// 有问题的逐行列；没问题的收成一排，点一下看说明
private struct SourceCard: View {
    let title: String, group: String, report: Report
    @State private var open: String?
    var body: some View {
        let all = report.sources.filter { $0.group == group }, listed = group == "route" || group == "geo"
        let rows = all.filter { $0.ok && (listed || $0.bad) }, chips = (listed ? [] : all.filter { $0.ok && !$0.bad }) + all.filter { !$0.ok && $0.id != "spur" }
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Tone.quiet).padding(.bottom, 8)
            ForEach(rows) { s in
                let odd = group == "geo" && s.cc != nil && report.cc != nil && s.cc != report.cc
                row(s.bad ? .bad : odd ? .odd : .fine, s.name) { Text(s.words).foregroundStyle(s.bad || odd ? Tone.ink : Tone.quiet) }
            }
            if group == "risk", !all.contains(where: { $0.id == "spur" && $0.ok }), let u = URL(string: "https://spur.us/context/\(report.ip)") {
                row(.out, "Spur") { Link(destination: u) { HStack(spacing: 4) { Text("去 Spur 看"); Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .semibold)) } }.foregroundStyle(Tone.ink) }
            }
            if !chips.isEmpty {
                Flow { ForEach(chips) { s in chip(s) } }.padding(.top, 8)
                if let s = chips.first(where: { $0.id == open }) { Text(detail(s)).font(.system(size: 15)).foregroundStyle(Tone.quiet).padding(.top, 12).transition(.opacity.combined(with: .offset(y: -6))) }
            }
        }.sheetCard(22)
    }
    private enum Kind { case fine, bad, odd, out }
    private func row<V: View>(_ k: Kind, _ name: String, @ViewBuilder _ value: () -> V) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: k == .fine ? "checkmark" : k == .out ? "arrow.up.right" : "exclamationmark").font(.system(size: 11, weight: .bold)).foregroundStyle(k == .bad ? Tone.reverse : Tone.ink)
                .frame(width: 24, height: 24).background(k == .bad ? Tone.ink : k == .odd ? .clear : Tone.soft, in: Circle()).overlay { if k == .odd { Circle().strokeBorder(Tone.ink, lineWidth: 1.6) } }
            Text(name).fontWeight(.semibold).fixedSize()
            value().multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing)
        }.font(.system(size: 16)).padding(.vertical, 8)
    }
    private func chip(_ s: Report.Source) -> some View {
        let on = open == s.id, good = s.ok && s.need != true
        return Button { withAnimation(.spring(duration: 0.35, bounce: 0.25)) { open = on ? nil : s.id } } label: {
            HStack(spacing: 5) { if good { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }; Text(s.name) }
                .font(.system(size: 15)).foregroundStyle(on ? Tone.reverse : good ? Tone.ink : Tone.quiet).padding(.horizontal, 13).frame(height: 36)
                .background(on ? Tone.ink : good ? Tone.soft : .clear, in: Capsule()).overlay { if !good && !on { Capsule().strokeBorder(Tone.hairline) } }.contentShape(Capsule())
        }.buttonStyle(.plain)
    }
    private func detail(_ s: Report.Source) -> String {
        s.state == "locked" ? "在设置里登录后可用" : s.state == "nokey" ? s.say + "，到设置里接入" : s.words
    }
}
