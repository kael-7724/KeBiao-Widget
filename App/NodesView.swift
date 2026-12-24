import SwiftUI

struct NodesView: View {
    @Environment(Store.self) private var store
    @State private var adding = Launch.value("-add") != nil
    var body: some View {
        NavigationStack {
            Group {
                if store.subs.isEmpty {
                    VStack(spacing: 20) {
                        Image(systemName: "point.3.connected.trianglepath.dotted").font(.system(size: 46, weight: .light))
                        Text("导入机场的订阅链接，\n看看每个节点的出口 IP 干不干净").multilineTextAlignment(.center).foregroundStyle(Tone.quiet)
                        SolidPill(title: "导入订阅", icon: "plus") { adding = true }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 60)
                } else {
                    ScrollView { LazyVStack(spacing: 12) { ForEach(store.subs) { SubCard(sub: $0) } }.padding(.horizontal, 12).padding(.bottom, 20) }
                        .scrollIndicators(.hidden)
                        .refreshable { for s in store.subs { store.start(s.id) } }
                }
            }
            .background(Tone.ground.ignoresSafeArea())
            .toolbar { if !store.subs.isEmpty { ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("导入订阅") } } }
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationDestination(for: Node.self) { ReportPage(ip: $0.exit ?? "", title: $0.name) }
        }
        .sheet(isPresented: $adding) { AddSheet() }
    }
}

private struct SubCard: View {
    @Environment(Store.self) private var store
    let sub: Sub
    @State private var asking = false
    var body: some View {
        let work = store.working[sub.id], alive = sub.nodes.filter { $0.exit != nil }.count
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(sub.name).font(.title2.bold()).lineLimit(1)
                    Text(work ?? [ "\(sub.nodes.count) 个节点" + (sub.tested == nil ? "" : "，\(alive) 个能连上"), sub.usage].filter { !$0.isEmpty }.joined(separator: "，"))
                        .font(.system(size: 14.5)).foregroundStyle(Tone.quiet).monospacedDigit().contentTransition(.numericText())
                }
                Spacer(minLength: 0)
                if work == nil { RoundButton(icon: "play.fill", label: "测一遍", plain: true) { store.start(sub.id) } } else { RoundButton(icon: "stop.fill", label: "停下", plain: true, spin: true) { store.stop(sub.id) } }
                Menu {
                    Button("复制订阅链接", systemImage: "doc.on.doc") { UIPasteboard.general.string = sub.url }
                    Button("删除订阅", systemImage: "trash", role: .destructive) { asking = true }
                } label: { Image(systemName: "ellipsis").font(.system(size: 16, weight: .medium)).foregroundStyle(Tone.ink).frame(width: 44, height: 44).background(Tone.soft, in: Circle()) }.accessibilityLabel("更多")
            }.padding(.bottom, 8)
            if let t = store.trouble[sub.id] { Label(t, systemImage: "exclamationmark.circle").font(.system(size: 14.5)).padding(.bottom, 6) }
            ForEach(sub.sorted) { n in
                let row = Row(score: n.score, title: n.name, sub: line(n), tags: n.exit == nil ? [] : Row.tags(net: n.net, native: n.native, moved: n.moved))
                Group { if n.exit != nil { NavigationLink(value: n) { row }.buttonStyle(.plain) } else { row } }
                    .contextMenu {
                        if let e = n.exit { Button("复制出口 IP", systemImage: "doc.on.doc") { UIPasteboard.general.string = e } }
                        if let w = n.why { Section(w) { Button("复制报错", systemImage: "exclamationmark.bubble") { UIPasteboard.general.string = w } } }
                        if n.raw != nil { Button("只测这个节点", systemImage: "play") { store.start(sub.id, only: n.key) } }
                        if n.moved, let p = n.prev { Section("之前的出口是 \(p)") { Button("复制之前的 IP", systemImage: "clock") { UIPasteboard.general.string = p } } }
                    }
            }
        }
        .sheetCard()
        .confirmationDialog("删除「\(sub.name)」？", isPresented: $asking, titleVisibility: .visible) { Button("删除", role: .destructive) { withAnimation { store.remove(sub.id) } } } message: { Text(sub.synced ? "网站上的也会一起删掉。" : "") }
    }
    private func line(_ n: Node) -> String {
        if let e = n.exit { return [e, n.place ?? n.loc ?? "", n.ms.map { "\($0) ms" } ?? ""].filter { !$0.isEmpty }.joined(separator: "，") }
        if Launch.value("-why") != nil, let w = n.why { return w }
        return n.err ?? "\(n.type)，还没测"
    }
}

private struct AddSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var url = ""
    @State private var name = ""
    @State private var trouble = ""
    @State private var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("导入订阅").font(.title2.bold()); Spacer(); RoundButton(icon: "doc.on.clipboard", label: "粘贴", plain: true) { url = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? url } }
            TextField("订阅链接", text: $url).keyboardType(.URL).modifier(Pill()).accessibilityIdentifier("url")
            TextField("名字，可以不填", text: $name).modifier(Pill()).accessibilityIdentifier("name")
            SolidPill(title: busy ? "正在导入" : "导入", wide: true) {
                busy = true; trouble = ""
                Task { do { try await store.add(url: url, name: name.trimmingCharacters(in: .whitespaces)); dismiss() } catch { trouble = error.localizedDescription }; busy = false }
            }.disabled(busy || url.isEmpty).opacity(url.isEmpty ? 0.4 : 1).padding(.top, 4)
            Text(trouble.isEmpty ? "节点的账号密码只留在手机里。测之前最好先关掉别的 VPN，结果才准。" : trouble).font(.footnote).foregroundStyle(trouble.isEmpty ? Tone.quiet : Tone.ink).frame(maxWidth: .infinity, minHeight: 36, alignment: .top).multilineTextAlignment(.center)
        }
        .padding(22).presentationDetents([.height(370)]).presentationCornerRadius(34)
    }
}

struct Pill: ViewModifier {
    func body(content: Content) -> some View {
        content.textInputAutocapitalization(.never).autocorrectionDisabled().font(.system(size: 17)).padding(.horizontal, 20).frame(height: 52).background(Tone.soft, in: Capsule())
    }
}
