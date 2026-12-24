import SwiftUI

struct SettingsView: View {
    @Environment(Store.self) private var store
    @State private var password = ""
    @State private var trouble = ""
    @State private var busy = false
    private static let worker = URL(string: "https://dash.cloudflare.com/?to=/:account/workers/services/view/ipcheck/production/settings")!
    private static let keys: [(id: String, name: String, key: String, url: String)] = [
        ("abuseipdb", "AbuseIPDB", "ABUSEIPDB_KEY", "https://www.abuseipdb.com/register"), ("proxycheck", "ProxyCheck.io", "PROXYCHECK_KEY", "https://proxycheck.io/dashboard"),
        ("ipqs", "IPQualityScore", "IPQS_KEY", "https://www.ipqualityscore.com/create-account"), ("ip2proxy", "IP2Proxy 和 IP2Location", "IP2LOCATION_KEY", "https://www.ip2location.io/sign-up"),
        ("scamalytics", "Scamalytics", "SCAMALYTICS_KEY", "https://scamalytics.com/ip/api/signup?monthly_api_calls=5000"), ("ipapiis", "ipapi.is", "IPAPIIS_KEY", "https://ipapi.is/app/signup"),
        ("ipregistry", "ipregistry", "IPREGISTRY_KEY", "https://dashboard.ipregistry.co/signup"), ("urlhaus", "URLhaus", "ABUSECH_KEY", "https://auth.abuse.ch/"),
        ("maxmind", "MaxMind GeoLite2", "MAXMIND_KEY", "https://www.maxmind.com/en/geolite2/signup"), ("ipinfo", "IPinfo", "IPINFO_TOKEN", "https://ipinfo.io/signup"),
        ("radar", "Cloudflare Radar", "RADAR_TOKEN", "https://dash.cloudflare.com/profile/api-tokens"),
    ]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    account.sheetCard(22)
                    sources.sheetCard(22)
                    NavigationLink { Rules() } label: { HStack { Text("评分标准").fontWeight(.semibold); Spacer(); Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Tone.quiet) }.contentShape(Rectangle()) }.buttonStyle(.plain).sheetCard(22)
                    Text("连节点用的是 [mihomo](https://github.com/MetaCubeX/mihomo)，App 按 GPL-3.0 [开源](https://github.com/kael-7724/KeBiao-Widget/tree/ipcheck-app)").font(.footnote).foregroundStyle(Tone.quiet).multilineTextAlignment(.center).padding(.top, 6)
                }.padding(.horizontal, 12).padding(.bottom, 20)
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately).background(Tone.ground.ignoresSafeArea()).toolbarBackground(.hidden, for: .navigationBar)
            .refreshable { await store.wake() }
        }
    }
    @ViewBuilder private var account: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(store.me.login ? "已登录" : "登录").font(.title2.bold())
            if store.me.login {
                Text("订阅和节点会跟网站同步，次数少的来源也会用上。").foregroundStyle(Tone.quiet)
                Button("退出登录") { Task { await store.logout() } }.font(.system(size: 16, weight: .semibold)).foregroundStyle(Tone.ink).padding(.horizontal, 20).frame(height: 44).background(Tone.soft, in: Capsule()).buttonStyle(.plain)
            } else if store.me.password {
                SecureField("网站的访问密码", text: $password).modifier(Pill()).submitLabel(.go).onSubmit(login)
                SolidPill(title: busy ? "正在登录" : "登录", wide: true, action: login).disabled(busy || password.isEmpty).opacity(password.isEmpty ? 0.4 : 1)
                if !trouble.isEmpty { Text(trouble).font(.subheadline) }
            } else {
                Text("网站还没设访问密码。先到 Worker 设置里新建 SITE_PASSWORD，类型选 Secret，再回来下拉刷新。").foregroundStyle(Tone.quiet)
                Link(destination: Self.worker) { Text("打开 Worker 设置").font(.system(size: 17, weight: .semibold)).foregroundStyle(Tone.reverse).frame(maxWidth: .infinity).frame(height: 52) }.glass(Capsule(), solid: true)
            }
        }
    }
    private func login() {
        guard !password.isEmpty, !busy else { return }
        busy = true; trouble = ""
        Task { do { try await store.login(password); password = "" } catch { trouble = error.localizedDescription }; busy = false }
    }
    private var sources: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text("接入来源").font(.title2.bold()); Spacer(); Link(destination: Self.worker) { Image(systemName: "gearshape").font(.system(size: 17, weight: .medium)).foregroundStyle(Tone.ink).frame(width: 44, height: 44).background(Tone.soft, in: Circle()) }.accessibilityLabel("打开 Worker 设置") }
            Text("拿到 key 后，到 Worker 设置里新建同名变量。").font(.subheadline).foregroundStyle(Tone.quiet).padding(.bottom, 6)
            ForEach(Self.keys, id: \.id) { k in
                let on = store.me.keys?.contains(k.id) == true
                HStack(spacing: 12) {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(on ? Tone.reverse : .clear).frame(width: 24, height: 24).background(on ? Tone.ink : .clear, in: Circle()).overlay { if !on { Circle().strokeBorder(Tone.gone, lineWidth: 1.5) } }
                    VStack(alignment: .leading, spacing: 1) { Text(k.name).fontWeight(.semibold); Text(k.key).font(.system(size: 13, design: .monospaced)).foregroundStyle(Tone.quiet) }
                    Spacer(minLength: 0)
                    if !on {
                        RoundButton(icon: "doc.on.doc", label: "复制 \(k.key)", size: 40, plain: true) { UIPasteboard.general.string = k.key }
                        Link(destination: URL(string: k.url)!) { Image(systemName: "arrow.up.right").font(.system(size: 14, weight: .medium)).foregroundStyle(Tone.ink).frame(width: 40, height: 40).background(Tone.soft, in: Circle()) }.accessibilityLabel("去 \(k.name) 注册")
                    }
                }.padding(.vertical, 6)
            }
        }
    }
}

private struct Rules: View {
    private let cuts = [("匿名代理", "35", "Tor、代理按 1 计，只说「代理或 VPN」的按 0.9，VPN 按 0.8，隐私中继按 0.5"), ("滥用记录", "25", "AbuseIPDB 滥用分、IPQS 和 Scamalytics 欺诈分，以及其他来源的攻击和入侵记录"), ("黑名单", "20", "命中的名单越多，扣得越满"), ("网络类型", "10", "家庭宽带和移动网络不扣，企业和教育网扣 3，机房扣 10"), ("路由归属", "10", "广播 IP 扣 3；路由签名不符扣 3，没签名扣 1；各家国家判断不一致扣 2；多数观测点看不到扣 2")]
    private let caps = [("10", "Tor 出口，或正在运行的僵尸网络控制端"), ("20", "所在网段在 Spamhaus DROP 名单里"), ("35", "至少两家认定是代理"), ("40", "正在传播恶意软件；AbuseIPDB 滥用分达到 75；出现在 5 份以上公开黑名单；当过僵尸网络控制端"), ("50", "至少两家认定是代理、VPN 或中继；或命中 3 个以上黑名单来源"), ("70", "机房 IP"), ("74", "只有一家认定是代理、VPN 或中继"), ("85", "AbuseIPDB、IPQS、Scamalytics 都没有数据")]
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("满分 100，按五项扣分").font(.title3.bold())
                    ForEach(cuts, id: \.0) { c in HStack(alignment: .top, spacing: 14) { Text(c.1).font(fat(26)).frame(width: 40, alignment: .leading); VStack(alignment: .leading, spacing: 2) { Text(c.0).fontWeight(.semibold); Text(c.2).font(.system(size: 15)).foregroundStyle(Tone.quiet) } } }
                    Text("前两项一半看说得最重的那家，一半看各家平均，所以一家误报不会扣太多。登记国家和实际位置一致的算原生 IP，不一致的算广播 IP。").font(.system(size: 15)).foregroundStyle(Tone.quiet)
                }.sheetCard(22)
                VStack(alignment: .leading, spacing: 14) {
                    Text("有硬伤时，分数封顶").font(.title3.bold())
                    ForEach(caps, id: \.0) { c in HStack(alignment: .top, spacing: 14) { Text(c.0).font(fat(26)).frame(width: 40, alignment: .leading); Text(c.1).font(.system(size: 16)) } }
                }.sheetCard(22)
                Text("90 分起纯净，75 起良好，50 起一般，25 起较差，再低是高危。").font(.system(size: 15)).foregroundStyle(Tone.quiet).sheetCard(22)
            }.padding(.horizontal, 12).padding(.bottom, 20)
        }.scrollIndicators(.hidden).background(Tone.ground.ignoresSafeArea()).navigationTitle("评分标准").navigationBarTitleDisplayMode(.inline)
    }
}
