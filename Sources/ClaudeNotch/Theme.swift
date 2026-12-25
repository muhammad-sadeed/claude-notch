import SwiftUI

enum Theme {
    static let hairline = Color(hex: 0x272A29)
    static let rowHover = Color(hex: 0x171918)
    static let track = Color(hex: 0x272A29)
    static let text = Color(hex: 0xECEEED)
    static let secondary = Color(hex: 0xADB5B2)
    // HeyClicky's #6B736F lightened: the original is under 4.5:1 on black.
    static let muted = Color(hex: 0x858D89)
    static let orange = Color(hex: 0xD77757)  // Clawd's own colour
    static let santa = Color(hex: 0xD42A2A)
    static let warning = Color(hex: 0xFFB224)
    static let danger = Color(hex: 0xE5484D)

    static let openSpring = Animation.spring(response: 0.42, dampingFraction: 0.8)
    static let closeSpring = Animation.spring(response: 0.45, dampingFraction: 1.0)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}

/// Notch: concave shoulders flowing out of the screen edge, rounded bottom corners.
/// A negative `top` rounds the top corners outward instead, so it can morph from a pill.
struct NotchShape: Shape {
    var top: CGFloat
    var bottom: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set { (top, bottom) = (newValue.first, newValue.second) }
    }

    func path(in r: CGRect) -> Path {
        let left = r.minX + max(top, 0), right = r.maxX - max(top, 0)
        let inset = max(-top, 0), drop = abs(top)
        // Cubic handle length that reads as a continuous corner.
        let k = bottom * 0.38
        var p = Path()
        p.move(to: CGPoint(x: r.minX + inset, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: left, y: r.minY + drop), control: CGPoint(x: left, y: r.minY))
        p.addLine(to: CGPoint(x: left, y: r.maxY - bottom))
        p.addCurve(
            to: CGPoint(x: left + bottom, y: r.maxY),
            control1: CGPoint(x: left, y: r.maxY - k), control2: CGPoint(x: left + k, y: r.maxY))
        p.addLine(to: CGPoint(x: right - bottom, y: r.maxY))
        p.addCurve(
            to: CGPoint(x: right, y: r.maxY - bottom),
            control1: CGPoint(x: right - k, y: r.maxY), control2: CGPoint(x: right, y: r.maxY - k))
        p.addLine(to: CGPoint(x: right, y: r.minY + drop))
        p.addQuadCurve(to: CGPoint(x: r.maxX - inset, y: r.minY), control: CGPoint(x: right, y: r.minY))
        p.closeSubpath()
        return p
    }
}
