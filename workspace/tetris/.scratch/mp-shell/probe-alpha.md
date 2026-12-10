# 桌面壳 Step 0 探针（alpha / 重叠 hit 命中）

- 日期：2026-12-11
- 复跑：`QXQY_SIMULATOR=H:/@home/h/miliastra-beyond-simulator node .scratch/mp-shell/probe-alpha.mjs`
- 产物：`probe-alpha.png`（1600×900）+ 脚本 `probe-alpha.mjs`（自建场景，不挂 main.lua）
- 画布：pc-16-9 = 1600×900，白底，坐标中心原点、y 向上；截图取像素为左上原点、y 向下。

## 1) text / cell 的颜色是否支持 alpha

| 用例 | 输入 ARGB | 采样点（画布像素） | 读数 | 判定 |
|---|---|---|---|---|
| cell rect 50% 蓝 | 0x800000FF | 300,200 | rgba = **127,127,255,255** | 与白底混色 ⇒ alpha 生效 |
| cell rect alpha=0 红 | 0x00FF0000 | 300,400 | rgba = **255,255,255,255** | 完全不可见 ⇒ alpha 生效 |
| cell circle 50% 绿 | 0x8000FF00 | 300,780 | rgba = **127,255,127,255** | alpha 生效（circle 形状同） |
| text fontColor 50% 红 | 0x80FF0000 | 文本框内直方图 | 主色 **255,127,127**（78126 px，另 255,255,255 背景 210738 px） | 文字本身也半透明 ⇒ alpha 生效 |

- 补充：场景快照里 textbox 的 `fontColor = -2130771968` = 0x80FF0000（alpha 未被渲染前剥掉）。
- 文字必须在框内 `fits`（引擎按 `1.2×font×行数 + 0.25×font + 4` 判）：第一版 160 号字塞 260 高 ⇒ 整条字不画、扫描找不到红像素（假阴性）。本次 160 号字 / 1000×300 框。
- 默认 `enableOutline=true` 会描黑边，干扰取色；本探针显式 `enableOutline=false`。

**结论：支持 ⇒ §14.13 的 0.7 态按规则用颜色 alpha 实现，不降级为「内容隐藏、只留窗框」。**
（证据层级：模拟器渲染器读数；真机观感待用户核验。）

## 2) 重叠 hit 的 cursor 命中规则

布置：两个 `tpl='hit'`（template kind=cursor），A 先建（400×300 @ local -600,300），B 后建（400×300 @ local -500,300），重叠区 local x∈[-700,-400]。指针坐标左下原点。

日志序列（`HITEV <name> <event>`）：

```
移入 A 独占区 (-760,300) : A CursorEnter
移到重叠区   (-550,300) : A CursorExit → B CursorEnter
重叠区 down/up            : B CursorDown, B CursorUp, B CursorClick
回 A 独占区 (-760,300) : B CursorExit → A CursorEnter
移出                    : A CursorExit
```

- 重叠区**只有 B 收到**事件，A 一个都收不到（没有 Down/Up/Click，连 Enter/Exit 也在进入重叠区时被 B 顶掉）。
- 控件树里 B 排在 A 之前（后建的先命中）⇒ 命中判定「取第一个可命中控件」，**上层独占**。
- 结论：**窗口级 hover 必须聚合**——整窗热区放最下层（先创建），状态 = 整窗 Enter/Exit ∪ 各子热区 Enter/Exit；不能指望「整窗热区压在上面还收得到事件」。

## 3) 复跑时容易踩的静默坑

1. `playPointer` 坐标 = **左下原点、y 向上**（center + (lx, +ly)）；PNG 取像素 = **左上原点、y 向下**（center + (lx, -ly)）。混用一次 ⇒ 命中全空、日志零条、不报错。
2. buildStudio 默认的 server-control-template 自带演示控件（文本框 / 文本视窗 / 光标检测区域 / 预设按钮 / 图片 / 网格 / 动效），占画布中心偏右；自建 hit 压上去时命中的是演示控件 ⇒ 表现为「hit 不工作」。自建热区放左下空区。
3. `addTemplate kind='cursor'` 可用，实例化与 `AddCursorEventListener` 正常；shot-lib 原来只建 image/textbox 两种模板。
