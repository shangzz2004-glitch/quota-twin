import SwiftUI
import AppKit
import Combine

private final class AlertDot: NSView {
    var signal: Signal = .normal { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        guard signal == .critical || signal == .warning else { return }
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua,.aqua]) == .darkAqua
        NSColor(Palette(dark: dark).alert(signal)!).setFill()
        NSBezierPath(ovalIn: CGRect(x: bounds.midX+3, y: bounds.midY-8.5, width: 5.5, height: 5.5)).fill()
    }
}

@MainActor final class StatusBar: NSObject, NSWindowDelegate {
    private let status = NSStatusBar.system.statusItem(withLength: 28)
    private let panel: QuotaPanel
    private let dot = AlertDot()
    private let monitor: Monitor
    private var observation: AnyCancellable?
    private var localMonitor: Any?
    private var outsideMonitor: Any?
    private var activationObserver: NSObjectProtocol?
    private var dismissing = false
    init(monitor: Monitor) {
        self.monitor = monitor
        panel = QuotaPanel(monitor: monitor)
        super.init()
        panel.delegate = self
        guard let button = status.button else { return }
        button.imagePosition = .imageOnly
        button.toolTip = "QuotaTwin · AI 额度"
        button.setAccessibilityLabel("QuotaTwin · AI 额度")
        button.target = self
        button.action = #selector(click)
        button.sendAction(on: [.leftMouseUp,.rightMouseUp])
        dot.frame = button.bounds
        dot.autoresizingMask = [.width,.height]
        button.addSubview(dot)
        observation = monitor.$readings.map { readings in
            Reading.menuSignal(Provider.allCases.map { readings[$0] ?? Reading() })
        }.removeDuplicates().sink { [weak self] signal in
            self?.status.button?.image = Self.image(signal)
            self?.dot.signal = signal
        }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: clicks.union(.keyDown)) { [weak self] event in
            guard let self, self.panel.isVisible, !self.dismissing else { return event }
            if event.type != .keyDown {
                if event.window !== self.panel && !self.pointerOnStatusButton { self.dismiss() }
                return event
            }
            guard self.panel.isKeyWindow else { return event }
            if event.keyCode == 53 { self.dismiss(); return nil }
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else { return event }
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "r": self.refresh(); return nil
            case "q": self.quit(); return nil
            default: return event
            }
        }
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            guard let self, !self.pointerOnStatusButton else { return }
            self.dismiss()
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.processIdentifier != ProcessInfo.processInfo.processIdentifier { MainActor.assumeIsolated { self?.dismiss() } }
        }
    }
    private var pointerOnStatusButton: Bool {
        guard let button = status.button, let window = button.window else { return false }
        return window.convertToScreen(button.convert(button.bounds, to: nil)).contains(NSEvent.mouseLocation)
    }
    func windowDidResignKey(_ notification: Notification) {
        if NSEvent.pressedMouseButtons != 0 && pointerOnStatusButton { return }
        dismiss()
    }
    private func dismiss() {
        guard panel.isVisible, !dismissing else { return }
        dismissing = true
        status.button?.highlight(false)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.10
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            guard let self, self.dismissing else { return }
            self.panel.orderOut(nil)
            self.dismissing = false
        }
    }
    deinit {
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
    }
    static func image(_ signal: Signal) -> NSImage {
        let result = NSImage(size: NSSize(width: 18,height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let center = CGPoint(x: 9,y: 9)
            for (i,r) in [7.25,3.75].enumerated() {
                ctx.setLineWidth(1.5)
                let offline = signal == .offline
                ctx.setStrokeColor(NSColor.black.withAlphaComponent(offline ? (i == 0 ? 0.55 : 0.35) : 0.32).cgColor)
                ctx.setLineDash(phase: 0, lengths: offline && i == 0 ? [2,2.2] : [])
                ctx.strokeEllipse(in: CGRect(x: 9-r,y: 9-r,width: 2*r,height: 2*r))
                if !offline {
                    ctx.setStrokeColor(NSColor.black.cgColor)
                    ctx.setLineCap(.round)
                    ctx.addArc(center: center, radius: r, startAngle: -.pi/2,
                               endAngle: -.pi/2 + 2 * .pi * (i == 0 ? 0.75 : 0.55), clockwise: false)
                    ctx.strokePath()
                }
            }
            if signal == .critical || signal == .warning {
                ctx.setBlendMode(.clear); ctx.fillEllipse(in: CGRect(x: 10.5,y: -1,width: 8.5,height: 8.5))
            }
            return true
        }
        result.isTemplate = true
        return result
    }
    @objc private func click() {
        guard let button = status.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            dismiss()
            let menu = NSMenu()
            let refreshItem = menu.addItem(withTitle: "立即刷新", action: #selector(refresh), keyEquivalent: "r")
            refreshItem.target = self
            let login = menu.addItem(withTitle: "开机自启", action: #selector(toggleLogin), keyEquivalent: "")
            login.target = self
            login.state = LoginItem().enabled ? .on : .off
            menu.addItem(.separator())
            menu.addItem(withTitle: "退出", action: #selector(quit), keyEquivalent: "q").target = self
            status.menu = menu
            button.performClick(nil)
            status.menu = nil
        } else if panel.isVisible && !dismissing { dismiss() }
        else {
            monitor.loginEnabled = LoginItem().enabled
            monitor.presentation += 1
            guard let window = button.window, let screen = window.screen else { return }
            let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
            dismissing = false
            panel.alphaValue = 1
            panel.present(at: QuotaPanel.origin(size: panel.frame.size, anchor: anchor, visible: screen.visibleFrame))
            button.highlight(true)
            monitor.refresh()
        }
    }
    @objc private func refresh() { monitor.refresh(manual: true) }
    @objc private func toggleLogin() { monitor.setLogin(!LoginItem().enabled) }
    @objc private func quit() { monitor.quit() }
}
