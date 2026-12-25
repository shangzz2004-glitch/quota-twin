import Foundation
import AppKit

private final class WrongRadiusGlass: NSView {
    @objc var cornerRadius: NSString = ""
    @objc var contentView: NSView?
    @objc var style: Int = 0
}

private final class WrongContentGlass: NSView {
    @objc var cornerRadius: CGFloat = 0
    @objc var contentView: CGFloat = 0
    @objc var style: Int = 0
}

private final class WrongStyleGlass: NSView {
    @objc var cornerRadius: CGFloat = 0
    @objc var contentView: NSView?
    @objc var style: Int32 = 0
}

@main struct Tests {
    @MainActor static func main() async throws {
        var passed = 0
        func check(_ label: String, _ condition: @autoclosure () throws -> Bool) throws {
            guard try condition() else {
                FileHandle.standardError.write(Data(("FAIL " + label + "\n").utf8))
                exit(1)
            }
            passed += 1
            print("PASS", label)
        }
        func data(_ json: String) -> Data { Data(json.utf8) }
        let now = Parser.date("2026-12-12T16:10:00Z")!
        let gemini = "Gemini Models", mixed = "Claude and GPT models"
        let five = "Five Hour Limit Remaining", week = "Weekly Limit Remaining"
        let reset = "2026-12-13T01:05:00.125+08:00"
        func row(_ group: String, _ kind: String, _ percent: String, _ date: String) -> String {
            [group, kind, percent, date].joined(separator: "\t")
        }
        func parse(_ rows: [String]) throws -> Reading {
            try Parser.antigravity(data(rows.joined(separator: "\r\n") + "\r\n"))
        }
        let g5 = row(gemini, five, "90%", reset), gw = row(gemini, week, "100%", reset)
        let m5 = row(mixed, five, "12.5%", reset), mw = row(mixed, week, "0%", reset)
        let disabled = row(mixed, five, "disabled", "")
        let all = try parse([mw, gw, m5, g5])
        try check("原生 TSV 四窗口直接读取剩余百分比", all.primary.five?.remaining == 90 && all.primary.week?.remaining == 100 && all.mixed.five?.remaining == 12.5 && all.mixed.week?.remaining == 0)
        try check("时区与小数秒", all.primary.five?.reset == Parser.date("2026-12-12T17:05:00.125Z"))
        let native = try parse([
            row(gemini, week, "42%", "2026-12-19T10:30:30Z"),
            row(gemini, five, "94%", "2026-12-17T12:18:59Z"),
            row(mixed, week, "71%", "2026-12-19T19:10:43Z"),
            row(mixed, five, "100%", "")
        ])
        try check("满额窗口允许空重置时间", native.state == .ready &&
                  native.mixed.five == Window(remaining: 100, reset: nil))
        let ag = try parse([g5, gw, disabled, mw])
        try check("disabled 只停用单环", ag.mixed.five == nil && RingStyle.resolve(.ready, ag.mixed.five) == .dashed && RingStyle.resolve(.ready, ag.mixed.week) == .measured)
        try check("AG 单窗口说明", MetricText.detail(nil, pair: ag.mixed, weekly: false, state: .ready, brand: .mixed, now: now) == "已停用/未提供")
        let empty = try parse([gw, disabled, row(mixed,week,"disabled","")])
        try check("混合组全停用双虚线", empty.mixed.minimum == nil && RingStyle.resolve(.ready, empty.mixed.week) == .dashed && RingStyle.resolve(.ready, empty.mixed.five) == .dashed)
        let geminiDisabled = [row(gemini,five,"disabled",""), row(gemini,week,"disabled","")]
        let partial = try parse(geminiDisabled + [row(mixed,week,"89%",reset)])
        try check("Gemini 双环停用仍保留混合组 89% 与重置时间",
                  partial.state == .ready && partial.primary == Pair() && partial.mixed.five == nil &&
                  partial.mixed.week == Window(remaining: 89, reset: Parser.date(reset)) &&
                  RingStyle.resolve(partial.state, partial.primary.five) == .dashed &&
                  RingStyle.resolve(partial.state, partial.primary.week) == .dashed)
        let mixedOnly = try parse([m5,mw])
        try check("仅混合组有效仍可显示", mixedOnly.primary == Pair() && mixedOnly.mixed == all.mixed)
        let disabledOnly = try parse(geminiDisabled + [disabled,row(mixed,week,"disabled","")])
        try check("已知组全部停用保留停用状态", disabledOnly.state == .ready && disabledOnly.primary == Pair() && disabledOnly.mixed == Pair())
        for (label, bad) in [
            ("普通文本", ["model output"]), ("三列", [g5,"unexpected\ttext\there"]), ("五列", [gw,m5+"\textra"]),
            ("空白组名", [gw,row("  ",five,"12%",reset)]), ("未知窗口", [gw,row(mixed,"Unknown","10%",reset)]),
            ("disabled 附带时间", [gw,row(mixed,five,"disabled",reset)]),
            ("重复有效窗口", [g5,gw,g5]), ("重复停用", [gw,disabled,disabled]),
            ("重复停用后有效", [gw,disabled,m5]), ("重复有效后停用", [gw,m5,disabled]),
            ("空输入", []), ("只有未知模型组", [row("Other",five,"90%",reset)]),
            ("超出上限", [gw,row(mixed,five,"100.1%",reset)]), ("负数", [gw,row(mixed,five,"-1%",reset)]),
            ("缺少百分号", [gw,row(mixed,five,"20",reset)]), ("百分比非有限数", [gw,row(mixed,five,"NaN%",reset)]),
            ("重置时间无时区", [row(gemini,five,"80%","2026-12-13T00:00:00")]),
            ("日期越界", [row(gemini,five,"80%","2026-02-30T00:00:00Z")]),
            ("时区越界", [row(gemini,five,"80%","2026-12-13T00:00:00+24:00")]),
            ("时间戳尾随文本", [row(gemini,five,"80%",reset+"extra")]),
            ("有效额度缺少第四列", ["Gemini Models\tFive Hour Limit Remaining\t100%"])
        ] {
            try check("TSV 拒绝" + label, (try? parse(bad)) == nil)
        }
        for sentinel in ["1970-12-31T23:59:59-08:00","1969-01-01T00:00:00Z"] {
            let pair = try parse([row(gemini,five,"100%",sentinel)]).primary
            try check("原时区年份不超过 1970", pair.five != nil && pair.five?.reset == nil)
        }
        try check("有效 releaseId", try NativeUsage.releaseID(data(#"{"releaseId":"01af"}"#)) == "01af")
        for id in ["","A0","../abcd","abc/def","f\n","ａｂ","g"," 0"] {
            let index = try JSONEncoder().encode(["releaseId":id])
            try check("拒绝非法 releaseId", (try? NativeUsage.releaseID(index)) == nil)
        }
        try check("releaseId 类型校验", (try? NativeUsage.releaseID(data(#"{"releaseId":12}"#))) == nil)
        for errorOnStdout in [true,false] {
            let auth = data("AUTHENTICATION required")
            do {
                _ = try NativeUsage.result(status: 1, stdout: errorOnStdout ? auth : Data(), stderr: errorOnStdout ? Data() : auth)
                try check("非零退出须失败", false)
            } catch ReadError.signedOut { try check("认证错误映射为未登录", true) }
        }
        do {
            _ = try NativeUsage.result(status: 1, stdout: data(gw), stderr: Data())
            try check("失败退出须丢弃额度", false)
        } catch ReadError.unavailable { try check("非认证错误为不可用", true) }
        let forbidden = ["ANTHROPIC_API_KEY", "CLAUDE_CODE_OAUTH_TOKEN", "OPENAI_API_KEY", "GEMINI_API_KEY",
                         "GOOGLE_API_KEY", "GOOGLE_APPLICATION_CREDENTIALS", "GOOGLE_GENAI_USE_VERTEXAI",
                         "AGY_CLI_FORCE_FILE_TOKEN_STORAGE", "UNRECOGNIZED_PARENT_VARIABLE"]
        let fake = URL(fileURLWithPath: "/tmp/profile")
        let base = ["HOME":"/tmp/example", "PATH":"/usr/bin:/bin", "LANG":"C", "https_proxy":"http://localhost:8080"]
        var parent = Dictionary(uniqueKeysWithValues: forbidden.map { ($0, "fixture") })
        parent.merge(base) { _, value in value }
        parent["ANTIGRAVITY_GEMINI_DIR"] = "/unused"
        let env = NativeUsage.environment(parent, profile: fake)
        try check("CLI 排除所有第三方凭据和任意未列明变量", forbidden.allSatisfy { env[$0] == nil })
        var expected = base
        expected["ANTIGRAVITY_GEMINI_DIR"] = fake.path
        expected["ANTIGRAVITY_APP_DATA_DIR"] = "antigravity-acp"
        expected["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
        try check("CLI 仅传入白名单与三个指定设置", env == expected)

        let registry = UsageProcesses()
        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["30"]
        sleeper.environment = [:]
        try registry.start(sleeper)
        let stubborn = Process(), ready = Pipe()
        stubborn.executableURL = URL(fileURLWithPath: "/bin/sh")
        stubborn.arguments = ["-c", "trap '' TERM; printf x; exec /bin/sleep 30"]
        stubborn.environment = [:]
        stubborn.standardOutput = ready
        try registry.start(stubborn)
        try check("忽略 TERM 的测试进程已就绪", ready.fileHandleForReading.readData(ofLength: 1) == data("x"))
        let shutdownStart = ProcessInfo.processInfo.systemUptime
        registry.terminateActiveProcesses()
        try check("清理已登记休眠进程", !sleeper.isRunning && sleeper.terminationReason == .uncaughtSignal && sleeper.terminationStatus == SIGTERM)
        try check("宽限期后强制终止仍运行的子进程", !stubborn.isRunning && stubborn.terminationStatus == SIGKILL && ProcessInfo.processInfo.systemUptime - shutdownStart < 3)
        registry.terminateActiveProcesses()
        let late = Process()
        late.executableURL = URL(fileURLWithPath: "/usr/bin/true")
        try check("退出后拒绝启动新进程", (try? registry.start(late)) == nil && !late.isRunning)
        let accountData = data(#"{"accounts":{"mine":{"entitlement":{"expires_at":"2027-01-18T08:43:00Z"}},"default":{"entitlement":{"active_until":"2026-12-18T08:43:00Z"}}}}"#)
        let end = Parser.date("2027-01-18T08:43:00Z")!
        let earlier = Parser.date("2026-12-18T08:43:00Z")!
        try check("当前账户到期", Parser.codexSubscriptionEnd(accountData, accountId: "mine") == end)
        try check("默认账户到期", Parser.codexSubscriptionEnd(accountData, accountId: "missing") == earlier)
        for input in ["{}", "", "[]", "{"] {
            try check("异常账户响应", Parser.codexSubscriptionEnd(data(input), accountId: nil) == nil)
        }
        try check("Pro Lite 套餐", Parser.plan("prolite") == "Pro Lite")
        try check("跨年到期", Beijing.expiryBadge(end, now: earlier) == "2027/01/18 到期")
        try check("北京时间同年到期", Beijing.expiryBadge(end, now: Parser.date("2026-12-31T16:00:00Z")!) == "01/18 到期")
        try check("已到期", Beijing.expiryBadge(earlier, now: end) == "已到期")
        try check("精确到期提示", Beijing.expiryDetail(end, now: earlier) == "会员到期：2027-01-18 16:43（剩余 31 天）")
        let legacy = try JSONDecoder().decode(Reading.self, from: data(#"{"state":"ready","primary":{},"mixed":{}}"#))
        try check("旧版缓存", legacy.subscriptionEndsAt == nil)
        var subscribed = legacy
        subscribed.subscriptionEndsAt = end
        try check("离线保留到期日期", Reading.failed(previous: subscribed).subscriptionEndsAt == end)
        let codex = try Parser.codex(data(#"{"plan_type":"plus","rate_limit":{"primary_window":{"limit_window_seconds":604800,"used_percent":7,"reset_at":1797091800},"secondary_window":null}}"#))
        try check("Codex 真实周单窗", codex.primary.five == nil && codex.primary.week?.remaining == 93 && codex.plan == "Plus")
        try check("Codex 秒时间戳", codex.primary.week?.reset?.timeIntervalSince1970 == 1797091800)
        try check("Codex 缺失窗口说明", MetricText.detail(nil, pair: codex.primary, weekly: false, state: .ready, brand: .codex, now: now) == "未提供")
        let additional = try Parser.codex(data(#"{"rate_limit":{"primary_window":{"limit_window_seconds":604800,"used_percent":10}},"additional_rate_limits":[{"metered_feature":"independent","rate_limit":{"primary_window":{"limit_window_seconds":18000,"used_percent":90}}}]}"#))
        try check("独立计费项目不补入主额度且不会误报警", additional.primary.five == nil && additional.primary.week?.remaining == 90 && Reading.menuSignal([additional]) == .normal)
        try check("仅有独立计费项目不构成主额度", (try? Parser.codex(data(#"{"additional_rate_limits":[{"rate_limit":{"primary_window":{"limit_window_seconds":18000,"used_percent":90}}}]}"#))) == nil)
        for n in [14399,14400,21600,21601,431999,432000,691200,691201] {
            let c = try Parser.codex(data("{\"rate_limit\":{\"secondary_window\":{\"limit_window_seconds\":\(n),\"used_percent\":100}}}"))
            try check("时长边界 \(n)", (c.primary.five != nil) == (14400...21600).contains(n) && (c.primary.week != nil) == (432000...691200).contains(n))
        }
        try check("无有效响应不冒充额度", (try? Parser.codex(data("{}"))) == nil)
        let cl = try Parser.claude(data(#"{"five_hour":{"utilization":70,"resets_at":"2026-12-13T00:00:00Z"},"seven_day":{"utilization":85.2,"resets_at":null}}"#), plan: "max")
        try check("Claude 官方五小时和七天", cl.primary.five?.remaining == 30 && abs(cl.primary.week!.remaining-14.8)<0.001 && cl.plan == "Max")
        try check("Claude 官方 null 窗口", try Parser.claude(data(#"{"five_hour":null,"seven_day":null}"#), plan: nil).primary == Pair())
        try check("自定义网关域名", Collectors.customGateway([nil,"https://api.anthropic.com.example/"]) && !Collectors.customGateway(["https://api.anthropic.com/"]))
        try check("网关双虚线和说明", RingStyle.resolve(.gateway,nil) == .dashed && MetricText.detail(nil,pair: Pair(),weekly: false,state: .gateway,brand: .claude,now: now) == "暂无订阅窗口额度" && MetricText.detail(nil,pair: Pair(),weekly: true,state: .gateway,brand: .claude,now: now).isEmpty)
        try check("未登录和首次加载", RingStyle.resolve(.signedOut,nil) == .neutral && RingStyle.resolve(.loading,nil) == .neutral)
        try check("满额无重置", MetricText.detail(Window(remaining: 100),pair: Pair(),weekly: false,state: .ready,brand: .codex,now: now) == "窗口未开始")
        var cached = cl
        cached.checked = now
        let offline = Reading.failed(previous: cached)
        try check("离线保留时间、数据并降低透明度", offline.primary == cl.primary && offline.checked == now && offline.opacity == 0.55 && offline.state == .offline)
        try check("首次离线无假数据", Reading.failed(previous: nil).primary.minimum == nil)
        for (v,level) in [(0.0,Signal.critical),(15,.critical),(15.01,.warning),(30,.warning),(30.01,.normal),(100,.normal)] {
            try check("逐环及提醒阈值 \(v)", Signal.level(v) == level && Reading.menuSignal([Reading(state: .ready, mixed: Pair(week: Window(remaining: v)))]) == level)
        }
        try check("网关、未登录、旧缓存不触发警报", Reading.menuSignal([Reading(state: .gateway),Reading(state: .signedOut),offline,codex]) == .normal)
        try check("所有可用平台离线", Reading.menuSignal([Reading(state: .gateway), offline]) == .offline)
        try check("跨 UTC 日期的北京时间", Beijing.reset(now,now: now) == "今天 00:10" && Beijing.clock(now,seconds: true) == "00:10:00")
        for (days,title) in [(1,"明天"),(2,"周二"),(6,"周六"),(7,"12/20")] {
            try check("重置标签 \(days) 天", Beijing.reset(now.addingTimeInterval(Double(days)*86400),now: now) == title+" 00:10")
        }
        try check("悬停倒计时", Beijing.countdown(now.addingTimeInterval(13320),now: now) == "3 小时 42 分后重置")
        try check("拒绝布尔或非有限百分比", Parser.window(["used":true],used:"used",reset:"t") == nil && Parser.number("NaN") == nil)
        let testDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: testDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: testDir) }
        let profiles = testDir.appendingPathComponent("profiles")
        let older = profiles.appendingPathComponent("first"), newer = profiles.appendingPathComponent("second")
        try FileManager.default.createDirectory(at: older, withIntermediateDirectories: true)
        try check("选择唯一 profile", try NativeUsage.profile(in: profiles).lastPathComponent == "first")
        try FileManager.default.createDirectory(at: newer, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.modificationDate:now.addingTimeInterval(-600)], ofItemAtPath: older.path)
        try check("选择最近更新的 profile", try NativeUsage.profile(in: profiles).lastPathComponent == "second")
        let item = LoginItem(folder: testDir)
        try item.set(true); try item.set(true)
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: item.url), format: nil) as? [String:Any]
        try check("自启写入及幂等", item.enabled && plist?["Label"] as? String == "local.ai.quotabar" && plist?["RunAtLoad"] as? Bool == true && plist?["ProgramArguments"] as? [String] == [item.executable.path])
        try item.set(false); try item.set(false)
        try check("自启关闭仅作用于本项", !item.enabled)
        try FileManager.default.createDirectory(at: item.url, withIntermediateDirectories: false)
        let marker = item.url.appendingPathComponent("keep")
        try data("keep me").write(to: marker)
        try check("同名目录不显示为开启", !item.enabled)
        for enable in [false,true] {
            try check("开关自启拒绝同名目录", (try? item.set(enable)) == nil)
            try check("同名目录内文件保留", try Data(contentsOf: marker) == data("keep me"))
        }
        let linkFolder = testDir.appendingPathComponent("links")
        try FileManager.default.createDirectory(at: linkFolder, withIntermediateDirectories: false)
        let linkedItem = LoginItem(folder: linkFolder)
        try FileManager.default.createSymbolicLink(at: linkedItem.url, withDestinationURL: marker)
        try check("符号链接也不是普通自启文件", !linkedItem.enabled && (try? linkedItem.set(false)) == nil)
        let lockURL = testDir.appendingPathComponent("lock")
        var first: InstanceLock? = InstanceLock(lockURL)
        try check("单实例拒绝第二把锁", first != nil && InstanceLock(lockURL) == nil)
        first = nil
        try check("退出后可重启", InstanceLock(lockURL) != nil)
        let slow = Monitor(readings: [.antigravity:cached], timeout: 100_000_000) { id, manual in
            if id == .antigravity {
                try await Task.sleep(nanoseconds: 500_000_000)
                return ag
            }
            if id == .claude { throw ReadError.signedOut }
            return manual ? codex : Reading(state: .loading)
        }
        slow.refresh(manual: true)
        try await Task.sleep(nanoseconds: 200_000_000)
        try check("慢平台超时不阻塞其他平台", !slow.busy && slow.reading(.codex).primary == codex.primary && slow.reading(.claude).state == .signedOut)
        try check("超时保留缓存及冷却状态", slow.reading(.antigravity).state == .offline && slow.reading(.antigravity).primary == cached.primary && slow.cooling)
        try await Task.sleep(nanoseconds: 500_000_000)
        try check("挂起读取恢复后单独更新", slow.reading(.antigravity).primary == ag.primary && slow.reading(.antigravity).state == .ready)
        _ = NSApplication.shared
        let panel = QuotaPanel(monitor: slow)
        let screen = NSRect(x: -1280, y: 20, width: 1280, height: 800)
        func anchor(_ x: CGFloat) -> NSPoint {
            QuotaPanel.origin(size: panel.frame.size, anchor: NSRect(x: x, y: 820, width: 28, height: 24), visible: screen)
        }
        try check("菜单图标下居中", anchor(-850).x + panel.frame.width / 2 == -836)
        try check("副屏左右边缘夹紧", anchor(-1280).x == -1276 && anchor(-28).x + panel.frame.width == -4)
        try check("保留菜单栏间距", anchor(-850).y + panel.frame.height == 816)
        try check("透明无边框可接键面板", panel.canBecomeKey && !panel.canBecomeMain && !panel.isOpaque &&
                  panel.backgroundColor == .clear && panel.hasShadow && panel.styleMask.contains(.nonactivatingPanel))
        let candidate = NSButton()
        panel.contentView?.addSubview(candidate)
        _ = panel.makeFirstResponder(candidate)
        panel.becomeKey()
        try check("成为键窗口后清除控件焦点", panel.firstResponder === panel)
        candidate.removeFromSuperview()
        if #available(macOS 26, *) {
            try check("系统玻璃承载内容及 22pt 圆角", panel.contentView?.className == "NSGlassEffectView" &&
                      panel.contentView?.value(forKey: "contentView") is NSView && panel.contentView?.value(forKey: "cornerRadius") as? CGFloat == 22)
            let mismatches: [(String, NSView.Type)] = [
                ("圆角参数变为对象", WrongRadiusGlass.self),
                ("内容参数变为浮点数", WrongContentGlass.self),
                ("样式参数变为 32 位整数", WrongStyleGlass.self)
            ]
            for (label, cls) in mismatches {
                let content = NSView(frame: panel.frame)
                let result = PanelGlass.background(content: content, nativeClass: cls)
                try check(label + "时安全回退并挂载内容", result is NSVisualEffectView && content.superview === result)
            }
        }
        let content = NSView(frame: panel.frame)
        let fallback = PanelGlass.background(content: content, nativeClass: nil) as? NSVisualEffectView
        try check("旧系统活动玻璃回退", fallback?.material == .popover && fallback?.blendingMode == .behindWindow &&
                  fallback?.state == .active && fallback?.layer?.cornerRadius == 22 && content.superview === fallback)
        try check("CLI basename", CLI.mode(["/app/quotatwin"]) == .text)
        try check("GUI default", CLI.mode(["AIQuotaBar"]) == .gui)
        for flag in ["--cli", "--json", "--version", "-v", "--help", "-h"] {
            try check("CLI argument " + flag, CLI.mode(["AIQuotaBar", flag]) != .gui)
        }
        try check("CLI JSON mode", CLI.mode(["quotatwin", "--json"]) == .json)
        let cliReadings: [Provider: Reading] = [.claude: Reading(state: .gateway), .codex: Reading(state: .signedOut), .antigravity: Reading(state: .ready, primary: Pair(five: Window(remaining: 42, reset: now)))]
        let cliText = CLI.text(cliReadings, now: now)
        try check("CLI table formatting", cliText.contains("北京时间") && cliText.contains("42%") && cliText.contains("未提供") && cliText.contains("自定义网关") && cliText.contains("未登录") && cliText.contains("Claude·GPT"))
        let cliJSON = try Parser.object(Data(CLI.json(cliReadings, now: now).utf8))
        try check("CLI JSON schema", cliJSON["version"] as? String == "1.0.0" && (cliJSON["quotas"] as? [Parser.Object])?.count == 4)
        try check("CLI JSON excludes private fields", Set(cliJSON.keys) == Set(["version", "timezone", "checkedAt", "quotas"]))
        print("\(passed) checks passed")
    }
}
