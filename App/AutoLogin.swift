import SwiftUI
import Security

/// 教务账号：存在手机自己的钥匙串里，按网站分开。不进备份、不同步 iCloud、不发给任何服务器
struct SavedLogin: Codable, Equatable {
    var user: String
    var password: String
    /// 上次自动登录失败了：先停用，避免反复试错把账号锁住
    var paused: Bool? = nil
    /// 登录页的完整网址，后台登录用
    var page: String? = nil
}

enum LoginVault {
    private static let service = "com.kael.kebiao.jwlogin"
    private static func query(_ host: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: host]
    }

    static func load(_ host: String) -> SavedLogin? {
        var q = query(host)
        q[kSecReturnData as String] = true
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return try? JSONDecoder().decode(SavedLogin.self, from: d)
    }

    /// 返回是否存成功（个别签名方式不给用钥匙串，这时不会退回明文保存）
    @discardableResult
    static func save(_ v: SavedLogin, _ host: String) -> Bool {
        guard let d = try? JSONEncoder().encode(v) else { return false }
        let s = SecItemUpdate(query(host) as CFDictionary, [kSecValueData as String: d] as CFDictionary)
        if s == errSecSuccess { return true }
        guard s == errSecItemNotFound else { return false }
        var q = query(host)
        q[kSecValueData as String] = d
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly // 锁屏时后台检查也要能读
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ host: String) { SecItemDelete(query(host) as CFDictionary) }

    static func hosts() -> [String] {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitAll]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let list = out as? [[String: Any]] else { return [] }
        return list.compactMap { $0[kSecAttrAccount as String] as? String }.sorted()
    }
}

/// 决定要不要自动登录。每次打开教务页面，每个网站最多只试一次
struct LoginGate {
    enum Step: Equatable { case none, offer, fill, failed, paused }
    private(set) var tried: Set<String> = []

    /// form = 现在是登录页
    mutating func next(host: String, form: Bool, saved: SavedLogin?) -> Step {
        guard form else { return .none }
        guard let saved else { return .offer }
        if tried.contains(host) { return .failed }
        if saved.paused == true { return .paused }
        tried.insert(host)
        return .fill
    }
    /// 用户刚改过账号密码：允许再试一次
    mutating func reset(_ host: String) { tried.remove(host) }
}

/// 填学号和密码
struct AutoLoginForm: View {
    @Environment(\.dismiss) private var dismiss
    let host: String
    var page: String? = nil
    var onSave: () -> Void = {}
    @AppStorage("jwAutoSync") private var autoSync = true
    @State private var user = ""
    @State private var password = ""
    @State private var existing: SavedLogin?
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("学号", text: $user)
                        .textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField(existing == nil ? "密码" : "新密码", text: $password).textContentType(.password)
                } header: { Text(host) } footer: {
                    Text("只存在这台手机的钥匙串里，只会提交给 https://\(host)。不会进课表备份，也不会发给 AI 收件箱。每半天检查教务更新时，登录过期了也用它登录。")
                }
                Section {
                    Toggle("登录后自动开始同步", isOn: $autoSync).tint(.switchOn)
                } footer: {
                    Text("同步的内容仍然要你确认才写入。密码错了只试一次就停，免得账号被锁。")
                }
                if existing != nil {
                    Section { Button("删除保存的账号", role: .destructive) { LoginVault.delete(host); dismiss(); onSave() } }
                }
            }
            .navigationTitle("自动登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let u = user.trimmingCharacters(in: .whitespaces)
                        if LoginVault.save(SavedLogin(user: u, password: password, page: page ?? existing?.page), host) { dismiss(); onSave() } else { failed = true }
                    }
                    .bold().disabled(user.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty)
                }
            }
            .alert("没能保存", isPresented: $failed) { Button("好") {} } message: {
                Text("现在的签名方式不能使用系统钥匙串，所以没有保存。App 不会改用不安全的方式存密码。")
            }
            .onAppear { existing = LoginVault.load(host); user = existing?.user ?? "" }
        }
    }
}

/// 设置里：看存了哪些网站的账号，修改或删除
struct SavedLoginsView: View {
    @State private var hosts = LoginVault.hosts()
    @State private var editing: HostBox?
    struct HostBox: Identifiable { let id: String }

    var body: some View {
        Form {
            Section {
                ForEach(hosts, id: \.self) { h in
                    Button { editing = HostBox(id: h) } label: {
                        LabeledContent(h, value: LoginVault.load(h).map { $0.paused == true ? "已停用" : $0.user } ?? "")
                    }
                }
                .onDelete { i in i.map { hosts[$0] }.forEach(LoginVault.delete); hosts = LoginVault.hosts() }
                if hosts.isEmpty { Text("还没有保存账号").foregroundStyle(.secondary) }
            } footer: {
                Text("打开教务系统的登录页，点底部的「以后自动登录」来添加。账号只存在这台手机的钥匙串里。")
            }
        }
        .navigationTitle("教务自动登录")
        .sheet(item: $editing) { AutoLoginForm(host: $0.id, onSave: { hosts = LoginVault.hosts() }) }
    }
}
