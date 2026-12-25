import Foundation
import Darwin

final class UsageProcesses {
    static let shared = UsageProcesses()
    private let lock = NSLock()
    private var active = [ObjectIdentifier:Process]()
    private var stopping = false

    func start(_ process: Process) throws {
        lock.lock()
        defer { lock.unlock() }
        guard !stopping else { throw ReadError.unavailable }
        let id = ObjectIdentifier(process)
        active[id] = process
        process.terminationHandler = { [weak self] _ in
            self?.remove(id)
        }
        do { try process.run() }
        catch {
            active[id] = nil
            throw error
        }
    }

    private func remove(_ id: ObjectIdentifier) {
        lock.lock()
        defer { lock.unlock() }
        active[id] = nil
    }

    func terminateActiveProcesses() {
        lock.lock()
        stopping = true
        let children = Array(active.values)
        lock.unlock()

        for child in children where child.isRunning { child.terminate() }
        let deadline = ProcessInfo.processInfo.systemUptime + 0.25
        while children.contains(where: { $0.isRunning }) && ProcessInfo.processInfo.systemUptime < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
        for child in children {
            if child.isRunning { kill(child.processIdentifier, SIGKILL) }
            child.waitUntilExit()
        }
    }
}

enum NativeUsage {
    static func releaseID(_ index: Data) throws -> String {
        let object = try Parser.object(index)
        guard let id = object["releaseId"] as? String, !id.isEmpty,
              id.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw ReadError.malformed
        }
        return id
    }

    static func profile(in folder: URL) throws -> URL {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
        let entries = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        let candidates = try entries.compactMap { url -> (url: URL, date: Date)? in
            let values = try url.resourceValues(forKeys: keys)
            guard values.isDirectory == true, values.isSymbolicLink != true else { return nil }
            return (url, values.contentModificationDate ?? .distantPast)
        }
        guard let selected = candidates.sorted(by: {
            $0.date == $1.date ? $0.url.lastPathComponent < $1.url.lastPathComponent : $0.date > $1.date
        }).first else { throw ReadError.unavailable }
        return selected.url
    }

    static func environment(_ original: [String:String], profile: URL) -> [String:String] {
        let allowed = ["HOME", "USER", "LOGNAME", "PATH", "TMPDIR", "LANG", "LC_ALL", "__CF_USER_TEXT_ENCODING",
                       "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "NO_PROXY",
                       "http_proxy", "https_proxy", "all_proxy", "no_proxy"]
        var env = [String:String]()
        for key in allowed { env[key] = original[key] }
        env["ANTIGRAVITY_GEMINI_DIR"] = profile.path
        env["ANTIGRAVITY_APP_DATA_DIR"] = "antigravity-acp"
        env["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
        return env
    }

    static func result(status: Int32, stdout: Data, stderr: Data) throws -> Reading {
        guard status == 0 else {
            for stream in [stdout, stderr] where String(decoding: stream, as: UTF8.self).localizedCaseInsensitiveContains("authenticat") {
                throw ReadError.signedOut
            }
            throw ReadError.unavailable
        }
        return try Parser.antigravity(stdout)
    }

    static func fetch() async throws -> Reading {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(with: Result { try query() })
            }
        }
    }

    private static func query() throws -> Reading {
        #if arch(arm64)
        let platform = "darwin-arm64"
        #elseif arch(x86_64)
        let platform = "darwin-x86_64"
        #else
        #error("Unsupported Antigravity CLI architecture")
        #endif
        let root = Locations.home.appendingPathComponent(".t3").resolvingSymlinksInPath()
        let tools = root.appendingPathComponent("tools/antigravity-acp").appendingPathComponent(platform)
        func insideRoot(_ url: URL) throws -> URL {
            let resolved = url.resolvingSymlinksInPath()
            guard resolved.path.hasPrefix(root.path + "/") else { throw ReadError.unavailable }
            return resolved
        }
        let index = try insideRoot(tools.appendingPathComponent("active.json"))
        let release = try releaseID(Data(contentsOf: index))
        let executable = try insideRoot(tools.appendingPathComponent("versions/\(release)/antigravity"))
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { throw ReadError.unavailable }
        let account = try profile(in: insideRoot(root.appendingPathComponent("userdata/providers/antigravity")))

        // Constrain the vendor CLI too. Updates to T3 or reads of Documents
        // remain denied even if a later release changes its startup behavior.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sandbox-exec")
        let policy = #"(version 1)(allow default)(deny file-write* (subpath (param "T3")))(deny file-read* file-write* (subpath (param "DOCS")))"#
        process.arguments = ["-D", "T3=" + root.path, "-D", "DOCS=" + Locations.home.appendingPathComponent("Documents").path,
                             "-p", policy, executable.path, "--print", "/usage"]
        process.environment = environment(ProcessInfo.processInfo.environment, profile: account)
        process.currentDirectoryURL = URL(fileURLWithPath: "/tmp", isDirectory: true)
        process.standardInput = FileHandle.nullDevice
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try UsageProcesses.shared.start(process)
        defer {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
        }

        // Drain both pipes without waiting for EOF on one while the other fills.
        var fds = [output, errors].map { pollfd(fd: $0.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0) }
        var streams = [Data(), Data()]
        var buffer = [UInt8](repeating: 0, count: 8192)
        let deadline = ProcessInfo.processInfo.systemUptime + 30
        while fds.contains(where: { $0.fd >= 0 }) || process.isRunning {
            guard ProcessInfo.processInfo.systemUptime < deadline else { throw ReadError.unavailable }
            let ready = poll(&fds, 2, 100)
            if ready < 0 {
                if errno == EINTR { continue }
                throw ReadError.unavailable
            }
            for i in fds.indices where fds[i].revents != 0 {
                let n = read(fds[i].fd, &buffer, buffer.count)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw ReadError.unavailable
                }
                if n == 0 { fds[i].fd = -1; continue }
                guard streams[i].count + n <= 262_144 else { throw ReadError.malformed }
                streams[i].append(contentsOf: buffer.prefix(n))
            }
        }
        return try result(status: process.terminationStatus, stdout: streams[0], stderr: streams[1])
    }
}
