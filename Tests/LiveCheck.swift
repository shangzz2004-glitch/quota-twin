import Foundation

// Run explicitly for live acceptance. The unit tests and renderer are offline.
@main struct LiveCheck {
    static func main() async {
        var results = [Provider:Reading]()
        await withTaskGroup(of: (Provider, Reading?).self) { jobs in
            for id in Provider.allCases {
                jobs.addTask { (id, try? await Collectors.fetch(id, manual: false)) }
            }
            for await (id, value) in jobs {
                guard var reading = value else { print(id.rawValue, "未获取到额度"); continue }
                reading.checked = Date()
                results[id] = reading
                func percent(_ w: Window?) -> String { w.map { "\(Int($0.remaining.rounded()))%" } ?? "—" }
                print(id.rawValue, reading.state.rawValue, percent(reading.primary.five), percent(reading.primary.week))
                if id == .codex {
                    print(reading.plan ?? "套餐未知", reading.subscriptionEndsAt.map { Beijing.expiryDetail($0) } ?? "到期日期未知")
                }
                if id == .antigravity { print("Claude·GPT", percent(reading.mixed.five), percent(reading.mixed.week)) }
            }
        }
        guard results.count == 3, let data = try? JSONEncoder().encode(results) else { exit(1) }
        do { try data.write(to: URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/live-quotas.json"), options: .atomic) }
        catch { exit(1) }
    }
}
