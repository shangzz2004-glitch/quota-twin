import SwiftUI
import AppKit

private func rim(_ dark: Bool, strong: Bool = false) -> LinearGradient {
    LinearGradient(colors: [
        .white.opacity(dark ? (strong ? 0.46 : 0.25) : (strong ? 0.96 : 0.80)),
        .white.opacity(dark ? 0.09 : 0.32),
        .white.opacity(dark ? 0.04 : 0.14)
    ], startPoint: .topLeading, endPoint: .bottomTrailing)
}

private struct GlassButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed && !reduced ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(reduced ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private struct CapsuleGlass: ViewModifier {
    let p: Palette
    var tint: Color?
    @State private var hover = false
    func body(content: Content) -> some View {
        content.background {
            Capsule().fill(.white.opacity(p.dark ? (hover ? 0.13 : 0.075) : (hover ? 0.56 : 0.40)))
                .overlay(Capsule().fill(tint?.opacity(0.14) ?? .clear))
                .overlay(Capsule().strokeBorder(rim(p.dark), lineWidth: 0.65))
        }.onHover { hover = $0 }
    }
}

private struct Card<Content: View>: View {
    let p: Palette
    @ViewBuilder var content: Content
    @State private var hover = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        content.padding(.vertical, 12).padding(.horizontal, 13)
            .background {
                shape.fill(.white.opacity(p.dark ? (hover ? 0.12 : 0.075) : (hover ? 0.56 : 0.43)))
                    .shadow(color: .black.opacity(p.dark ? 0 : 0.045), radius: 2, y: 1)
            }
            .overlay(shape.strokeBorder(rim(p.dark), lineWidth: 0.75).allowsHitTesting(false))
            .onHover { hover = $0 }
    }
}
private struct Skeleton: View {
    let p: Palette
    var width: CGFloat
    var height: CGFloat = 8
    @State private var bright = false
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body: some View {
        Capsule().fill(p.ink.opacity(p.dark ? 0.08 : 0.06)).frame(width: width, height: height)
            .opacity(bright || reduceMotion ? 1 : 0.5)
            .onAppear {
                if !reduceMotion { withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { bright = true } }
            }
    }
}

enum MetricText {
    static func detail(_ window: Window?, pair: Pair, weekly: Bool, state: Availability, brand: Brand, now: Date) -> String {
        if let window {
            if let date = window.reset { return Beijing.reset(date, now: now) }
            return window.remaining >= 99.5 ? "窗口未开始" : "未提供"
        }
        switch state {
        case .gateway: return weekly ? "" : "暂无订阅窗口额度"
        case .signedOut: return weekly ? "" : "登录后显示额度"
        case .offline where pair.minimum == nil: return weekly ? "" : "暂无数据"
        default:
            if pair.minimum == nil { return weekly ? "" : "未启用" }
            return [.gemini,.mixed].contains(brand) ? "已停用/未提供" : "未提供"
        }
    }
}
private struct Metric: View {
    let pair: Pair
    let weekly: Bool
    let state: Availability
    let brand: Brand
    let sub: Bool
    let p: Palette
    let now: Date
    var body: some View {
        let w = weekly ? pair.week : pair.five
        let warning = p.alert(.level(w?.remaining))
        let highlight = w == nil ? p.ghost : (warning ?? p.brand(brand, inner: weekly))
        HStack(spacing: 0) {
            MiniRing(outer: weekly ? p.ghost : highlight, inner: weekly ? highlight : p.ghost).padding(.trailing, 5)
            Text(weekly ? "周" : "5h").font(.system(size: 11, weight: .medium)).foregroundStyle(p.secondary).frame(width: 20, alignment: .leading)
            Group {
                if state == .loading { Skeleton(p: p, width: 30) }
                else if let w {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(String(Int(w.remaining.rounded()))).font(.system(size: sub ? 13 : 14, weight: .semibold))
                            .tracking(-0.2).foregroundStyle(warning ?? p.label)
                        Text("%").font(.system(size: 10, weight: .medium)).foregroundStyle(warning ?? p.secondary)
                    }
                } else { Text("—").font(.system(size: 13, weight: .medium)).foregroundStyle(p.tertiary) }
            }.frame(width: 40, alignment: .trailing)
            Spacer(minLength: 2)
            if state == .loading { Skeleton(p: p, width: 74) }
            else {
                HStack(spacing: 3) {
                    Text(MetricText.detail(w, pair: pair, weekly: weekly, state: state, brand: brand, now: now))
                        .foregroundStyle(w?.reset == nil ? p.tertiary : p.secondary)
                    if w?.reset != nil { Text("重置").foregroundStyle(p.tertiary) }
                }.font(.system(size: 11)).help(w?.reset.map { Beijing.countdown($0, now: now) } ?? "")
            }
        }.frame(height: sub ? 16 : 19)
    }
}
private struct Chip: View {
    let reading: Reading
    let pair: Pair
    let brand: Brand
    let p: Palette
    let now: Date
    var header = false
    var sub = false
    private var signal: Signal { header ? .normal : .level(pair.minimum) }
    private var title: String? {
        if sub && reading.state != .ready { return nil }
        switch reading.state {
        case .loading: return ""
        case .signedOut: return "去登录 ›"
        case .gateway: return "自定义网关"
        case .offline:
            guard let last = reading.checked else { return "离线" }
            return "离线 · \(max(0,Int(now.timeIntervalSince(last)/60))) 分钟前"
        case .ready:
            if !header && pair.minimum == nil { return "已停用" }
            if signal == .critical { return "即将耗尽" }
            if signal == .warning { return "额度偏低" }
            return nil
        }
    }
    private func login() {
        if brand == .antigravity {
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.t3tools.t3code") {
                NSWorkspace.shared.openApplication(at: app, configuration: .init())
            }
        } else {
            let url = brand == .claude ? "https://code.claude.com/docs/en/authentication" : "https://developers.openai.com/codex/auth/"
            NSWorkspace.shared.open(URL(string: url)!)
        }
    }
    var body: some View {
        if let title {
            let signin = reading.state == .signedOut
            let tint = signin ? p.brand(brand) : reading.state == .ready ? p.alert(signal) : nil
            let label = HStack(spacing: 3) {
                if reading.state == .offline { Image(systemName: "wifi.slash").font(.system(size: 9)) }
                if reading.state == .loading { Skeleton(p: p, width: 22, height: 6) }
                else { Text(title) }
            }.foregroundStyle(tint ?? p.secondary).font(.system(size: 10, weight: signin ? .semibold : .medium))
                .padding(.horizontal, 6).frame(height: 16).modifier(CapsuleGlass(p: p, tint: tint))
            if signin { Button(action: login) { label }.buttonStyle(GlassButtonStyle()).focusEffectDisabled() } else { label }
        }
    }
}
private struct ExpiryChip: View {
    let end: Date
    let now: Date
    let p: Palette
    var body: some View {
        let tint = end.timeIntervalSince(now) <= 7 * 86400 ? p.alert(.warning) : nil
        Text(Beijing.expiryBadge(end, now: now))
            .font(.system(size: 10, weight: .medium)).foregroundStyle(tint ?? p.secondary)
            .lineLimit(1).padding(.horizontal, 6).frame(height: 16)
            .modifier(CapsuleGlass(p: p, tint: tint)).fixedSize(horizontal: true, vertical: false)
            .help(Beijing.expiryDetail(end, now: now))
    }
}

private struct Unit: View {
    let title: String
    let reading: Reading
    let pair: Pair
    let brand: Brand
    let sub: Bool
    let p: Palette
    let now: Date
    let animated: Bool
    var body: some View {
        HStack(spacing: 12) {
            QuotaRing(pair: pair, state: reading.state, brand: brand, sub: sub, p: p, animated: animated)
                .opacity(reading.opacity)
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    Text(title).font(.system(size: sub ? 12 : 13, weight: sub ? .medium : .semibold))
                        .foregroundStyle(sub ? p.secondary : p.label)
                    Spacer(minLength: 2)
                    if !sub, let end = reading.subscriptionEndsAt, reading.state == .ready || reading.state == .offline {
                        ExpiryChip(end: end, now: now, p: p)
                    }
                    Chip(reading: reading, pair: pair, brand: brand, p: p, now: now, sub: sub)
                }.frame(height: sub ? 16 : 18)
                ForEach([false,true], id: \.self) { weekly in
                    Metric(pair: pair, weekly: weekly, state: reading.state, brand: brand, sub: sub, p: p, now: now).opacity(reading.opacity)
                }
            }
        }
    }
}
private struct IconButton: View {
    let symbol: String
    let hint: String
    let key: KeyEquivalent
    let p: Palette
    var rotating = false
    var disabled = false
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            TimelineView(.animation(paused: !rotating)) { time in
                Image(systemName: symbol).font(.system(size: 12,weight: .medium))
                    .rotationEffect(.degrees(rotating ? time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9)/0.9*360 : 0))
                    .foregroundStyle(disabled ? p.tertiary : hover ? p.label : p.secondary)
            }
            .frame(width: 26, height: 26)
            .background(Circle().fill(.white.opacity(p.dark ? (hover ? 0.15 : 0.07) : (hover ? 0.58 : 0.36))))
            .overlay(Circle().strokeBorder(rim(p.dark), lineWidth: 0.65))
            .contentShape(Circle())
        }.buttonStyle(GlassButtonStyle()).focusEffectDisabled().disabled(disabled).keyboardShortcut(key, modifiers: .command)
            .help(hint).accessibilityLabel(Text(hint)).onHover { hover = $0 }
    }
}

struct PopoverContent: View {
    @ObservedObject var monitor: Monitor
    var snapshotTime: Date?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var p: Palette { Palette(dark: scheme == .dark) }
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { clock in
            let now = snapshotTime ?? clock.date
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Text("QuotaTwin").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.label)
                    HStack(spacing: 4) {
                        MiniRing(outer: p.label, inner: p.secondary, legend: true)
                        (Text("外圈 ") + Text("5h").fontWeight(.medium).foregroundColor(p.label) + Text(" · 内圈 ") + Text("周").fontWeight(.medium).foregroundColor(p.label))
                            .font(.system(size: 11)).foregroundStyle(p.secondary)
                    }.padding(.leading, 5).padding(.trailing, 7).frame(height: 18).modifier(CapsuleGlass(p: p))
                    Spacer()
                    IconButton(symbol: "arrow.clockwise", hint: "刷新 ⌘R", key: "r", p: p, rotating: monitor.busy, disabled: monitor.cooling || monitor.busy) {
                        monitor.refresh(manual: true)
                    }
                }.padding(.leading, 16).padding(.trailing, 10).frame(height: 40)
                VStack(spacing: 8) {
                    ForEach([Provider.claude, .codex], id: \.self) { id in
                        let r = monitor.reading(id)
                        Card(p: p) {
                            Unit(title: id == .claude ? "Claude" : "Codex", reading: r, pair: r.primary, brand: id == .claude ? .claude : .codex,
                                 sub: false, p: p, now: now, animated: !reduced && snapshotTime == nil)
                        }
                    }
                    let r = monitor.reading(.antigravity)
                    Card(p: p) {
                        VStack(spacing: 0) {
                            HStack(spacing: 6) {
                                Logo(brand: .antigravity, color: p.brand(.antigravity), size: 16).opacity(r.opacity)
                                Text("Antigravity").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.label)
                                Spacer()
                                Chip(reading: r, pair: Pair(), brand: .antigravity, p: p, now: now, header: true)
                            }.frame(height: 18).padding(.bottom, 8)
                            Unit(title: "Gemini 模型组", reading: r, pair: r.primary, brand: .gemini, sub: true,
                                 p: p, now: now, animated: !reduced && snapshotTime == nil)
                            Rectangle().fill(p.separator).frame(height: 0.5).padding(.leading,60).padding(.vertical,8)
                            Unit(title: "Claude·GPT 模型组", reading: r, pair: r.mixed, brand: .mixed, sub: true,
                                 p: p, now: now, animated: !reduced && snapshotTime == nil)
                        }.frame(height: 139)
                    }
                }.id(monitor.presentation).padding(.horizontal,12).padding(.top,4).padding(.bottom,10)
                Rectangle().fill(LinearGradient(colors: [.clear, p.separator, p.separator, .clear], startPoint: .leading, endPoint: .trailing)).frame(height: 0.5)
                HStack(spacing: 8) {
                    if monitor.offline {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                            Text(monitor.lastOffline.map { "网络不可用 · 上次 " + Beijing.clock($0) } ?? "网络不可用")
                        }.foregroundStyle(p.alert(.warning)!)
                    } else {
                        Text(monitor.lastGood.map { "更新于 " + Beijing.clock($0, seconds: true) + " · 北京时间" } ?? "正在获取额度")
                            .foregroundStyle(p.tertiary)
                    }
                    Spacer(minLength: 0)
                    Text("开机自启").foregroundStyle(p.secondary)
                    Toggle("开机自启", isOn: Binding(get: { monitor.loginEnabled }, set: { monitor.setLogin($0) }))
                        .toggleStyle(.switch).controlSize(.mini).labelsHidden().focusEffectDisabled()
                    IconButton(symbol: "power", hint: "退出 ⌘Q", key: "q", p: p) { monitor.quit() }
                }.font(.system(size: 11)).padding(.leading,16).padding(.trailing,10).frame(height: 36)
            }
        }.frame(width: 336).fixedSize(horizontal: false, vertical: true).lineLimit(1).monospacedDigit()
            .background(RoundedRectangle(cornerRadius: PanelGlass.radius, style: .continuous)
                .fill(p.dark ? Color.black.opacity(0.13) : Color.white.opacity(0.09)))
            .overlay(RoundedRectangle(cornerRadius: PanelGlass.radius, style: .continuous)
                .strokeBorder(rim(p.dark, strong: true), lineWidth: 1).allowsHitTesting(false))
            .focusEffectDisabled()
    }
}
