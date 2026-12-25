import SwiftUI

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double(rgb >> 16)/255, green: Double(rgb >> 8 & 255)/255, blue: Double(rgb & 255)/255)
    }
}
struct Palette {
    let dark: Bool
    var ink: Color { dark ? .white : .black }
    var label: Color { ink.opacity(dark ? 0.92 : 0.86) }
    var secondary: Color { ink.opacity(dark ? 0.78 : 0.75) }
    var tertiary: Color { ink.opacity(dark ? 0.66 : 0.62) }
    var ghost: Color { ink.opacity(dark ? 0.22 : 0.18) }
    var chip: Color { ink.opacity(dark ? 0.08 : 0.05) }
    var separator: Color { ink.opacity(dark ? 0.09 : 0.08) }
    func brand(_ brand: Brand, inner: Bool = false) -> Color {
        let colors: (UInt32, UInt32, UInt32, UInt32)
        switch brand {
        case .claude: colors = (0xE08663,0xF2B08F,0xD97757,0xB85A3A)
        case .codex: colors = (0x10B981,0x2DD4BF,0x0EA371,0x0F8F86)
        case .gemini,.antigravity: colors = (0x6C8CFF,0xA3B5FF,0x5B7CFA,0x3F5BD8)
        case .mixed: colors = (0xA78BFA,0xC9B8FF,0x8B5CF6,0x6D3FD6)
        }
        return Color(rgb: dark ? (inner ? colors.1 : colors.0) : (inner ? colors.3 : colors.2))
    }
    func alert(_ signal: Signal) -> Color? {
        switch signal {
        case .critical: return Color(rgb: dark ? 0xFF453A : 0xE5372C)
        case .warning: return Color(rgb: dark ? 0xFF9F0A : 0xEA8A00)
        default: return nil
        }
    }
}

struct Logo: View {
    let brand: Brand
    let color: Color
    let size: CGFloat
    var body: some View {
        Canvas { ctx, bounds in
            ctx.scaleBy(x: bounds.width/24, y: bounds.height/24)
            let shade = GraphicsContext.Shading.color(color)
            func disk(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r))
            }
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x,y: y) }
            var p = Path()
            var width = 1.8
            switch brand {
            case .claude:
                width = 2.1
                for i in 0..<12 {
                    let a = Double(i)*Double.pi/6 - Double.pi/2
                    let r = i.isMultiple(of: 2) ? 10.6 : 8
                    p.move(to: point(12+cos(a)*1.6,12+sin(a)*1.6))
                    p.addLine(to: point(12+cos(a)*r,12+sin(a)*r))
                }
                ctx.fill(disk(12,12,2.4), with: shade)
            case .codex:
                p.move(to: point(12,2.4))
                for v in [point(20.31,7.2),point(20.31,16.8),point(12,21.6),point(3.69,16.8),point(3.69,7.2)] { p.addLine(to: v) }
                p.closeSubpath()
                p.move(to: point(8.6,9.4)); p.addLine(to: point(11.2,12)); p.addLine(to: point(8.6,14.6))
                p.move(to: point(12.8,14.6)); p.addLine(to: point(15.6,14.6))
            case .gemini:
                p.move(to: point(12,3))
                p.addCurve(to: point(21,12), control1: point(12.6,8), control2: point(16,11.4))
                p.addCurve(to: point(12,21), control1: point(16,12.6), control2: point(12.6,16))
                p.addCurve(to: point(3,12), control1: point(11.4,16), control2: point(8,12.6))
                p.addCurve(to: point(12,3), control1: point(8,11.4), control2: point(11.4,8))
                p.closeSubpath(); ctx.fill(p, with: shade); return
            case .mixed:
                width = 2
                p.addPath(disk(9,12,5.2)); p.addPath(disk(15,12,5.2))
            case .antigravity:
                ctx.translateBy(x: 12, y: 12); ctx.rotate(by: .degrees(-20))
                func half(_ front: Bool) -> Path {
                    var path = Path()
                    path.addArc(center: .zero, radius: 1, startAngle: .degrees(180), endAngle: .degrees(front ? 0 : 360),
                                clockwise: front, transform: CGAffineTransform(scaleX: 10.4, y: 2))
                    return path
                }
                let front = half(true)
                ctx.drawLayer { layer in
                    layer.stroke(half(false), with: shade, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                    layer.fill(disk(0,0,5.4), with: shade)
                    layer.blendMode = .destinationOut
                    layer.stroke(front, with: .color(.black), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                }
                p = front
            }
            ctx.stroke(p, with: shade, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

enum RingStyle: Equatable {
    case dashed, neutral, measured
    static func resolve(_ state: Availability, _ window: Window?) -> RingStyle {
        if state == .loading || state == .signedOut { return .neutral }
        return window == nil ? .dashed : .measured
    }
}
struct QuotaArc: View {
    let window: Window?
    let state: Availability
    let width: CGFloat
    let color: Color
    let brand: Color
    let p: Palette
    let animated: Bool
    let delay: Double
    @State private var grown = false
    var body: some View {
        let circle = Circle().inset(by: width/2)
        let v = window?.remaining ?? 0
        let fraction = v >= 99.5 ? 1 : (v <= 0 ? 0 : max(2/360, v/100))
        ZStack {
            switch RingStyle.resolve(state, window) {
            case .dashed:
                circle.stroke(p.ink.opacity(p.dark ? 0.26 : 0.24), style: StrokeStyle(lineWidth: 1.25, lineCap: .round, dash: [2.5,3]))
            case .neutral:
                circle.stroke(p.ink.opacity(p.dark ? 0.10 : 0.08), lineWidth: width)
            case .measured:
                let alert = p.alert(.level(v))
                circle.stroke((alert ?? brand).opacity(p.dark ? 0.18 : 0.15), lineWidth: width)
                circle.trim(from: 0, to: animated && !grown ? 0 : fraction)
                    .stroke(alert ?? color, style: StrokeStyle(lineWidth: width, lineCap: v >= 99.5 ? .butt : .round))
                    .rotationEffect(.degrees(-90)).opacity(v > 0 ? 1 : 0)
                    .animation(animated ? .spring(response: 0.6, dampingFraction: 0.85).delay(delay) : nil, value: fraction)
                    .animation(animated ? .spring(response: 0.6, dampingFraction: 0.85).delay(delay) : nil, value: grown)
            }
        }.animation(animated ? .easeInOut(duration: 0.2) : nil, value: Signal.level(v))
            .onAppear { grown = true }
    }
}
struct QuotaRing: View {
    let pair: Pair
    let state: Availability
    let brand: Brand
    let sub: Bool
    let p: Palette
    let animated: Bool
    var body: some View {
        let size: CGFloat = sub ? 48 : 56
        let ow: CGFloat = sub ? 5 : 6
        ZStack {
            QuotaArc(window: pair.five, state: state, width: ow, color: p.brand(brand), brand: p.brand(brand), p: p, animated: animated, delay: 0)
            QuotaArc(window: pair.week, state: state, width: sub ? 3.5 : 4, color: p.brand(brand, inner: true),
                     brand: p.brand(brand), p: p, animated: animated, delay: 0.06).padding(ow + (sub ? 2.5 : 3))
            Logo(brand: brand, color: pair.minimum == nil ? p.ghost : p.brand(brand), size: sub ? 14 : 18)
        }.frame(width: size, height: size)
    }
}

struct MiniRing: View {
    let outer: Color
    let inner: Color
    var legend = false
    var body: some View {
        Canvas { ctx, size in
            ctx.scaleBy(x: size.width/12, y: size.height/12)
            ctx.stroke(Path(ellipseIn: CGRect(x: 1,y: 1,width: 10,height: 10)), with: .color(outer), lineWidth: legend ? 1.8 : 1.6)
            ctx.stroke(Path(ellipseIn: CGRect(x: 3.9,y: 3.9,width: 4.2,height: 4.2)), with: .color(inner), lineWidth: legend ? 1.3 : 1.4)
        }.frame(width: legend ? 12 : 11, height: legend ? 12 : 11).accessibilityHidden(true)
    }
}
