import SwiftUI

@main
struct IPCheckApp: App {
    @State private var store = Store()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RootView().environment(store).tint(Tone.ink).preferredColorScheme(Launch.value("-dark") == nil ? nil : .dark)
                .onChange(of: phase, initial: true) { _, p in if p == .active { Task { await store.wake() } } }
        }
    }
}

struct RootView: View {
    @Environment(Store.self) private var store
    @State private var tab = Launch.value("-tab") ?? "look"
    var body: some View {
        TabView(selection: $tab) {
            LookupView().tabItem { Label("查询", systemImage: "magnifyingglass") }.tag("look")
            NodesView().tabItem { Label("节点", systemImage: "point.3.connected.trianglepath.dotted") }.tag("nodes")
            SettingsView().tabItem { Label("设置", systemImage: "slider.horizontal.3") }.tag("set")
        }
    }
}

/// 自动测试用的启动参数，正式版里不起作用
enum Launch {
    static func value(_ key: String) -> String? {
        #if DEBUG
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: key), i + 1 < a.count { return a[i + 1] }
        #endif
        return nil
    }
}
