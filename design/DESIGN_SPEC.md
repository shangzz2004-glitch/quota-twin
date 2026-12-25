# AI额度监控 · 设计规格 v1

> 样板：[preview.html](./preview.html)（单文件，浏览器直接打开；1 px = 1 pt @1x）。本文与样板中的 JS token / 几何常量一一对应，冲突时以本文为准。
> 实现栈：AppKit `NSStatusItem` + `NSPopover`（内容 SwiftUI），圆环与 Logo 用 SwiftUI `Path` / `Shape` 或 CoreGraphics 绘制，图标按钮用 SF Symbols，字体用系统字体（SF Pro / PingFang SC 自动回退）。不依赖任何图片、外部字体或 WebView。

---

## 1. 设计原则

1. **菜单栏只占一个方块**：平时只有一个 18pt 单色双环图标，只在需要关注时才出现一个 5.5pt 彩色提醒点。
2. **环负责扫读，文字负责细节**：圆环中心只放平台 Logo，不放数字（56pt 环里放两个百分比太挤）；精确百分比和重置时间放在右侧文字列，与环一一对应。
3. **“外粗内细”就是图例**：外环 6pt = 5h，内环 4pt = 周；顶栏图例 + 每行前的迷你双环标识反复提示，一眼看懂。
4. **品牌色识别、状态色报警**：正常时环用平台色；某个环剩余 ≤30% / ≤15% 时，该环的弧、轨道、百分比数字切到橙 / 红，但中心 Logo 和平台名保持品牌色，依旧认得出是谁。

---

## 2. 菜单栏折叠图标

| 项 | 值 |
|---|---|
| 状态栏条目 | `NSStatusItem(length: 28)`；`button.image` = 18×18pt Template 图像，`imagePosition = .imageOnly` |
| 画布 | 18×18pt，中心 (9, 9) |
| 外环 | r = 7.25，lineWidth 1.5；轨道 alpha 0.32 整圆；弧 alpha 1.0，从 −90° 顺时针扫 270°（75%），round cap |
| 内环 | r = 3.75，lineWidth 1.5；轨道 alpha 0.32；弧扫 198°（55%），round cap |
| 环间净距 | 2pt（7.25−0.75 与 3.75+0.75 之间） |
| 图标弧长 | **静态装饰**（固定 75% / 55%），不随数据变化，避免菜单栏抖动 |
| 提醒点 | 中心 (14.75, 3.25)，直径 5.5pt；在 Template 图像里挖空 r = 4.25 的圆（0.75pt 描边间隙）；点本身为**独立彩色图层**（`button` 上加一个 6×6 `NSView`/`CALayer`，`cornerRadius 2.75`），不参与 Template 着色 |
| 提醒规则 | 取所有**已启用且已登录**平台的 5h 与周额度最小值：≤15% 红点，≤30% 橙点，否则无点；可在设置中改为“仅 5h 触发” |
| 离线 / 全部未登录 | 外环改为虚线 `[2, 2.2]` alpha 0.55，内环整圆 alpha 0.35，无弧，无点 |
| 按下 / 展开中 | 系统高亮（`button.highlight(true)`，约 28×22 r5），不自绘 |
| 刷新中 | 菜单栏图标**不做动画** |

点的颜色：深色菜单栏 `#FF453A` / `#FF9F0A`，浅色菜单栏 `#E5372C` / `#EA8A00`（按 `button.effectiveAppearance` 切换）。

---

## 3. 颜色 token

### 3.1 中性色（优先用系统语义色，Hex 为对照与样板值）

| Token | 系统语义 | 深色 | 浅色 |
|---|---|---|---|
| material | `NSVisualEffectView.material = .popover`，`blendingMode = .behindWindow`，`state = .active` | ≈ `#26262A` @72% + 模糊 | ≈ `#F6F6F8` @78% + 模糊 |
| label | `.labelColor` | `#FFFFFF` @92% | `#000000` @86% |
| secondary | `.secondaryLabelColor` | `#FFFFFF` @58% | `#000000` @52% |
| tertiary | `.tertiaryLabelColor` | `#FFFFFF` @36% | `#000000` @30% |
| ghost（停用 Logo / 迷你环暗部） | — | `#FFFFFF` @22% | `#000000` @18% |
| separator | `.separatorColor` | `#FFFFFF` @9% | `#000000` @8% |
| cardFill | — | `#FFFFFF` @5.5% | `#FFFFFF` @62% |
| cardStroke（内描边 0.5pt / 浅色 1px） | — | `#FFFFFF` @7% | `#000000` @6% |
| chipFill / legendFill | — | `#FFFFFF` @8% | `#000000` @5% |
| buttonHover | — | `#FFFFFF` @8% | `#000000` @6% |
| neutralTrack（未登录 / 加载中轨道） | — | `#FFFFFF` @10% | `#000000` @8% |
| disabledStroke（停用虚线） | — | `#FFFFFF` @26% | `#000000` @24% |
| skeleton | — | `#FFFFFF` @8% | `#000000` @6% |

### 3.2 平台色

| 平台 / 组 | 深色 外环（5h） | 深色 内环（周） | 浅色 外环 | 浅色 内环 | Logo 色 |
|---|---|---|---|---|---|
| Claude | `#E08663` | `#F2B08F` | `#D97757` | `#B85A3A` | = 外环色 |
| Codex | `#10B981` | `#2DD4BF` | `#0EA371` | `#0F8F86` | = 外环色 |
| Antigravity（品牌 / 头部 Logo） | `#6C8CFF` | — | `#5B7CFA` | — | — |
| Antigravity · Gemini 模型组 | `#6C8CFF` | `#A3B5FF` | `#5B7CFA` | `#3F5BD8` | = 外环色 |
| Antigravity · Claude·GPT 模型组 | `#A78BFA` | `#C9B8FF` | `#8B5CF6` | `#6D3FD6` | = 外环色 |

- **轨道（正常态）**：两个环都用该平台/组**外环色**，深色 alpha 0.18、浅色 alpha 0.15。
- 内外环用同一色相的亮/暗两档，除线宽外再加一层区分：深色模式内环更亮，浅色模式内环更深。
- Antigravity 两个模型组同属靛蓝–紫系：Gemini 偏蓝，Claude·GPT 偏紫，配合中心符号区分。

### 3.3 状态色（逐环独立判断）

| 规则 | 深色 | 浅色 | 作用对象 |
|---|---|---|---|
| 剩余 ≤ 30%（且 > 15%） | `#FF9F0A` | `#EA8A00` | 该环的弧；该环轨道改为此色 @18%（浅色 @15%）；对应行百分比数字及 `%`；行首迷你环高亮色 |
| 剩余 ≤ 15% | `#FF453A` | `#E5372C` | 同上 |
| 状态标签 | 两环最小值 ≤15% →「即将耗尽」红；≤30% →「额度偏低」橙 | | 名称行右侧 chip（底色 = 状态色 @16%） |

中心 Logo、平台名**不**变色。百分比边界：`v <= 15` 红，`v <= 30` 橙（含等于）。

---

## 4. 字体

全部使用系统字体：`.system(size:weight:)`；中文自动回退 PingFang SC。所有数字加 `.monospacedDigit()`。

| 用途 | 字号 pt | 字重 | 颜色 |
|---|---|---|---|
| 弹窗标题「AI 额度」 | 13 | semibold | label |
| 图例「外圈 **5h** · 内圈 **周**」 | 11 | regular（5h、周为 medium + label 色） | secondary |
| 平台名（Claude / Codex / Antigravity） | 13 | semibold | label |
| 模型组名（Gemini 模型组…） | 12 | medium | secondary |
| 指标标签「5h」「周」 | 11 | medium | secondary |
| 百分比数字（主卡） | 14 | semibold，字距 −0.2 | label / 状态色 |
| 百分比数字（模型组） | 13 | semibold | label / 状态色 |
| `%` 符号 | 10 | medium，左间距 1 | secondary / 状态色 |
| 重置时间「今天 06:30」 | 11 | regular | secondary |
| 「重置」二字 | 11 | regular，左间距 3 | tertiary |
| chip 文字 | 10 | medium（「去登录 ›」semibold） | 见 §6 |
| 底栏文字 | 11 | regular | 时间 tertiary；「开机自启」secondary |

---

## 5. 弹窗布局（Popover）

```
┌──────────────────────── 336 ────────────────────────┐
│ 16 AI 额度 8 (◎ 外圈 5h · 内圈 周)        [⟳] 10   │ 40
│ ┌ 12 ────────────── card 312 ─────────────── 12 ┐   │ 4
│ │ 12 (◎56) 12 Claude                     [Max] 12│   │ 80
│ │            ◎ 5h   72%        今天 06:30 重置  │   │
│ │            ◎ 周   58%        周二 09:00 重置  │   │
│ └───────────────────────────────────────────────┘   │ 8
│ ┌ Codex 同上 ───────────────────────────────────┐   │ 80
│ └───────────────────────────────────────────────┘   │ 8
│ ┌ ⋀ Antigravity                          [Pro] ┐   │ 163
│ │ (◎48) Gemini 模型组 / 5h / 周                │   │
│ │ ───────────────                              │   │
│ │ (◎48) Claude · GPT 模型组 / 5h / 周          │   │
│ └───────────────────────────────────────────────┘   │ 10
├─────────────────────────────────────────────────────┤ 0.5
│ 16 更新于 03:10:24 · 北京时间   开机自启 (●) [⏻] 10 │ 36
└─────────────────────────────────────────────────────┘
```

### 5.1 容器

| 项 | 值 |
|---|---|
| 实现 | `NSPopover`，`behavior = .transient`（点空白或失焦自动收起，再点图标也收起），`animates = true`，`preferredEdge = .minY` |
| 内容宽度 | **336pt** 固定 |
| 内容高度 | 自适应；默认三平台 = 40 + 4 + 80 + 8 + 80 + 8 + 163 + 10 + 0.5 + 36 = **429.5pt** |
| 圆角 / 箭头 | 用 NSPopover 系统外框（约 r10–12 + 箭头）。若改用自绘 `NSPanel`：圆角 12，外描边 0.5pt（深 `#000` @55% / 浅 `#000` @14%），顶部内高光 0.5pt（深 `#FFF` @10% / 浅 `#FFF` @70%），阴影 `0 16 44 #000@30%` |
| 背景 | `NSVisualEffectView(.popover)` 铺满；随系统外观切换深 / 浅色，不写死颜色 |
| 卡片顺序 | Claude → Codex → Antigravity（两张等高卡在上，较高的组合卡放最后，扫读节奏更稳）；设置中可拖拽排序 / 隐藏 |

### 5.2 顶栏（高 40）

- 左内边距 16，右内边距 10，元素间距 8，垂直居中。
- 标题「AI 额度」。
- 图例胶囊：高 18，圆角 9，左右内边距 5 / 7，fill = chipFill；内含 12×12 迷你双环（外 r5 线宽 1.8 label 色；内 r2.1 线宽 1.3 secondary 色），间距 4，文字「外圈 **5h** · 内圈 **周**」。
- 刷新按钮：靠右，点击区 24×24 圆角 6，SF Symbol `arrow.clockwise` 12pt medium，secondary 色；hover fill = buttonHover 且图标转 label 色；刷新中图标匀速旋转 0.9s/圈，结束后停在 0°。快捷键 ⌘R。

### 5.3 主体

- 内边距：上 4、左右 12、下 10；卡片间距 8。
- **卡片**：宽 312，圆角 10（`.continuous`），内边距 12，fill = cardFill，内描边 cardStroke（深色 0.5pt，浅色 1pt）。浅色额外极淡阴影 `0 0.5 1 #000@3%`。hover 时 fill 提高到深 @8.5% / 浅 @80%；点击卡片打开该平台用量页（可选）。

**单平台卡（Claude / Codex）**：高 80

| 元素 | 规格 |
|---|---|
| 圆环 | 56×56，垂直居中，左对齐卡片内边距 |
| 环与文字列间距 | 12 |
| 文字列宽 | 312 − 24 − 56 − 12 = **220** |
| 第 1 行（高 18） | 平台名；右侧 chip（§6） |
| 第 2 行（高 19） | 5h 指标行 |
| 第 3 行（高 19） | 周指标行 |

**指标行**（自左向右）：

| 元素 | 宽 | 说明 |
|---|---|---|
| 迷你双环 | 11×11 | 画布 12×12：外环 r5 线宽 1.6，内环 r2.1 线宽 1.4。5h 行高亮外环、周行高亮内环；高亮色 = 该环当前颜色（品牌 / 橙 / 红），另一环 = ghost |
| 间距 | 5 | |
| 标签 | 20 | 「5h」/「周」 |
| 百分比 | 40，右对齐 | 「72」+「%」，最大「100%」 |
| 弹性空白 | | |
| 重置时间 | 右对齐 | 「今天 06:30」+ 3pt +「重置」 |

**Antigravity 组合卡**：高 163

| 元素 | 规格 |
|---|---|
| 头部行 | 高 18；Antigravity Logo 16×16 + 6 + 「Antigravity」13 semibold；右侧套餐 chip / 离线 chip；下间距 8 |
| 子行 × 2 | 圆环 **48×48** + 12 + 文字列（228 宽）；文字列 3 行 × 16 高：组名 / 5h / 周 |
| 子行分隔 | 上下各 8，线高 0.5pt（浅色 1px），separator 色，左缩进 60（与文字列对齐） |
| 中心符号 | Gemini 组 = 四角星；Claude·GPT 组 = 双交叠圆（§8），14pt，组外环色 |
| 状态 chip | 只放在子行组名右侧（不在头部重复）；头部只显示套餐或离线 |

### 5.4 底栏（高 36）

- 顶部分隔线 0.5pt（浅色 1px）separator 色，通栏。
- 左 16 / 右 10，间距 8。
- 左：「更新于 03:10:24 · 北京时间」11 tertiary（时间 `HH:mm:ss`，等宽数字）。刷新失败时替换为 SF Symbol `exclamationmark.triangle.fill` 11pt +「网络不可用 · 上次 02:58」，状态橙色。
- 右：「开机自启」11 secondary + `NSSwitch` / SwiftUI `Toggle(.switch)` `controlSize(.mini)`（约 26×15）+ 退出按钮（24×24 圆角 6，SF Symbol `power` 12pt secondary，tooltip「退出 ⌘Q」）。

### 5.5 时间格式（一律北京时间 `Asia/Shanghai`）

| 距离重置 | 显示 |
|---|---|
| 今天 | `今天 HH:mm` |
| 明天 | `明天 HH:mm` |
| 2–6 天内 | `周X HH:mm` |
| 更远 | `M/d HH:mm` |
| 5h 窗口尚未开始（满额） | `窗口未开始`（tertiary，不带「重置」） |

鼠标悬停在重置时间上，tooltip 显示倒计时「2 小时 18 分后重置」。

---

## 6. 数据态

| 状态 | 圆环 | 中心 Logo | 百分比 / 时间 | chip |
|---|---|---|---|---|
| 正常（>30%） | 品牌轨道 + 品牌弧 | 品牌色 | label / secondary | 套餐名（如 `Max`、`Pro`），chipFill + secondary；无套餐信息则不显示 |
| 预警（≤30%） | 该环：橙弧 + 橙轨道 | 品牌色 | 该行数字橙色 | 「额度偏低」橙 |
| 告急（≤15%） | 该环：红弧 + 红轨道 | 品牌色 | 该行数字红色 | 「即将耗尽」红 |
| 满额（≥99.5%） | 画**整圆**，不加 round cap | 品牌色 | `100%` | 套餐名 |
| 剩余 0% | 只画轨道（红），不画弧 | 品牌色 | `0%` 红 | 「即将耗尽」 |
| 已停用 / 未提供 | 两个环都改为各自中心半径处的 **1.25pt 虚线圆**，dash `[2.5, 3]` round，disabledStroke 色；无弧 | ghost | 百分比 `—`（tertiary，medium）；5h 行右侧「未启用」，周行留空 | 「已停用」chipFill + secondary |
| 未登录 | 两个环用 neutralTrack 实线轨道（原线宽），无弧 | ghost | `—`；5h 行右侧「登录后显示额度」，周行留空 | 「去登录 ›」：平台外环色文字 semibold + 同色 @15% 底，可点击 |
| 离线 / 数据过期 | 保留上次数据，圆环、百分比、时间整体 opacity **0.55**；名称与 chip 不降透明 | 品牌色 @0.55 | 原值 | SF Symbol `wifi.slash` 9pt +「离线 · 12 分钟前」chipFill + secondary；底栏改为错误文案 |
| 加载中（首次） | neutralTrack 轨道 | ghost | 骨架条：百分比位 30×8、时间位 74×8，圆角 4，skeleton 色，1.2s 呼吸（opacity 0.5↔1） | 22×6 骨架 |

---

## 7. 圆环几何与绘制

### 7.1 尺寸

| | 主环（单平台卡） | 子环（Antigravity 模型组） |
|---|---|---|
| 外径 S | **56** | **48** |
| 外环线宽 | **6** | **5** |
| 外环中心半径 rO = S/2 − 外环线宽/2 | 25 | 21.5 |
| 环间净距（呼吸间距） | **3** | **2.5** |
| 内环线宽 | **4** | **3.5** |
| 内环中心半径 rI = rO − 外线宽/2 − 净距 − 内线宽/2 | 17 | 14.75 |
| 中心留白直径 | 30 | 26 |
| 中心 Logo | **18×18** | **14×14** |

### 7.2 规则

- 起点 −90°（12 点钟），**顺时针**；`lineCap = .round`。
- 轨道：整圆，线宽与弧相同，不加 cap。
- 弧长 = 360° × v/100；`v ≤ 0` 不画弧；`0 < v` 时最小 2°（保证能看到一个圆点）；`v ≥ 99.5` 画无 cap 整圆。
- 绘制顺序：外轨道 → 外弧 → 内轨道 → 内弧 → Logo。
- 动画：弹窗打开时弧从 0 长到目标值，`spring(response: 0.6, dampingFraction: 0.85)`，内环延迟 0.06s；刷新后旧值到新值同样用该 spring；颜色切换 0.2s ease。系统开启「减少动态效果」时直接显示终值。

### 7.3 SwiftUI 参考

```swift
struct QuotaRing: View {
    let outer: Double?   // 5h 剩余 0...100，nil = 无数据
    let inner: Double?   // 周剩余
    let size: CGFloat, outerW: CGFloat, gap: CGFloat, innerW: CGFloat
    let outerColor: Color, innerColor: Color, trackColor: Color

    var body: some View {
        let innerInset = outerW + gap                 // 内环外接框相对外环外接框的内缩
        ZStack {
            arc(outer, width: outerW, color: outerColor)
            arc(inner, width: innerW, color: innerColor)
                .padding(innerInset)
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder func arc(_ v: Double?, width: CGFloat, color: Color) -> some View {
        ZStack {
            Circle().inset(by: width / 2).stroke(trackColor, lineWidth: width)
            if let v, v > 0 {
                let t = v >= 99.5 ? 1 : max(v / 100, 2.0 / 360)
                Circle().inset(by: width / 2)
                    .trim(from: 0, to: t)
                    .stroke(color, style: StrokeStyle(lineWidth: width,
                                                      lineCap: v >= 99.5 ? .butt : .round))
                    .rotationEffect(.degrees(-90))       // 从 12 点起，trim 默认顺时针
            }
        }
    }
}
```

（实际实现时 `outerColor` / `trackColor` 由 §3.3 按每个环的值分别计算。）

---

## 8. Logo 与符号（标准化 0..24 viewBox）

所有 Logo 为原创几何简化标识，单色，坐标原点左上、y 向下。实现时缩放因子 = 目标尺寸 / 24，线宽同比缩放。

### 8.1 Claude · 星芒

- 12 条射线，`lineWidth 2.1`，`lineCap .round`，颜色 = Claude 外环色；中心实心圆 `(12,12) r2.4`。
- 长射线（0°、60°、120°、180°、240°、300°）半径 1.6 → 10.6；短射线（30°、90°…330°）半径 1.6 → 8.0。

```
M12.00 10.40 L12.00 1.40     M12.80 10.61 L16.00 5.07
M13.39 11.20 L21.18 6.70     M13.60 12.00 L20.00 12.00
M13.39 12.80 L21.18 17.30    M12.80 13.39 L16.00 18.93
M12.00 13.60 L12.00 22.60    M11.20 13.39 L8.00 18.93
M10.61 12.80 L2.82 17.30     M10.40 12.00 L4.00 12.00
M10.61 11.20 L2.82 6.70      M11.20 10.61 L8.00 5.07
```

### 8.2 Antigravity · 悬浮星球 + 倾斜轨道

- 轨道：以 (12,12) 为中心、rx 10.4 / ry 2.0 的椭圆，整体 `rotate(-20°)` 绕 (12,12)；lineWidth 1.8，round cap。拆成两半（坐标为旋转前）：
  - 后半弧（上半）：`M1.6 12 A10.4 2 0 0 1 22.4 12`
  - 前半弧（下半）：`M1.6 12 A10.4 2 0 0 0 22.4 12`
- 星球：圆心 (12,12) r = 5.4，实心。
- 绘制顺序：后半弧 → 星球（在星球上沿前半弧挖掉 4.0pt 宽的带，即前弧两侧各留 1.1pt 透明间隙；SwiftUI 用 `.compositingGroup()` + 前弧 `stroke(lineWidth: 4).blendMode(.destinationOut)`，CoreGraphics 用 `.clear` 混合）→ 前半弧。
- 含义：被轨道托住、悬浮不落的星球 = “反重力”。不用点 + 折线组合，避免被读成“用户”图标。

### 8.3 Codex · 六边形终端

- 六边形（尖顶）：`M12 2.4 L20.31 7.2 L20.31 16.8 L12 21.6 L3.69 16.8 L3.69 7.2 Z`
- 提示符：`M8.6 9.4 L11.2 12 L8.6 14.6`；下划线：`M12.8 14.6 H15.6`
- 全部 lineWidth 1.8，round cap / join，不填充。

### 8.4 Antigravity 模型组中心符号

- **Gemini 组 · 四角星**（实心）：
  `M12 3 C12.6 8 16 11.4 21 12 C16 12.6 12.6 16 12 21 C11.4 16 8 12.6 3 12 C8 11.4 11.4 8 12 3 Z`
- **Claude·GPT 组 · 双交叠圆**（描边 2.0）：圆 `(9,12) r5.2` 与圆 `(15,12) r5.2`。

### 8.5 使用尺寸

| 位置 | 尺寸 | 颜色 |
|---|---|---|
| 主环中心 | 18 | 平台外环色；停用 / 未登录 = ghost |
| 子环中心 | 14 | 组外环色 |
| Antigravity 卡头 | 16 | Antigravity 品牌色 |

### 8.6 SF Symbols 对照

| 用途 | Symbol |
|---|---|
| 刷新 | `arrow.clockwise` |
| 退出 | `power` |
| 离线 chip | `wifi.slash` |
| 刷新失败 | `exclamationmark.triangle.fill` |

---

## 9. 交互

| 操作 | 行为 |
|---|---|
| 单击菜单栏图标 | 打开 / 关闭 Popover；打开时立即用缓存渲染，同时后台刷新 |
| 点击 Popover 外部 / 切换应用 | 自动收起（`.transient`） |
| ⌘R / 刷新按钮 | 手动刷新；冷却 5s，冷却期按钮 tertiary 色 |
| 点击「去登录 ›」 | 打开该平台登录引导 |
| 右键菜单栏图标（可选） | 原生 `NSMenu`：刷新、开机自启、退出 |
| 自动刷新 | 打开时立刻刷新；后台每 5 分钟；离线时 1 分钟重试 |

---

## 10. 验收清单（对照 preview.html）

- [ ] 菜单栏条目宽 28，图标 18×18，Template 着色在深 / 浅菜单栏下都正确；提醒点颜色不被 Template 染成单色。
- [ ] Popover 宽 336，三平台默认高 ≈ 429.5；顶栏 40、底栏 36、卡片间距 8。
- [ ] 主环 56 / 6 / 3 / 4，子环 48 / 5 / 2.5 / 3.5；起点 12 点、顺时针、round cap；≥99.5% 画整圆。
- [ ] 72% / 26% / 12% / 9% 各值在深浅两套下的颜色与 §3 一致；橙 / 红仅作用于对应那一个环与那一行数字。
- [ ] 停用虚线、未登录灰轨道、离线 0.55 透明度、加载骨架四态与样板 ④ 一致。
- [ ] 所有数字等宽：刷新前后百分比列不左右跳动。
- [ ] 深浅外观切换无需重启即时生效（使用系统语义色 + `effectiveAppearance` 监听）。
