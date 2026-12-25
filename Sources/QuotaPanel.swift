import AppKit
import ObjectiveC
import SwiftUI

@MainActor enum PanelGlass {
    static let radius: CGFloat = 22

    private static func matches(_ encoding: UnsafeMutablePointer<CChar>?, _ expected: String) -> Bool {
        guard let encoding else { return false }
        defer { free(encoding) }
        return String(cString: encoding) == expected
    }

    private static func setter(on cls: AnyClass, _ selector: Selector, argument: String) -> IMP? {
        guard let method = class_getInstanceMethod(cls, selector),
              method_getNumberOfArguments(method) == 3,
              matches(method_copyReturnType(method), "v"),
              matches(method_copyArgumentType(method, 0), "@"),
              matches(method_copyArgumentType(method, 1), ":"),
              matches(method_copyArgumentType(method, 2), argument) else { return nil }
        return method_getImplementation(method)
    }

    static func background(content: NSView, nativeClass: NSView.Type? = NSClassFromString("NSGlassEffectView") as? NSView.Type) -> NSView {
        let bounds = content.frame
        if #available(macOS 26, *), let nativeClass {
            let glass = nativeClass.init(frame: bounds)
            let radiusSelector = NSSelectorFromString("setCornerRadius:")
            let contentSelector = NSSelectorFromString("setContentView:")
            let styleSelector = NSSelectorFromString("setStyle:")
            if let cls = object_getClass(glass),
               let radiusIMP = setter(on: cls, radiusSelector, argument: "d"),
               let contentIMP = setter(on: cls, contentSelector, argument: "@"),
               let styleIMP = setter(on: cls, styleSelector, argument: "q") {
                typealias SetRadius = @convention(c) (NSView, Selector, CGFloat) -> Void
                typealias SetContent = @convention(c) (NSView, Selector, NSView) -> Void
                typealias SetStyle = @convention(c) (NSView, Selector, Int) -> Void
                let setRadius = unsafeBitCast(radiusIMP, to: SetRadius.self)
                let setContent = unsafeBitCast(contentIMP, to: SetContent.self)
                let setStyle = unsafeBitCast(styleIMP, to: SetStyle.self)
                setStyle(glass, styleSelector, 0) // NSGlassEffectViewStyleRegular
                setRadius(glass, radiusSelector, radius)
                setContent(glass, contentSelector, content)
                glass.wantsLayer = true
                glass.layer?.cornerRadius = radius
                glass.layer?.cornerCurve = .continuous
                glass.layer?.masksToBounds = true
                return glass
            }
        }
        let fallback = NSVisualEffectView(frame: bounds)
        fallback.material = .popover
        fallback.blendingMode = .behindWindow
        fallback.state = .active
        fallback.wantsLayer = true
        fallback.layer?.cornerRadius = radius
        fallback.layer?.cornerCurve = .continuous
        fallback.layer?.masksToBounds = true
        content.autoresizingMask = [.width, .height]
        fallback.addSubview(content)
        return fallback
    }
}

@MainActor final class QuotaPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(monitor: Monitor, snapshotTime: Date? = nil, appearance: NSAppearance? = nil) {
        let host = NSHostingView(rootView: PopoverContent(monitor: monitor, snapshotTime: snapshotTime))
        host.appearance = appearance
        host.focusRingType = .none
        let bounds = NSRect(origin: .zero, size: host.fittingSize)
        host.frame = bounds
        super.init(contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        self.appearance = appearance
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        contentView = PanelGlass.background(content: host)
        setContentSize(bounds.size)
    }

    static func origin(size: NSSize, anchor: NSRect, visible: NSRect) -> NSPoint {
        let x = min(anchor.midX - size.width / 2, visible.maxX - size.width - 4)
        let top = min(anchor.minY, visible.maxY) - 4
        return NSPoint(x: max(visible.minX + 4, x).rounded(), y: max(visible.minY, top - size.height))
    }

    override func becomeKey() {
        super.becomeKey()
        makeFirstResponder(nil)
    }

    func present(at origin: NSPoint) {
        setFrameOrigin(origin)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(nil)
    }
}
