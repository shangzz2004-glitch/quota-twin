import AppKit
import SwiftUI
import ScreenCaptureKit

private struct Wallpaper: View {
    let dark: Bool
    var body: some View {
        let colors = dark ? [0x234A68, 0x355F70, 0x565181, 0x934E62] : [0x96DDE0, 0xA4BEEA, 0xCAB2DF, 0xF1BEAB]
        LinearGradient(colors: colors.map { Color(rgb: UInt32($0)) }, startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(RadialGradient(colors: [Color(rgb: dark ? 0x5EAAAE : 0xDEFAEE).opacity(0.85), .clear],
                                    center: UnitPoint(x: 0.1, y: 0.56), startRadius: 4, endRadius: 220))
            .overlay(RadialGradient(colors: [Color(rgb: dark ? 0x9F739D : 0xFCE3DD).opacity(0.8), .clear],
                                    center: UnitPoint(x: 0.88, y: 0.69), startRadius: 4, endRadius: 160))
    }
}

@main struct Render {
    enum Failure: Error { case incompleteReadings, layout, missingWindow, bitmap, focus }
    @MainActor static func main() async {
        do { try await render() }
        catch { FileHandle.standardError.write(Data("渲染失败 \(error)\n".utf8)); exit(1) }
    }
    @MainActor private static func render() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        // Public previews always use fictional data, never local credentials or cache.
        let now = Date(timeIntervalSince1970: 1893456000)
        func pair(_ five: Double, _ week: Double) -> Pair {
            Pair(five: Window(remaining: five, reset: five == 100 ? nil : now.addingTimeInterval(7200)),
                 week: Window(remaining: week, reset: now.addingTimeInterval(259200)))
        }
        let readings: [Provider:Reading] = [
            .claude: Reading(state: .ready, primary: pair(76, 84), plan: "Max", checked: now),
            .codex: Reading(state: .ready, primary: pair(62, 78), plan: "Plus", checked: now),
            .antigravity: Reading(state: .ready, primary: pair(88, 95), mixed: pair(100, 72), checked: now)
        ]
        guard Provider.allCases.allSatisfy({ readings[$0]?.checked != nil }), let screen = NSScreen.main else { throw Failure.incompleteReadings }
        let model = Monitor(readings: readings)
        for dark in [true,false] {
            let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
            let panel = QuotaPanel(monitor: model, snapshotTime: readings.values.compactMap(\.checked).max(), appearance: appearance)
            let size = panel.frame.size
            guard abs(size.width-336) < 0.1, abs(size.height-429.5) <= 1 else { throw Failure.layout }
            let canvas = NSSize(width: size.width + 80, height: ceil(size.height) + 80)
            let wallpaper = NSWindow(contentRect: NSRect(origin: .zero, size: canvas), styleMask: .borderless, backing: .buffered, defer: false)
            wallpaper.isReleasedWhenClosed = false
            wallpaper.hasShadow = false
            wallpaper.contentView = NSHostingView(rootView: Wallpaper(dark: dark))
            wallpaper.setContentSize(canvas)
            wallpaper.setFrameOrigin(NSPoint(x: floor(screen.visibleFrame.midX - canvas.width/2),
                                             y: floor(screen.visibleFrame.midY - canvas.height/2)))
            wallpaper.level = .statusBar
            wallpaper.orderFrontRegardless()
            defer { panel.orderOut(nil); wallpaper.orderOut(nil) }
            panel.present(at: NSPoint(x: wallpaper.frame.minX + 40, y: wallpaper.frame.minY + 40))
            try await Task.sleep(nanoseconds: 650_000_000)
            guard panel.isKeyWindow, panel.firstResponder === panel else { throw Failure.focus }
            guard #available(macOS 14.4, *) else { throw Failure.missingWindow }
            let own = try await SCShareableContent.currentProcess
            let windows = own.windows.filter { [panel.windowNumber, wallpaper.windowNumber].contains(Int($0.windowID)) }
            let screenID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            guard windows.count == 2, let display = own.displays.first(where: { $0.displayID == screenID?.uint32Value }) else {
                throw Failure.missingWindow
            }
            let filter = SCContentFilter(display: display, including: windows)
            let config = SCStreamConfiguration()
            config.showsCursor = false
            config.ignoreShadowsDisplay = false
            config.sourceRect = CGRect(x: wallpaper.frame.minX-screen.frame.minX, y: screen.frame.maxY-wallpaper.frame.maxY,
                                       width: canvas.width, height: canvas.height)
            config.width = Int(canvas.width)
            config.height = Int(canvas.height)
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw Failure.bitmap }
            let name = dark ? "dark" : "light"
            try png.write(to: URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/subscription_" + name + ".png"), options: .atomic)
            print("\(name) \(image.width) × \(image.height) px, \(size.width) × \(size.height) pt, key window, focus cleared, \(type(of: panel.contentView!))")
        }
    }
}
