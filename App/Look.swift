import SwiftUI

/// 只有黑、白和它们之间的灰，跟网站、手迹同一套
enum Tone {
    private static func pair(_ l: UIColor, _ d: UIColor) -> Color { Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? d : l }) }
    static let ground = pair(UIColor(white: 0.935, alpha: 1), .black)
    static let sheet = pair(.white, UIColor(white: 0.09, alpha: 1))
    static let soft = pair(UIColor(white: 0.953, alpha: 1), UIColor(white: 0.15, alpha: 1))
    static let ink = pair(UIColor(white: 0.045, alpha: 1), UIColor(white: 0.98, alpha: 1))
    static let reverse = pair(.white, UIColor(white: 0.045, alpha: 1))
    static let quiet = Color.secondary
    static let gone = pair(UIColor(white: 0, alpha: 0.12), UIColor(white: 1, alpha: 0.18))
    static let hairline = Color.primary.opacity(0.1)
}

extension View {
    /// iOS 26 起用系统液态玻璃，旧系统退回毛玻璃
    @ViewBuilder func glass<S: Shape>(_ shape: S, solid: Bool = false, interactive: Bool = true) -> some View {
        if #available(iOS 26.0, *) {
            let g: Glass = solid ? .regular.tint(Tone.ink) : .regular
            glassEffect(interactive ? g.interactive() : g, in: shape)
        } else if solid {
            background(Tone.ink, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape).overlay(shape.stroke(Color.white.opacity(0.25), lineWidth: 0.6)).shadow(color: .black.opacity(0.08), radius: 14, y: 6)
        }
    }
    func sheetCard(_ padding: CGFloat = 20) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
            // 阴影只给底板，不然字也会带影子
            .background { RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Tone.sheet).shadow(color: .black.opacity(0.05), radius: 14, y: 6) }
    }
}

/// Modak 的圆胖数字
func fat(_ size: CGFloat) -> Font { .custom("Modak", fixedSize: size) }

struct Mark: View {
    @Environment(\.colorScheme) private var scheme
    var size: CGFloat = 88
    var body: some View {
        Image("Mark").resizable().foregroundStyle(Tone.ink)
            .background(scheme == .dark ? Color(white: 0.11) : .white)
            .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
            .accessibilityLabel("IP 纯净度")
    }
}

struct RoundButton: View {
    let icon: String, label: String
    var size: CGFloat = 44, plain = false, spin = false
    let action: () -> Void
    var body: some View {
        let b = Button(action: action) {
            Image(systemName: icon).font(.system(size: size * 0.36, weight: .medium)).foregroundStyle(Tone.ink)
                .symbolEffect(.pulse, isActive: spin)
                .frame(width: size, height: size).contentShape(Circle())
        }.buttonStyle(.plain).accessibilityLabel(label)
        if plain { b.background(Tone.soft, in: Circle()) } else { b.glass(Circle()) }
    }
}

struct SolidPill: View {
    let title: String
    var icon: String? = nil, height: CGFloat = 52, wide = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) { if let icon { Image(systemName: icon) }; Text(title) }
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(Tone.reverse)
                .padding(.horizontal, 24).frame(height: height).frame(maxWidth: wide ? .infinity : nil).contentShape(Capsule())
        }.buttonStyle(.plain).glass(Capsule(), solid: true)
    }
}

struct Tag: View {
    let text: String
    var hot = false
    var body: some View {
        Text(text).font(.system(size: 12.5)).foregroundStyle(hot ? Tone.reverse : Tone.ink).lineLimit(1).fixedSize()
            .padding(.horizontal, 9).frame(height: 24).background(hot ? Tone.ink : Tone.soft, in: Capsule())
    }
}

/// 一行放不下就换行
struct Flow: Layout {
    var gap: CGFloat = 8, centered = false
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 320, r = rows(w, subviews)
        return CGSize(width: w, height: r.last.map { $0.y + $0.h } ?? 0)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for r in rows(b.width, subviews) { let pad = centered ? (b.width - (r.items.last.map { $0.1 + subviews[$0.0].sizeThatFits(.unspecified).width } ?? 0)) / 2 : 0; for (i, x) in r.items { subviews[i].place(at: CGPoint(x: b.minX + pad + x, y: b.minY + r.y), proposal: .unspecified) } }
    }
    private func rows(_ w: CGFloat, _ s: Subviews) -> [(y: CGFloat, h: CGFloat, items: [(Int, CGFloat)])] {
        var out: [(y: CGFloat, h: CGFloat, items: [(Int, CGFloat)])] = [], x: CGFloat = 0
        for i in s.indices {
            let z = s[i].sizeThatFits(.unspecified)
            if out.isEmpty || x + z.width > w { out.append((out.last.map { $0.y + $0.h + gap } ?? 0, z.height, [])); x = 0 }
            out[out.count - 1].items.append((i, x)); out[out.count - 1].h = max(out[out.count - 1].h, z.height); x += z.width + gap
        }
        return out
    }
}
