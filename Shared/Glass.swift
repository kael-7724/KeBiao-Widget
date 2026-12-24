import SwiftUI

/// iOS 26 用液态玻璃，旧系统回落到毛玻璃材质
extension View {
    @ViewBuilder
    func glassCard(cornerRadius: CGFloat = 20, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            let base: Glass = tint.map { Glass.regular.tint($0) } ?? Glass.regular
            self.glassEffect(interactive ? base.interactive() : base,
                             in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            self.background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                    if let tint {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(tint.opacity(0.55))
                    }
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(Color.primary.opacity(0.12), lineWidth: 0.8)
                }
            }
        }
    }

    @ViewBuilder
    func glassCapsule(tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            let base: Glass = tint.map { Glass.regular.tint($0) } ?? Glass.regular
            self.glassEffect(base.interactive(), in: Capsule())
        } else {
            self.background(.ultraThinMaterial, in: Capsule())
        }
    }

    func glassButtonStyle(prominent: Bool = false) -> some View { modifier(GlassButton(prominent: prominent)) }
}

/// 黑白按钮：深色模式白底黑字，浅色模式黑底白字
private struct GlassButton: ViewModifier {
    let prominent: Bool
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let th = Theme(scheme)
        if #available(iOS 26.0, macOS 26.0, *) {
            if prominent { content.buttonStyle(.glassProminent).tint(th.fg).foregroundStyle(th.inverse) }
            else { content.buttonStyle(.glass).tint(th.fg) }
        } else {
            if prominent { content.buttonStyle(.borderedProminent).tint(th.fg).foregroundStyle(th.inverse) }
            else { content.buttonStyle(.bordered).tint(th.fg) }
        }
    }
}

/// App 背景：黑 / 浅灰底 + 几团很淡的柔光，让玻璃有东西可以折射（黑白配色）
struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark = scheme == .dark
        let glow = dark ? Color.white : Color.black
        ZStack {
            dark ? Color.black : Color(white: 0.955)
            Circle().fill(glow.opacity(dark ? 0.10 : 0.05)).frame(width: 380).blur(radius: 120)
                .offset(x: -140, y: -260)
            Circle().fill(glow.opacity(dark ? 0.07 : 0.04)).frame(width: 340).blur(radius: 120)
                .offset(x: 160, y: 120)
            Circle().fill(glow.opacity(dark ? 0.06 : 0.03)).frame(width: 300).blur(radius: 120)
                .offset(x: -80, y: 520)
        }
        .ignoresSafeArea()
    }
}
