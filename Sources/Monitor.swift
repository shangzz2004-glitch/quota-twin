import SwiftUI
import Darwin

struct LoginItem {
    static let label = "local.ai.quotabar"
    var folder = Locations.home.appendingPathComponent("Library/LaunchAgents")
    var executable = (Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main.bundleURL : Locations.installed).appendingPathComponent("Contents/MacOS/AIQuotaBar")
    var url: URL { folder.appendingPathComponent(Self.label + ".plist") }
    private func hasRegularFile() throws -> Bool {
        var directory: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &directory), directory.boolValue {
            throw POSIXError(.EISDIR)
        }
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            if errno == ENOENT { return false }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        guard info.st_mode & S_IFMT == S_IFREG else { throw POSIXError(.EINVAL) }
        return true
    }
    var enabled: Bool { (try? hasRegularFile()) == true }
    func set(_ enable: Bool) throws {
        guard try hasRegularFile() != enable else { return }
        if enable {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let item: [String:Any] = ["Label":Self.label, "ProgramArguments":[executable.path], "RunAtLoad":true]
            try PropertyListSerialization.data(fromPropertyList: item, format: .xml, options: 0).write(to: url, options: .withoutOverwriting)
        } else if unlink(url.path) != 0 && errno != ENOENT {
            // unlink cannot recursively remove a directory even if the path changes.
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}

final class InstanceLock {
    private var descriptor: Int32
    init?(_ url: URL) {
        descriptor = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard descriptor >= 0, flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            if descriptor >= 0 { close(descriptor); descriptor = -1 }
            return nil
        }
    }
    deinit { if descriptor >= 0 { close(descriptor) } }
}

@MainActor final class Monitor: ObservableObject {
    @Published var readings: [Provider:Reading]
    @Published private(set) var busy = false
    @Published private(set) var cooling = false
    @Published var loginEnabled = LoginItem().enabled
    @Published var presentation = 0
    private var due: [Provider:Date] = [:]
    private var timer: Timer?
    private let persist: Bool
    typealias Fetch = (Provider, Bool) async throws -> Reading
    private let fetch: Fetch
    private let timeout: UInt64?
    private var pending = Set<Provider>()
    private var timedOut = Set<Provider>()
    private var deadlines: [Provider:Task<Void,Never>] = [:]
    init(readings: [Provider:Reading]? = nil, timeout: UInt64? = nil,
         fetch: @escaping Fetch = Collectors.fetch) {
        self.fetch = fetch
        self.timeout = timeout
        persist = readings == nil
        self.readings = readings ?? Self.saved().mapValues {
            if $0.state == .ready, Date().timeIntervalSince($0.checked ?? .distantPast) > 300 { return .failed(previous: $0) }
            return $0
        }
    }
    static func saved() -> [Provider:Reading] {
        guard let data = try? Data(contentsOf: Locations.cache),
              let values = try? JSONDecoder().decode([Provider:Reading].self, from: data) else { return [:] }
        return values
    }
    func reading(_ provider: Provider) -> Reading { readings[provider] ?? Reading() }
    var signal: Signal { Reading.menuSignal(Provider.allCases.map(reading)) }
    var offline: Bool { readings.values.contains { $0.state == .offline } }
    var lastGood: Date? { readings.values.compactMap(\.checked).max() }
    var lastOffline: Date? { readings.values.filter { $0.state == .offline }.compactMap(\.checked).min() }
    func quit() {
        UsageProcesses.shared.terminateActiveProcesses()
        NSApp.terminate(nil)
    }
    func setLogin(_ value: Bool) {
        do { try LoginItem().set(value); loginEnabled = LoginItem().enabled }
        catch {
            let alert = NSAlert()
            alert.messageText = "无法更改开机自启"
            alert.informativeText = "请检查当前用户 LaunchAgents 文件夹的写入权限。"
            alert.runModal()
        }
    }
    func refresh(manual: Bool = false, providers: [Provider] = Provider.allCases) {
        guard !cooling else { return }
        let available = providers.filter { !pending.contains($0) }
        guard !available.isEmpty else { return }
        cooling = true
        Task {
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            cooling = false
        }
        for id in available {
            due[id] = nil
            pending.insert(id)
            deadlines[id] = Task {
                let deadline = timeout ?? (id == .antigravity ? 32_000_000_000 : 12_000_000_000)
                do { try await Task.sleep(nanoseconds: deadline) } catch { return }
                timedOut.insert(id)
                record(id, result: nil)
                busy = !pending.subtracting(timedOut).isEmpty
            }
            Task {
                let result: Reading?
                do { result = try await fetch(id, manual) }
                catch ReadError.signedOut { result = Reading(state: .signedOut) }
                catch { result = nil }
                deadlines.removeValue(forKey: id)?.cancel()
                pending.remove(id)
                timedOut.remove(id)
                record(id, result: result)
                due[id] = Date().addingTimeInterval(result == nil ? 60 : 300)
                busy = !pending.subtracting(timedOut).isEmpty
                schedule()
            }
        }
        busy = true
        schedule()
    }
    private func record(_ id: Provider, result: Reading?) {
        if var result {
            result.checked = Date()
            readings[id] = result
        } else { readings[id] = .failed(previous: readings[id]) }
        if persist, let data = try? JSONEncoder().encode(readings) {
            try? data.write(to: Locations.cache, options: .atomic)
        }
    }
    private func schedule() {
        timer?.invalidate()
        guard let next = due.values.min() else { return }
        timer = Timer.scheduledTimer(withTimeInterval: max(1, next.timeIntervalSinceNow), repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let providers = self.due.filter { $0.value <= Date() }.map(\.key)
                if !providers.isEmpty { self.refresh(providers: providers) }
                if !self.busy { self.schedule() }
            }
        }
    }
}
