import Foundation

enum CLI {
    enum Mode: Equatable { case gui, text, json, version, help }
    static func mode(_ args: [String]) -> Mode {
        let flags = Set(args.dropFirst())
        if !flags.isDisjoint(with: ["--version", "-v"]) { return .version }
        if !flags.isDisjoint(with: ["--help", "-h"]) { return .help }
        if flags.contains("--json") { return .json }
        if flags.contains("--cli") || URL(fileURLWithPath: args.first ?? "").lastPathComponent == "quotatwin" { return .text }
        return .gui
    }
    static let help = """
    QuotaTwin 1.0.0 — 余环 / AI quota monitor
    用法 / Usage: quotatwin [--json | --version | --help]
      默认 / default  实时查询额度（北京时间）/ Live quota
      --json          结构化输出 / JSON output
      --version, -v   版本 / Version
      --help, -h      帮助 / Help
    """
    static func rows(_ readings: [Provider: Reading]) -> [(String, Reading, Pair)] {
        let a = readings[.antigravity] ?? Reading(state: .offline)
        let c = readings[.claude] ?? Reading(state: .offline)
        let x = readings[.codex] ?? Reading(state: .offline)
        return [("Claude", c, c.primary), ("Codex", x, x.primary),
                ("Antigravity Gemini", a, a.primary), ("Antigravity Claude·GPT", a, a.mixed)]
    }
    static func status(_ state: Availability) -> String {
        switch state {
        case .ready: return "已更新"
        case .gateway: return "自定义网关"
        case .signedOut: return "未登录"
        case .offline: return "暂不可用"
        case .loading: return "查询中"
        }
    }
    static func text(_ readings: [Provider: Reading], now: Date) -> String {
        func window(_ w: Window?) -> String {
            guard let w else { return "未提供" }
            return String(format: "%.0f%%", w.remaining) + " / " + (w.reset.map { Beijing.reset($0, now: now) } ?? "重置时间未提供")
        }
        return "QuotaTwin · 北京时间 \(Beijing.clock(now, seconds: true))\n平台 | 状态 | 5h 剩余 / 重置 | 周剩余 / 重置\n" + rows(readings).map {
            "\($0.0) | \(status($0.1.state)) | \(window($0.2.five)) | \(window($0.2.week))"
        }.joined(separator: "\n")
    }
    static func json(_ readings: [Provider: Reading], now: Date) throws -> String {
        func window(_ w: Window?) -> Any {
            guard let w else { return NSNull() }
            return ["remainingPercent": w.remaining, "resetAt": w.reset.map { ISO8601DateFormatter().string(from: $0) } as Any? ?? NSNull()] as [String: Any]
        }
        let payload: [String: Any] = ["version": "1.0.0", "timezone": "Asia/Shanghai", "checkedAt": ISO8601DateFormatter().string(from: now), "quotas": rows(readings).map {
            ["platform": $0.0, "state": $0.1.state.rawValue, "fiveHour": window($0.2.five), "week": window($0.2.week)] as [String: Any]
        }]
        return String(decoding: try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self)
    }
    static func run(_ mode: Mode) async {
        if mode == .version { print("QuotaTwin 1.0.0"); return }
        if mode == .help { print(help); return }
        let readings = await withTaskGroup(of: (Provider, Reading).self) { group in
            for id in Provider.allCases {
                group.addTask {
                    do { return (id, try await Collectors.fetch(id, manual: true)) }
                    catch ReadError.signedOut { return (id, Reading(state: .signedOut)) }
                    catch { return (id, Reading(state: .offline)) }
                }
            }
            var result: [Provider: Reading] = [:]
            for await (id, reading) in group { result[id] = reading }
            return result
        }
        do { print(try mode == .json ? json(readings, now: Date()) : text(readings, now: Date())) }
        catch { fputs("JSON formatting failed\n", stderr); exit(1) }
    }
}
