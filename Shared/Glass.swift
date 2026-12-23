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
                        .stroke(Color.white.opacity(0.15), lineWidth: 0.8)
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

    @ViewBuilder
    func glassButtonStyle(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent { self.buttonStyle(.glassProminent).tint(.white).foregroundStyle(.black) }
            else { self.buttonStyle(.glass).tint(.white) }
        } else {
            if prominent { self.buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black) }
            else { self.buttonStyle(.bordered).tint(.white) }
        }
    }
}

/// App 背景：纯黑底 + 几团很淡的白色柔光，让玻璃有东西可以折射（黑白配色）
struct AppBackground: View {
    var body: some View {
        ZStack {
            Color.black
            Circle().fill(Color.white.opacity(0.10)).frame(width: 380).blur(radius: 120)
                .offset(x: -140, y: -260)
            Circle().fill(Color.white.opacity(0.07)).frame(width: 340).blur(radius: 120)
                .offset(x: 160, y: 120)
            Circle().fill(Color.white.opacity(0.06)).frame(width: 300).blur(radius: 120)
                .offset(x: -80, y: 520)
        }
        .ignoresSafeArea()
    }
}
