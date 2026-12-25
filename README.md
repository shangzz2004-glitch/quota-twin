<div align="center">
<img src="Assets/logo.png" width="120" alt="QuotaTwin 双环图标">
<h1>QuotaTwin（余环）</h1>
<p>Your AI quota, a glance away.</p>
<p>把三平台的剩余额度，放进 macOS 菜单栏的两道环。</p>
<img src="Assets/preview-dark.png" width="45%" alt="深色模式"><img src="Assets/preview-light.png" width="45%" alt="浅色模式">
</div>

## 一眼读懂剩余额度

- 外圈代表 5 小时窗口，内圈代表周窗口；数字都是剩余百分比。未提供的窗口显示虚线。
- 支持 Claude、Codex、Antigravity；Antigravity 分别展示 Gemini 与 Claude·GPT 模型组。
- macOS 26 原生 Liquid Glass 液态玻璃；macOS 14/15 自动回退适配材质。
- 30% 以下橙色提醒，15% 以下红色提醒；支持手动刷新、开机自启和深浅外观。
- 登录配置只从本机读取，不经过额外的额度中转服务。

## 安装与使用

需要 macOS 14 或更新版本。菜单栏应用不会出现在 Dock。

### 方式 1：一行终端命令安装（推荐）

```sh
curl -fsSL https://raw.githubusercontent.com/shangzz2004-glitch/quota-twin/main/install.sh | bash
```

正式发布后可用。脚本下载 Universal 包、强制校验 SHA-256 与包签名，安装到 `~/Applications` 并启动菜单栏应用，同时提供 `~/.local/bin/quotatwin`。如终端提示 PATH 未配置，按提示添加即可。校验和用于检测损坏；应用尚未公证，请确认仓库来源。

可通过 `QUOTATWIN_VERSION`（默认 `v1.0.0`，可选 `latest`）、`QUOTATWIN_INSTALL_DIR`、`QUOTATWIN_REPO` 调整安装；离线测试使用 `QUOTATWIN_LOCAL_ARCHIVE` 指定 ZIP，其同目录需包含 `SHA256SUMS.txt`（也可用 `QUOTATWIN_LOCAL_SUMS` 指定）。脚本也接受 `--version`、`--install-dir`、`--repo`、`--local-archive` 参数。

### 方式 2：GitHub Releases 手动下载

仓库正式发布后，从 [GitHub Releases](https://github.com/shangzz2004-glitch/quota-twin/releases) 下载 `QuotaTwin-v1.0.0-macos-universal.zip`，解压后将 `QuotaTwin.app` 拖入 `~/Applications` 或 `/Applications`，双击运行。Universal 包同时支持 Apple Silicon 和 Intel，无需编译。

应用采用本地临时签名，尚未进行 Apple 公证。首次打开如果遭到安全拦截，确认下载来源后，先双击一次，再前往「系统设置 → 隐私与安全性」点击「仍要打开」并按提示确认（[Apple 官方说明](https://support.apple.com/en-us/102445)）；也可按实际安装位置运行：

```sh
xattr -cr /Applications/QuotaTwin.app
# 安装在用户目录时使用：
xattr -cr ~/Applications/QuotaTwin.app
```

请先在所用平台完成登录，再点菜单栏双环。外圈、内圈均表示剩余量；悬停可查看重置倒计时。时间统一使用北京时间。点击刷新或按 ⌘R 手动更新，后台每 5 分钟刷新，失败后 1 分钟重试；离线时保留并淡化上次结果。

### 方式 3：源码构建

安装 Xcode Command Line Tools、Python 3，然后运行：

```sh
git clone https://github.com/shangzz2004-glitch/quota-twin.git && cd quota-twin && ./build.sh
open ~/Applications/QuotaTwin.app
```

更新前先从面板退出应用。构建会执行全部单元测试、编译、临时签名并安装到 `~/Applications/QuotaTwin.app`。旧版安装包仅在应用标识匹配后清理，已有自启项会迁移，未启用时不会新建。Bundle ID 保持 `local.ai.quotabar`，延续原缓存。

```sh
./scripts/package-release.sh
```

构建脚本编译 arm64 与 x86_64，合成并签名同一份 Universal 应用后安装；任一架构失败即停止。分发脚本直接打包这份应用，输出 `.build/release/QuotaTwin-v1.0.0-macos-universal.zip` 和 `SHA256SUMS.txt`，解压校验签名，并逐字节比对安装版的二进制、Info.plist 与图标。

## 终端 CLI 用法

```sh
quotatwin
quotatwin --json
quotatwin --version
quotatwin --help
```

手动下载未设置 CLI 软链时，可直接运行 `~/Applications/QuotaTwin.app/Contents/MacOS/quotatwin`。

每次并行实时查询三平台，输出后退出，不启动菜单栏或窗口。时间按北京时间展示；未提供窗口、自定义网关、未登录与暂不可用分别标注。以下为虚构示例：

```text
QuotaTwin · 北京时间 12:00:00
平台 | 状态 | 5h 剩余 / 重置 | 周剩余 / 重置
Claude | 已更新 | 80% / 今天 15:00 | 90% / 明天 12:00
Codex | 未登录 | 未提供 | 未提供
Antigravity Gemini | 已更新 | 75% / 今天 16:00 | 未提供
Antigravity Claude·GPT | 已更新 | 60% / 今天 16:00 | 未提供
```

JSON 输出示例节选（重置时间采用带时区的 ISO 8601；完整输出包含四行）：

```json
{"version":"1.0.0","timezone":"Asia/Shanghai","checkedAt":"2026-12-25T04:00:00Z","quotas":[{"platform":"Claude","state":"ready","fiveHour":{"remainingPercent":80,"resetAt":"2026-12-25T07:00:00Z"},"week":null}]}
```

查询失败仍以状态输出，进程正常退出；自动化调用请检查 `state`。JSON 不含凭据、账号标识或本机路径。

## 数据源与隐私

环境配置参考：[Claude Code 登录](https://code.claude.com/docs/en/quickstart)、[OpenAI Codex CLI](https://learn.chatgpt.com/docs/codex/cli)、[T3 Code / Antigravity](https://t3.codes/docs/providers-antigravity)。

| 平台 | 数据来源 |
| --- | --- |
| Antigravity | 读取 T3 本机已有原生 CLI，通过 `antigravity --print /usage` 查询；禁用 CLI 自动更新，不修改 T3 登录配置。 |
| Codex | 只读 `~/.codex/auth.json` 中已有凭据，向对应官方服务查询用量。 |
| Claude | 支持原生订阅 OAuth 用量查询；检测自定义网关配置时显示“自定义网关”。 |

“本地”指配置读取和额度缓存留在本机，查询仍需要连接对应平台。应用不上传凭据到项目服务器，不附带账号、密钥或个人配置；缓存保存在 `~/Library/Application Support/local.ai.quotabar/`。不要将配置或额度缓存提交到仓库。

## 开发与卸载

`Sources/` 为 Swift 实现，`Tests/` 保留核心解析、安全隔离和界面相关测试。运行 `.build/LiveCheck` 可实测三个平台，运行 `.build/Render` 使用固定虚构演示数据生成当前 UI 深浅截图（需要屏幕捕获权限）；截图输出为 `.build/subscription_dark.png` 和 `.build/subscription_light.png`。公开截图固定为演示数据，不读取本机额度缓存。

卸载时先关闭“开机自启”，退出应用，再将安装的 `QuotaTwin.app` 移到废纸篓。同时删除 CLI 软链 `~/.local/bin/quotatwin`（如该路径已替换为自己的命令，请保留）。可选清理缓存目录 `~/Library/Application Support/local.ai.quotabar/`；自启文件为 `~/Library/LaunchAgents/local.ai.quotabar.plist`。

采用 [MIT License](LICENSE)。品牌图标采用方案 A · 液态玻璃双环，源文件位于 `Assets/logo.svg`；设计规格见 `design/DESIGN_SPEC.md`。
