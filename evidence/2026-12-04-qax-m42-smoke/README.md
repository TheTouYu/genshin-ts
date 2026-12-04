# 2026-12-04 · qax M4.2/M4.3 真机烟测准备

## 目的

在 GF验收01 上验证 **qax 八模块**（diag/boot/bind/ui/tween/input/signal/audio）与 **M4.2 生成物**
（内联 QAX + FD-0001 解析链）在真实客户端能否加载/运行，同时验证宿主
`assets:scripts variables` 写入的脚本变量（f7/f8）能被真机 `GetParam` 读到。

## 地图状态（写盘后、试玩前）

- 地图 1073741847；sha256 **9eaf69de…**（Save_Level 与 Temp 同 sha）。
  快照：`raw/testbed-before-playtest.gil`。
- 客户端控件：容器组 1073742502 / 容器节点 1073742503（脚本宿主）/
  文本框 probe_text 1073742504 / 图片 smoke_bar 1073742505（无素材，画面可能不可见）。
- 脚本（f50）：probe 1073741825、qax-smoke 1073741826（60,432B）、hud 1073741827（64,202B）。
- 挂载（f74）：host 1073742503 ← **qax-smoke、hud**；probe 已卸下（避免其 OnStart 写
  probe_text="PROBE-1" 与冒烟文本冲突）。
- 脚本变量：qax-smoke 有 `probe_text = 1073742504`（kind=3 客户端控件ID；宿主 variables set 写入）。

## 冒烟脚本

- 源：`raw/qax-smoke.lua`（sha256 `9fadc334…`）；生成物在 `.scratch/qax-m42-smoke/`
  （`smoke_body.lua` + `build_smoke.mjs`，内联运行时来自 gf 仓库 `qianxing/lua/build.mjs`）。
- 覆盖：bind.child/find/param/by_prefab/runtime_id/by_id；ui.set_text/get_text/set_visible/
  set_active/fill（文本框负路径 + smoke_bar 图片路径）；tween.play/sequence/cancel；input.on_cursor/on_key；
  signal.on_server + 未知信号 send；audio.play(0) 负路径；OnUpdate 第 1/60 帧；全生命周期。
- 日志锚点：`[qax-smoke] … ok=1` 与 `[qax] module=… op=… ok=…`。

## 结果（2026-12-04 16:03 试玩，日志 `raw/smoke-2026-12-04_16-03-08.gia`，sha256 4564375d…）

**结论：qax 八模块在真机全部按契约执行；M4.2 生成物（64KB hud.lua）能加载并跑完生命周期。**

| 锚点 | 实测 | 判读 |
|---|---|---|
| 生命周期 OnInit→OnEnable→OnStart→OnUpdate→OnDisable→OnDestroy | 全部出现，ticks=6798 | ✅ |
| OnInit.root | id=1 prefabIndex=1073742503 name=容器节点 | ✅ script.object = 容器节点 |
| bind.child / find | ok=1；id=2 prefabIndex=1073742504 name=probe_text | ✅ 名字与路径命中 |
| **bind.param** | **ok=1 v=1073742504** | ✅ 宿主写入的 f7/f8 变量被真机 GetParam 读到 |
| bind.by_prefab | ok=1 → id=2 / 1073742504 | ✅ GetParam→prefabIndex→子树遍历 |
| bind.runtime_id / by_id | v=2；GetClientUIControl(2)=同控件 | ✅ FD-0001 正路径 |
| ui.set_text / get_text | ok=1；v=`QAX SMOKE` | ✅ control.text 字段 |
| ui.set_visible / set_active | ok=1 | ✅ |
| ui.fill(textbox) | ok=0 `control has no SetFillHorizontal (not an image control?)` | ✅ 预期负路径，err 可读 |
| tween.play / sequence / sequence.callback | ok=1 / ok=1 / 回调实跑 | ✅ |
| input.on_cursor(textbox) | ok=0 `missing AddCursorEventListener method` | ⚠ 文本控件无光标事件方法（光标事件属 CursorEventArea）；边界已记录 |
| bind.child(smoke_bar) | ok=1 id=3 prefabIndex=1073742505 | ✅ CLI 新建图片控件可解析 |
| **ui.fill(smoke_bar, "h", 0.4)** | **ok=1** | ✅ SetFill* 一次性方法在真机可用 |
| tween.fillAmount(smoke_bar) | ok=1 | ✅ |
| input.on_key(容器) | ok=1 | ✅ 注册成功；本次未按 E（keyFired=false） |
| signal.on_server | ok=1 name=smoke_ping | ✅ |
| signal.send(未知名) | ok=1 | ⚠ ServerSignal 未拒绝未知名（接受并发送） |
| audio.play(0) | ok=1 instance=0 | ⚠ PlayAudio2D(0) 不失败，返回实例 0 |
| hud.lua（64,202B 生成物） | 生命周期正常；14 个 demo 控件名未命中（预期）；key/score_changed 注册成功 | ✅ 64KB 脚本可加载运行 |
| 清理（OnDestroy） | input.clear removed=1/0；tween.cancel_all killed=0；audio.stop_all instances=1/0 | ✅ 无泄漏报错 |

**画面（用户实测截图）**：smoke_bar 的图片素材可见（右侧星形）；文本框文字不可见 —— 根因是
文本框位置在设计里为空（semantic geometry 无 position）。
- 修法①（GIL，需重载地图才生效）：`assets:ui update 1073742504 --position 900,300 --size 320,64`。
- 修法②（**Lua-only，试玩不用重载**）：脚本在 OnStart 用 `TEXT.anchoredPositionX/Y = bar 位置左移 320`
  （越界时钳到安全区）重定位，并显式设白字/黑描边/半透明底。脚本 sha256 `1b6037c5…`（61,900B），
  已 `assets:scripts update` 同步 f50 f5 + external + Temp；当前地图 sha256 随脚本更新变化（`update` 会同步）。
- 语法：只改 Lua 源码（f50 f5 / external_lua_file / Temp）不需要重载地图；**改 GIL 结构（控件位置/挂载/变量）
  需要重载**（编辑器内存不感知盘外写入）。
- client-* 控件的 `--text/--color/--font-size` 当前宿主 CLI fail-closed（"client-* 控件文本由容器模板定义，当前 CLI 不可写"）。

### 16:25 诊断（日志 `2026-12-04_16-25-15_3609_110170759.gia`，sha256 `ded9ab5c…`）

- **文字可见性已解决**：`ui.text_state` 读出 font=30 / size=400x80 / color=0xFF000000（黑）/
  bg=0xFF00FF00（绿）/ halign=Middle / valign=Middle / adaptive=false；用户截图是绿底黑字 `QAX OK`。
  根因是之前没设 rect 尺寸/对齐，且 `text` 写在控件激活前；现在全部在 Lua 里按「激活→尺寸→样式→文本」顺序写。
- **按键：`input.on_key` 注册都 ok=1，但零回调**（keyFired=false）。用户按的是 **E**；
  平台交互键是 `KeyboardInteractKey` = **F**（宿主 lua-2d-ui-game-build/references/03-input.md 实证）。
- **角色不动的新线索**：官方 §24 `ClientUIContainerControl.disableKeyEventPassthrough`
  （"是否屏蔽按键事件穿透"）——宿主文档里 2D Lua 游戏正是用它阻止 WASD 漏到 3D。
  下一轮脚本会读该值并置 false（日志 `container.flags` / `container.flags.after`），
  同时在容器+文本框注册 InteractKey/MoveForward/MoveLeft 监听并**返回 false（不吞键）**。

### 16:18 复核（日志 `2026-12-04_16-18-42_3608_110170759.gia`，sha256 `d7d55371…`）

- `ui.text_style ok=1`、`ui.reposition.text ok=1 x=300 y=30.0`、`ui.reposition.readback ok=1 bx=300.0 by=30.0`
  —— 运行时重定位生效；用户截图里能看到文本框的**深色底框**（bgColor 生效、控件已到可见位置）。
- **文字仍不可见**。`text` 字段读写都成功（`ui.get_text v=QAX SMOKE`），但画面无字形。
  下一轮诊断（Lua-only，已热更）：先把控件设 visible/active，再逐项写
  sizeDelta=400x80 / fontSize=30 / 对齐 Middle / **亮绿底 + 黑字** / 关自适应，并回读
  `ui.text_state`（font/size/color/align/adaptive）定位是属性没写进去还是渲染不更新。

## 读取日志

```bash
cd E:/h/genshin-ts
node scripts/py.mjs .agents/skills/debug-log-investigator/scripts/gia_log_query.py <新.gia> prepare --out .gsts/evidence/qax-m43
node scripts/py.mjs .agents/skills/debug-log-investigator/scripts/gia_log_query.py <新.gia> text --out .gsts/evidence/qax-m43 --channel f23 --contains "qax"
```

## 试玩步骤（一次）

1. 编辑器里**重新打开/重新加载**地图 1073741847（不要先保存旧内存状态，会把盘外写入覆盖）。
2. 试玩：文本框应变 `QAX SMOKE` → 字号放大 → `QAX OK`；按 E 应变 `QAX KEY`。
3. 退出试玩，读最新 .gia。
