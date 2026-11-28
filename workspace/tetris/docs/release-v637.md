# 上线版 v6.37：只留纳西妲、接管加长、技能区重做（2026-11-27）

> @status: active
> updated: 2026-11-28
> 证据范围：Lupa 无头单测（Lua 5.3）、Win11 上直连 studio 跑完全部模拟器用例、模拟器出图逐屏；真机尚未验证。
> 部署状态：**2026-11-28 16:57 已写入地图 1073741834（用户授权「写」）**，Save / Temp / 外置文件三处独立回读一致，`gil-guard` PASS；等用户真机验收。

## 用户裁决（2026-11-27）

| # | 裁决 | 落点 |
|---|---|---|
| 1 | 新战斗设计不动，先把当前版本上线 | 另起仓库（见记忆 D23） |
| 2 | 刻晴 / 甘雨 / 少女标「敬请期待」，本版不可解锁上场 | `skills.lua NUM.COMING_SOON`；角色页三处 + 说明页 |
| 3 | 纳西妲接管三档 10 / 15 / 20 秒，冷却 18 秒 | `skills.lua NAHIDA.TAKE_DUR`、`CD.nahida` |
| 4 | 保留「接管中按任意键立刻交还」，交还时名条与倒计时一起清 | `main.lua playerTouched` |
| 5 | 技能区照官方原版 E/Q 样式（用户给了三张参考图） | 新模块 `view_skill.lua` + `main.lua @region skill-zone` |
| 6 | 帧率探针关掉 | `config.lua NUM.FPS_PROBE=false` |
| 7 | 上线步骤：写进真机地图供验收（写前单独授权），发布由用户自己做 | 部署脚本 `deploy-v637.mjs` |

## 改了什么

- **三人锁死**：`skills.M.tryUnlock` 与 `core_roster.C.tryUnlock` 最前面拦成 `false, 'coming-soon'`，调试键 Key30 走同一条路所以也解不开。角色页左列副标、中栏右上角角标（7 个常驻节点靠 visible 开关）、「解锁」页签都写「敬请期待」，三人的技能介绍保留当预告；说明页键位行只留「Z 纳西妲技能」。
- **接管数值**：Lv1 实得 10.5 秒（10 + 净善摄受明论 0.5），模拟器日志 `skill ai start … dur=10.5`。
- **交还**：`playerTouched` 清 `FN.SK.take`，状态行立刻回到 CD，之后不再出 `skill ai end`。
- **技能区**（对局屏右下角）：展示行（头像 / 纳西妲 / Lv / 状态条 / 状态行）+ 圆形技能键 + 键位徽标 Z。就绪 = 发光 + 四角星；冷却 = 暗圆 + 大数字 + 外圈 12 格刻度；代打 = 深绿 + 剩余秒数。PC 与手机都显示，鼠标 / 触屏可点，键盘 Z 照常。接管期间不再出棋盘下沿的名卡（手机上它压住「缓降 / 锁定」）。
- 顺手修的两处：角色页中栏副标在最后一个词中间折行（PC 与手机都有）⇒ 状态段单独成行；中栏页脚字色几乎看不见 ⇒ 改角色深色。

## 两条真机限制决定的画法

1. 真机对 `imageColor` 的 A 通道不可靠（`config.lua` v5.42 记录）⇒ 发光用三圈不透明预混色同心圆，不叠半透明。
2. 图元只有圆 / 矩形 / 三角 / 四角星 / 五角星 / 圆环，填充只有直线方向 ⇒ 画不了时钟扇形，冷却改外圈 12 格刻度。

## 验证

| 层 | 手段 | 结果 |
|---|---|---|
| L0 无头单测 | Lupa Lua 5.3 跑 `tests-lua/*_test.lua`（`run_tests.py`） | **34/35**；唯一红 `tpl_contract_test` T2 是 `io.popen('ls')` 的环境红（改码前同红） |
| L1 模拟器用例 | Win11 直连 studio 跑 `tests/*.json`（`runner-win.mjs`，与 `qxqy/runner.mjs` 同判定） | **89/89**（400 秒）。改码前基线 77/86：7 条 bg-cover 的陈旧锚、58/73 的过期读数、62 的时间窗都按现状更新；新增 88（交还）/ 89（PC 技能区）/ 90（手机技能区） |
| L2 出图 | `pc-16-9` / `mobile-16-9` / `pc-21-9` / `mobile-4-3` / `mobile-2400-1080`，三态 | 角色页（纳西妲 / 刻晴解锁页签）、说明页、对局屏技能区逐字看过；名字框 60 宽裁掉「妲」已修 |
| 合格按钮四读数 | `ctl dump` / 三态色与位移 / 点击施放 / 音效 | `ctl skill.skBtnHit px=1412 py=178 w=132 h=132`（PC）、`px=1160 py=110 w=128 h=128`（1280×720）；hover y+4 色 `0xFFACF07A`、press y-2 色 `0xFF76BE50`；点击 → `skill ai start`；在场实例 PC 256 / 手机 252（上限 430） |
| L3 真机 | — | **未做**。半透明、圆环图元粗细、四角星图标、热区命中都要真机确认 |

Win11 上的工具都在 `workspace/tetris/.scratch/lead/release-v637/`（未入库）：`sync-save.mjs`（按 build.mjs 的注入规则同步存档）、`runner-win.mjs`、`shot.mjs`、`run_tests.py`、`deploy-v637.mjs`。

## 部署（2026-11-28 16:57 写入）

- 版本戳 `v6.37 · 11-27 14:07 4f5be215`，模块指纹 `0fb60684`，41 个 Lua 文件。（模拟器存档里的戳是同一份源码在 `97921d04` 时刻的，指纹相同。）
- 与前两次部署的差别：本版**新增脚本** `tetris_view_skill`（`lua/tetris/view_skill.lua`）⇒ 候选链多一步 `assets:scripts register`，登记数 42 → 43，新条目 guid 1073741867、路径 `default_import_file/lua/tetris/view_skill.lua`。
- 11-27 准备的候选作废：11-28 16:52 引擎把地图重新序列化了一次（大小、42 条登记的源码、挂载、各字段长度逐项相同，只有整体 SHA 变）⇒ 在新基线上重备候选。
- 写入前：Save 与 Temp 同为 `aa2c3790…`；写入 9 步（8 条 update + 1 条 register），每步 CLI 自带「源文件中途变过就中止」。
- 写入后独立回读：Save_Level / Temp / 候选同 SHA `af4a0fc1…`（1,621,071 B）；43 条登记每条外置文件与内嵌源码逐字节一致；挂载仍是 5 处；`gil-guard.py <图> --temp <Temp>` PASS；外置 `main_2.lua` 头部 `BUILD_TAG = 'v6.37 · 11-27 14:07 4f5be215'`、`MODULE_FP = '0fb60684'`、`MODULE_N = '41'`。
- 备份与候选：`C:/Users/Administrator/Documents/GenshinTS-backups/tetris-v637-20261128/`（`before/` 是写入前的图，`manifest.json` 记 SHA；11-27 的 `tetris-v637-20261127/` 是更早一份内容相同的备份）。回滚须重新确认。
- 写入时 `BeyondEditor` 与游戏进程都在运行；地图刚在 16:52 被写过一次。**若编辑器当时仍开着这张地图，离开地图时会把内存里的旧版写回**——进游戏若看到旧版本戳，先切出地图再进，仍是旧版就重新部署。
- 真机验收看三行日志：`build v6.37 · 11-27 14:07 4f5be215 fp=0fb60684 modules=41`、`module ok view_skill`、`v6 skill zone assembled`；点技能键后 `skill zone state=take`。

## 未做 / 待确认

- 真机验收（PC + 手机）：技能区位置与大小、发光与刻度的观感、点击命中、接管 10.5 秒与交还、三人「敬请期待」。
- 效果图 v2 的位置（PC (612,-272) ⌀104、手机 (520,-250) ⌀100）是常量，可在 `view_skill.lua M.GEO` 一处调。
- `device-package/` 的 GIA 与 `inject-*.lua` 没有重建（用户选择只写地图、不重导 GIA）。
- 长期任务档案（`docs/longtask/*`）本轮未更新：这些文件有并行会话的未提交改动。
