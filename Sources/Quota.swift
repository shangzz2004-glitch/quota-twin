import Foundation

enum Provider: String, Codable, CaseIterable { case claude, codex, antigravity }
enum Brand: String, Codable { case claude, codex, antigravity, gemini, mixed }
enum Availability: String, Codable { case loading, ready, gateway, signedOut, offline }
enum Signal: Equatable {
    case normal, warning, critical, offline
    static func level(_ remaining: Double?) -> Signal {
        guard let value = remaining else { return .normal }
        return value <= 15 ? .critical : value <= 30 ? .warning : .normal
    }
}

struct Window: Codable, Equatable {
    var remaining: Double
    var reset: Date?
}
struct Pair: Codable, Equatable {
    var five: Window?
    var week: Window?
    var minimum: Double? { [five?.remaining, week?.remaining].compactMap { $0 }.min() }
}
struct Reading: Codable, Equatable {
    var state: Availability = .loading
    var primary = Pair()
    var mixed = Pair()
    var plan: String?
    var checked: Date?
    var subscriptionEndsAt: Date?
    var opacity: Double { state == .offline ? 0.55 : 1 }

    static func failed(previous: Reading?) -> Reading {
        var result = previous ?? Reading()
        result.state = .offline
        return result
    }
    static func menuSignal(_ readings: [Reading]) -> Signal {
        let values = readings.filter { $0.state == .ready }.flatMap { [$0.primary.minimum, $0.mixed.minimum] }.compactMap { $0 }
        if let v = values.min() { return .level(v) }
        if readings.contains(where: { $0.state == .loading }) { return .normal }
        return .offline
    }
}

enum Beijing {
    static let zone = TimeZone(identifier: "Asia/Shanghai")!
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }
    static func clock(_ date: Date, seconds: Bool = false) -> String {
        let t = calendar.dateComponents([.hour, .minute, .second], from: date)
        let hm = String(format: "%02d:%02d", t.hour!, t.minute!)
        return seconds ? hm + String(format: ":%02d", t.second!) : hm
    }
    static func expiryBadge(_ date: Date, now: Date = Date()) -> String {
        guard date >= now else { return "已到期" }
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let prefix = c.year == calendar.component(.year, from: now) ? "" : String(format: "%04d/", c.year!)
        return prefix + String(format: "%02d/%02d 到期", c.month!, c.day!)
    }
    static func expiryDetail(_ date: Date, now: Date = Date()) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let day = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day!
        let status = date < now ? "已到期" : "剩余 \(days) 天"
        return "会员到期：\(day) \(clock(date))（\(status)）"
    }
    static func reset(_ date: Date, now: Date = Date()) -> String {
        let c = calendar
        let days = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: date)).day!
        let prefix: String
        switch days {
        case 0: prefix = "今天"
        case 1: prefix = "明天"
        case 2...6: prefix = "周" + ["日","一","二","三","四","五","六"][c.component(.weekday, from: date)-1]
        default: prefix = "\(c.component(.month, from: date))/\(c.component(.day, from: date))"
        }
        return prefix + " " + clock(date)
    }
    static func countdown(_ date: Date, now: Date = Date()) -> String {
        let mins = max(0, Int(ceil(date.timeIntervalSince(now)/60)))
        return (mins >= 60 ? "\(mins/60) 小时 " : "") + "\(mins%60) 分后重置"
    }
}

enum ReadError: Error { case malformed, signedOut, unavailable }
enum Parser {
    typealias Object = [String: Any]
    static func object(_ data: Data) throws -> Object {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? Object else { throw ReadError.malformed }
        return obj
    }
    static func number(_ value: Any?) -> Double? {
        if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite { return n.doubleValue }
        if let s = value as? String, let n = Double(s), n.isFinite { return n }
        return nil
    }
    static func date(_ value: Any?) -> Date? {
        if let n = number(value), abs(n) < 253402300800 { return Date(timeIntervalSince1970: n) }
        guard let s = value as? String else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
    static func window(_ obj: Object?, used: String, reset: String) -> Window? {
        guard let obj, obj["disabled"] as? Bool != true, let v = number(obj[used]) else { return nil }
        return Window(remaining: min(100, max(0, 100-v)), reset: date(obj[reset]))
    }
    static func plan(_ value: Any?) -> String? {
        guard let s = value as? String else { return nil }
        if s.lowercased() == "prolite" { return "Pro Lite" }
        return ["free","go","plus","pro","team","max","enterprise","business","edu","ultra"].contains(s.lowercased()) ? s.capitalized : nil
    }
    static func codexSubscriptionEnd(_ data: Data, accountId: String?) -> Date? {
        guard let accounts = (try? object(data))?["accounts"] as? Object,
              let account = (accountId.flatMap { accounts[$0] } ?? accounts["default"]) as? Object,
              let entitlement = account["entitlement"] as? Object else { return nil }
        return date(entitlement["expires_at"]) ?? date(entitlement["active_until"])
    }
    static func codex(_ data: Data) throws -> Reading {
        let obj = try object(data)
        guard let limit = obj["rate_limit"] as? Object else { throw ReadError.malformed }
        var pair = Pair()
        for key in ["primary_window", "secondary_window"] {
            guard let w = limit[key] as? Object, let duration = number(w["limit_window_seconds"]),
                  let v = window(w, used: "used_percent", reset: "reset_at") else { continue }
            switch duration {
            case 14400...21600 where pair.five == nil: pair.five = v
            case 432000...691200 where pair.week == nil: pair.week = v
            default: break
            }
        }
        return Reading(state: .ready, primary: pair, plan: plan(obj["plan_type"]))
    }
    static func claude(_ data: Data, plan subscription: String?) throws -> Reading {
        let obj = try object(data)
        guard obj.keys.contains("five_hour") || obj.keys.contains("seven_day") else { throw ReadError.malformed }
        func read(_ key: String) -> Window? { window(obj[key] as? Object, used: "utilization", reset: "resets_at") }
        return Reading(state: .ready, primary: Pair(five: read("five_hour"), week: read("seven_day")), plan: plan(subscription))
    }
    // A native reset is a wall-clock timestamp with an explicit UTC offset.
    // Evaluate the sentinel year in the supplied offset, before converting to UTC.
    private static func nativeReset(_ text: String) throws -> Date? {
        if text.isEmpty { return nil }
        let pattern = #/([0-9]{4})-([0-9]{2})-([0-9]{2})[T ]([0-9]{2}):([0-9]{2}):([0-9]{2})(\.[0-9]+)?(Z|[+-][0-9]{2}(?::?[0-9]{2})?)/#
        guard let m = text.wholeMatch(of: pattern) else { throw ReadError.malformed }
        let year = Int(m.1)!
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = DateComponents(year: year, month: Int(m.2), day: Int(m.3), hour: Int(m.4), minute: Int(m.5), second: Int(m.6))
        guard year > 0, parts.isValidDate(in: calendar), let local = calendar.date(from: parts) else { throw ReadError.malformed }
        var offset = 0
        if m.8 != "Z" {
            let digits = m.8.dropFirst().filter { $0 != ":" }
            let hours = Int(digits.prefix(2))!, minutes = Int(digits.dropFirst(2)) ?? 0
            guard hours < 24, minutes < 60 else { throw ReadError.malformed }
            offset = (hours*3600 + minutes*60) * (m.8.first == "-" ? -1 : 1)
        }
        let fraction = m.7.flatMap { Double("0" + $0) } ?? 0
        return year <= 1970 ? nil : local.addingTimeInterval(fraction - Double(offset))
    }

    static func antigravity(_ data: Data) throws -> Reading {
        guard let text = String(data: data, encoding: .utf8) else { throw ReadError.malformed }
        var seen = [String:Set<String>]()
        var groups = [String:Pair]()
        for line in text.split(whereSeparator: \.isNewline) {
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 4 else { throw ReadError.malformed }
            let (group, kind, percent, reset) = (fields[0], fields[1], fields[2], fields[3])
            guard !group.trimmingCharacters(in: .whitespaces).isEmpty,
                  kind == "Five Hour Limit Remaining" || kind == "Weekly Limit Remaining",
                  seen[group, default: []].insert(kind).inserted else { throw ReadError.malformed }
            if percent == "disabled" {
                guard reset.isEmpty else { throw ReadError.malformed }
                continue
            }
            guard percent.last == "%",
                  percent.dropLast().wholeMatch(of: #/[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[Ee][+-]?[0-9]+)?/#) != nil,
                  let remaining = Double(percent.dropLast()), (0...100).contains(remaining) else { throw ReadError.malformed }
            let window = Window(remaining: remaining, reset: try nativeReset(reset))
            if kind == "Weekly Limit Remaining" { groups[group, default: Pair()].week = window }
            else { groups[group, default: Pair()].five = window }
        }
        guard seen["Gemini Models"] != nil || seen["Claude and GPT models"] != nil else { throw ReadError.malformed }
        return Reading(state: .ready, primary: groups["Gemini Models"] ?? Pair(), mixed: groups["Claude and GPT models"] ?? Pair())
    }
}
