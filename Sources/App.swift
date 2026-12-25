import AppKit

@main @MainActor final class App: NSObject, NSApplicationDelegate {
    private var status: StatusBar?
    private var lock: InstanceLock?
    static func main() async {
        let mode = CLI.mode(CommandLine.arguments)
        if mode != .gui { await CLI.run(mode); return }
        let app = NSApplication.shared
        let delegate = App()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationWillTerminate(_ notification: Notification) {
        UsageProcesses.shared.terminateActiveProcesses()
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            try FileManager.default.createDirectory(at: Locations.runtime, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions:0o700])
        } catch { NSApp.terminate(nil); return }
        lock = InstanceLock(Locations.runtime.appendingPathComponent("instance.lock"))
        guard lock != nil else { NSApp.terminate(nil); return }
        let model = Monitor()
        status = StatusBar(monitor: model)
        model.refresh()
    }
}
