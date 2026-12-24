import SwiftUI

struct LookupView: View {
    @Environment(Store.self) private var store
    @Namespace private var ns
    @State private var text = Launch.value("-ip") ?? ""
    @State private var asked: String?
    @State private var report: Report?
    @State private var trouble: String?
    @State private var job: Task<Void, Never>?
    @State private var path = NavigationPath()
    @State private var pasting = false
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                Tone.ground.ignoresSafeArea()
                if let asked { ScrollView { ReportBody(ip: asked, report: report).padding(.horizontal, 12).padding(.bottom, 20) }.scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately).transition(.opacity.combined(with: .offset(y: 30))) }
                else { home }
            }
            .safeAreaInset(edge: .bottom) { if asked != nil { field.padding(.horizontal, 16).padding(.bottom, 10) } }
            .toolbar {
                if asked != nil { ToolbarItem(placement: .topBarLeading) { Button { clear() } label: { Image(systemName: "chevron.left") }.accessibilityLabel("回到首页") } }
                if asked != nil, store.me.login, report != nil { ToolbarItem(placement: .topBarTrailing) { Button { go(asked!, fresh: true) } label: { Image(systemName: "arrow.clockwise") }.accessibilityLabel("重新查一次") } }
                ToolbarItem(placement: .topBarTrailing) { Button { pasting = true } label: { Image(systemName: "list.bullet") }.accessibilityLabel("批量查询") }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationDestination(for: [String].self) { BatchView(ips: $0) }
            .navigationDestination(for: Report.self) { ReportPage(ip: $0.ip, known: $0) }
        }
        .sheet(isPresented: $pasting) { PasteSheet { path.append($0) } single: { go($0) } }
        .onAppear { if Launch.value("-ip") != nil, asked == nil { go(text) } }
    }

    private var home: some View {
        VStack(spacing: 0) {
            Spacer()
            Mark().padding(.bottom, 40)
            field.padding(.horizontal, 20)
            if let trouble { Text(trouble).font(.subheadline).foregroundStyle(Tone.quiet).padding(.top, 14) }
            Flow(gap: 10, centered: true) {
                if !store.me.ip.isEmpty { quick("scope", "我的 IP", store.me.ip) }
                ForEach(store.recents.filter { $0 != store.me.ip }.prefix(4), id: \.self) { quick("clock.arrow.circlepath", $0, $0) }
            }.padding(.horizontal, 20).padding(.top, 18)
            Spacer(); Spacer()
        }
        .contentShape(Rectangle()).onTapGesture { typing = false }
    }
    private func quick(_ icon: String, _ title: String, _ ip: String) -> some View {
        Button { go(ip) } label: {
            HStack(spacing: 7) { Image(systemName: icon).font(.system(size: 13, weight: .medium)); Text(title).font(.system(size: 15)).monospacedDigit().lineLimit(1) }
                .foregroundStyle(Tone.ink).padding(.horizontal, 16).frame(height: 42).contentShape(Capsule())
        }.buttonStyle(.plain).glass(Capsule())
    }
    private var field: some View {
        HStack(spacing: 6) {
            TextField("输入 IP 地址", text: $text).font(.system(size: 18, weight: .medium)).monospacedDigit()
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.numbersAndPunctuation).submitLabel(.search)
                .focused($typing).onSubmit { go(text) }.accessibilityIdentifier("ip")
            Button { go(text) } label: {
                Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .semibold)).foregroundStyle(Tone.reverse).frame(width: 50, height: 50).background(Tone.ink, in: Circle())
            }.buttonStyle(.plain).accessibilityLabel("查询")
        }
        .padding(.leading, 22).padding(.trailing, 5).frame(height: 60).glass(Capsule())
        .matchedGeometryEffect(id: "field", in: ns)
        .onChange(of: text) { _, t in let l = Scan.ips(t); if l.count > 1 { text = ""; path.append(l) } }
    }

    private func go(_ raw: String, fresh: Bool = false) {
        let ip = raw.trimmingCharacters(in: .whitespacesAndNewlines); guard !ip.isEmpty else { typing = true; return }
        typing = false; text = ip; trouble = nil; job?.cancel()
        withAnimation(.spring(duration: 0.5, bounce: 0.18)) { asked = ip; report = nil }
        job = Task {
            do {
                let r = try await Site.check(ip, fresh: fresh); guard !Task.isCancelled else { return }
                report = r; text = r.ip; store.remember(r.ip)
            } catch is CancellationError {} catch { withAnimation(.spring(duration: 0.45)) { asked = nil; trouble = error.localizedDescription } }
        }
    }
    private func clear() { job?.cancel(); text = ""; withAnimation(.spring(duration: 0.5, bounce: 0.18)) { asked = nil; report = nil } }
}

/// 从列表里点进来的单独一页
struct ReportPage: View {
    @Environment(Store.self) private var store
    let ip: String
    var title = "", known: Report?
    @State private var report: Report?
    @State private var trouble: String?
    var body: some View {
        ScrollView {
            if let trouble { Text(trouble).foregroundStyle(Tone.quiet).padding(.top, 80) } else { ReportBody(ip: ip, report: report ?? known).padding(.horizontal, 12).padding(.bottom, 20) }
        }
        .scrollIndicators(.hidden).background(Tone.ground.ignoresSafeArea()).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .task { guard known == nil, report == nil else { return }; do { report = try await Site.check(ip); store.remember(ip) } catch is CancellationError {} catch { trouble = error.localizedDescription } }
    }
}

struct PasteSheet: View {
    @Environment(\.dismiss) private var dismiss
    let many: ([String]) -> Void, single: (String) -> Void
    @State private var text = ""
    @FocusState private var typing: Bool
    var body: some View {
        let l = Array(Scan.ips(text).prefix(50))
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text("批量查询").font(.title2.bold()); Spacer(); RoundButton(icon: "doc.on.clipboard", label: "粘贴", plain: true) { text += (text.isEmpty ? "" : "\n") + (UIPasteboard.general.string ?? "") } }
            TextEditor(text: $text).font(.system(size: 17)).monospacedDigit().scrollContentBackground(.hidden).padding(14).autocorrectionDisabled().textInputAutocapitalization(.never)
                .focused($typing).accessibilityIdentifier("ips")
                .background(Tone.soft, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(alignment: .topLeading) { if text.isEmpty { Text("贴一串 IP，或者一整段带 IP 的文字").foregroundStyle(Tone.quiet).padding(.horizontal, 19).padding(.vertical, 22).allowsHitTesting(false) } }
            SolidPill(title: l.isEmpty ? "查询" : "查询 \(l.count) 个", wide: true) { guard let f = l.first else { return }; dismiss(); if l.count > 1 { many(l) } else { single(f) } }
                .opacity(l.isEmpty ? 0.4 : 1).disabled(l.isEmpty)
        }
        .padding(22).presentationDetents([.medium, .large]).presentationCornerRadius(34)
        .onAppear { typing = true }
    }
}

struct BatchView: View {
    @Environment(Store.self) private var store
    let ips: [String]
    @State private var done: [String: Report] = [:]
    @State private var failed: [String: String] = [:]
    private var order: [String] {
        func rank(_ ip: String) -> Int { done[ip].map { $0.score ?? -1 } ?? (failed[ip] != nil ? -2 : -3) }
        return ips.enumerated().sorted { rank($0.element) != rank($1.element) ? rank($0.element) > rank($1.element) : $0.offset < $1.offset }.map(\.element)
    }
    var body: some View {
        let n = done.count + failed.count
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("批量查询").font(.title2.bold())
                        Text(n < ips.count ? "查到第 \(n + 1) 个，共 \(ips.count) 个" : "\(ips.count) 个，按分数从高到低").font(.subheadline).foregroundStyle(Tone.quiet).contentTransition(.numericText())
                    }
                    Spacer()
                    ShareLink(item: table) { Image(systemName: "square.and.arrow.up").font(.system(size: 16, weight: .medium)).frame(width: 44, height: 44).background(Tone.soft, in: Circle()) }.buttonStyle(.plain).accessibilityLabel("分享结果")
                }.padding(.bottom, 8)
                ForEach(order, id: \.self) { ip in
                    if let r = done[ip] {
                        NavigationLink(value: r) { Row(score: r.score, title: ip, sub: [r.grade, r.profile.place].filter { !$0.isEmpty }.joined(separator: "，"), tags: Row.tags(net: r.net, native: r.native)) }.buttonStyle(.plain)
                    } else { Row(score: nil, title: ip, sub: failed[ip] ?? "正在查", busy: failed[ip] == nil) }
                }
            }.sheetCard().padding(.horizontal, 12)
        }
        .scrollIndicators(.hidden).background(Tone.ground.ignoresSafeArea()).navigationBarTitleDisplayMode(.inline)
        .task { if done.isEmpty { await run() } }
    }
    private var table: String { order.map { ip in let r = done[ip]; return [ip, r?.score.map(String.init) ?? "-", r?.grade ?? failed[ip] ?? "", r?.net ?? "", r?.profile.place ?? ""].joined(separator: "\t") }.joined(separator: "\n") }
    private func run() async {
        await withTaskGroup(of: (String, Result<Report, Error>).self) { g in
            var rest = ips.makeIterator()
            func next() { if !Task.isCancelled, let ip = rest.next() { g.addTask { do { return (ip, .success(try await Site.check(ip, patient: true))) } catch { return (ip, .failure(error)) } } } }
            for _ in 0..<3 { next() }
            for await (ip, r) in g {
                withAnimation(.smooth) { switch r { case .success(let v): done[ip] = v; case .failure(let e): if !(e is CancellationError) { failed[ip] = e.localizedDescription } } }
                next()
            }
        }
    }
}

/// 批量和节点共用的一行
struct Row: View {
    let score: Int?, title: String, sub: String
    var tags: [(String, Bool)] = [], busy = false
    static func tags(net: String?, native: Bool?, moved: Bool = false) -> [(String, Bool)] {
        var t: [(String, Bool)] = moved ? [("IP 变了", true)] : []
        if let net, !net.isEmpty { t.append((net, net == "机房" && !moved)) }
        if let native, t.count < 2 { t.append((native ? "原生" : "广播", false)) }
        return t
    }
    var body: some View {
        HStack(spacing: 10) {
            Text(score.map(String.init) ?? "?").font(fat(38)).foregroundStyle(score == nil ? Tone.gone : Tone.ink).fixedSize().frame(width: 62, height: 40, alignment: .leading)
                .opacity(busy ? 0.5 : 1).contentTransition(.numericText())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 17, weight: .semibold)).lineLimit(1).monospacedDigit()
                Text(sub).font(.system(size: 14)).foregroundStyle(Tone.quiet).lineLimit(1).monospacedDigit()
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 4) { ForEach(tags, id: \.0) { Tag(text: $0.0, hot: $0.1) } }
        }
        .padding(.vertical, 9).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}
