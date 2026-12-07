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
            if prominent { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.glass) }
        } else {
            if prominent { self.buttonStyle(.borderedProminent) } else { self.buttonStyle(.bordered) }
        }
    }
}

/// App 背景：深色渐变 + 几团柔光，让玻璃有东西可以折射
struct AppBackground: View {
    var body: some View {
        ZStack {
            Color.black
            Circle().fill(Color(hex: "3460C8").opacity(0.45)).frame(width: 380).blur(radius: 120)
                .offset(x: -140, y: -260)
            Circle().fill(Color(hex: "3F9187").opacity(0.40)).frame(width: 340).blur(radius: 120)
                .offset(x: 160, y: 120)
            Circle().fill(Color(hex: "8A5BC8").opacity(0.30)).frame(width: 300).blur(radius: 120)
                .offset(x: -80, y: 520)
        }
        .ignoresSafeArea()
    }
}
