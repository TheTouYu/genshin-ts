# docs/shots/t2-mp —— 多人三轮出图（2026-12-07）

> **风格草案，不是真机。** 全部由 `lua/tetris/` 的**真模块**拼装后在模拟器里渲染出来
> （不是手搓的近似图）：拼装器 `.scratch/mp-proto/render/assemble.mjs`，
> 场景 `mp_{fx,pair,settle,fxrun,lobby2}.lua`，出图脚本 `shot-{fx,pair,settle,fxrun,lobby2}.mjs`。
> 生成源 = 仓库工作树，**不是** `tetris.save.json` 里的 main.lua 运行态。

## 画布与命令（三件事：画布 / 版本 / 谁生成）

| 图 | 画布 | 生成命令 | 生成者 |
|---|---|---|---|
| `fx-{clear,collide,skill}.png` | 1600×900（pc-16-9） | `node .scratch/mp-proto/render/shot-fx.mjs` | lead（task-1） |
| `pair-names.png` / `spectator.png` | 1600×900（pc-16-9） | `node .scratch/mp-proto/render/shot-pair.mjs` | pair-ui（task-2） |
| `settle-{a-rank,b-winner,c-pvp}.png` | 1600×900（pc-16-9） | `node .scratch/mp-proto/render/shot-settle.mjs` | settle-ui（task-3）；2026-12-07 操作带轮重出 |
| `lobby-{1-vote,2-seat,3-ready,4-count}.png` | 1600×900（pc-16-9） | `node .scratch/mp-proto/render/shot-lobby2.mjs` | lobby-view（task-A） |
| `fxrun-{baseline,clear-peak,clear-fade,clear-end,collide,aura}.png` | 1600×900（pc-16-9） | `node .scratch/mp-proto/render/shot-fxrun.mjs` | fx-wire（task-B） |

## 每张图看什么

| 图 | 场景 | 要验的东西 | 真源模块 |
|---|---|---|---|
| fx-clear | 底部两整行被消 | 整行**闪白**（白带 alpha 0.80）+ 上下**描金亮边**（THEME.gold）；上面残堆不跟着亮 | `view_fx.clear` |
| fx-collide | P12 的 T 与 P34 的 S 贴在一起 | 接触的两格闪白 + 白环 + 接触面**冲击星**（不许红）；轻抖是运动效果，静态图看不出来 | `view_fx.collide / shake` |
| fx-skill | 小草神释放瞬间 | 主题绿**光环外扩** + 四片叶子 + 压在格子下的淡底光；顶部播报条 | `view_fx.aura` |
| pair-names | 4 人 2 对 | 左侧竖排**名字牌**（P12/P34 + ★旋转手/▲行动手）、盘下缘**对单元**（充能中 / 托住）、方块上同色 P12/P34 小字 | `view_pair.*` |
| spectator | 3 人，1 人观战 | 右上**观战中·1 人**徽章；底部只写「只能看，不能操作」，**没有键位提示** | `view_pair.spectator` |
| settle-a-rank | 合作 2 对，P34 顶死 | A 版式：四行排行榜（对色条 + P12 + 两名玩家 + 分值 + 消行），第 1 名**描金边**，顶死红字，AI 盘一行 + 背锅行 | `view_settle.settleMP{layout='rank'}` |
| settle-b-winner | 同一局 | B 版式：胜方大字（44 号、描金，= 单机结算标题字号）+ 副标 + 各对**奶油淡底胶囊** + 顶死备注 | `...{layout='winner'}` |
| settle-c-pvp | 8 人 4v4 | A 版式对抗形态：蓝队/红队分段（各 2 对）+ 胜方 + 总分对比；**行内无队伍色描边**（用户 12-07 裁决：不要红框） | 同上 |

**结算操作带（2026-12-07 用户裁决「要」）**：三张 settle 图在卡底之下多两颗胶囊
「[R] 再来一局 / [V] 回主页」——卡底 8px 净距、热区在 touch 层（视觉 +12）、主键填充取
`MODE_THEME[mode].frame`（不用 accent：合作 accent 亮度 202，白字看不见）。判据见
`tests-lua/view_settle_mp_test.lua` ⑫ 段 O1–O19。

**大厅四屏（task-A，`view_lobby.lua`）**：VOTE 两张模式卡+票数条+15s / SEAT 4 对×2 槽（★旋转手
▲行动手）+空位+自己高亮 / READY 每对就绪徽章+计数 / COUNT 3 秒大字；四屏共用 960×560 奶油卡，
模块节点 46/74·80/60/21（≤130 预算）；文案 `config.COPY.lobby` 44 键单源。

结算页风格口径（用户 2026-12-07 裁决）：**与全局一致 + 灵动可爱简洁** —— 奶油卡面 / 描金线 / 墨字，
不出现满色块"贴纸感"；队伍色只用于小标题底色与 8px 色条；**顶死行不再有红框**（红字保留）。

## 几何口径（三张图共用）

- 画布中心 = (0,0)，**y 向上**（与 view_* 同口径）；棋盘格心 = `(col+0.5−cols/2)·pitch`，
  `(rows/2−row−0.5)·pitch`。
- **PITCH = 34 / CELL = 31**（1600×900：viewScale=1.25，top/band 按 S 缩放后
  `maxPitch = (900−55−165)/20 = 34`）。
  ⚠ 与上一轮 `mp_final.lua` 的 **36/33 差 2px/列**：那份没有把 top/band 乘 S。
  本轮三张卡统一走 `mp_common.lua`（top/band 也缩放，更接近 main.lua 的真实布局），
  所以**跨轮比图时先看这条**，别把 24px 的盘宽差当成 bug。

## 已知未证

- 真机（L3）都没跑；半透明遮罩 / ring 弧 / fourstar 图元在小尺寸上的观感只有模拟器证据。
- 手机画布（mobile-16-9 / 2400×1080）本轮没出；对单元面板的窄屏压缩（v7 §5.5）也没出。
- pair-names / spectator 整屏 443 / 449 节点，略高于「真机约 430 实例」的经验线，
  大头在 `view_skill.zone()` 的官方 Q 图标拟合约 100 个节点，不在 view_pair 本身（它只占 38）。

## 附：task-B「描述贴片时间窗调度器」逐帧证明（`fxrun-*.png`，2026-12-07）

| 图 | 画布 | 生成命令 | 生成者 |
|---|---|---|---|
| `lobby3-{vote,seat}-{normal,hover,press,focus}.png` + `lobby3-seat-randhover` + `lobby3-ready-focus`（10 张） | 1600×900（pc-16-9） | `QXQY_SIMULATOR='<simRoot>' node .scratch/mp-proto/render/shot-lobby3.mjs` | T10c（shot-lobby3，2026-12-08） |
| `fxrun-{baseline,clear-peak,clear-fade,clear-end,collide,aura}.png` | 1600×900（pc-16-9） | `QXQY_SIMULATOR='<simRoot>' node .scratch/mp-proto/render/shot-fxrun.mjs` | fx-wire（task-B） |

这一组证明的不是"画得对不对"，而是 **view_fx → core_fx_run → render 的接线**：
`core_fx_run`（真模块）每帧调 `view_fx` 产描述、由 `render.spawn/despawn` 落控件；
矩阵项用 steps 控帧（1/30 s 一帧）。场景 `mp_fxrun.lua`（SPEC=base|run）每帧打印
`FX_RUN t=… active=… spawned=… despawned=… nodes=… base=…`，probe 断言「结束帧 nodes==base」= 无泄漏。

| 图 | 帧 / 窗口内部时间 | 要验的东西 |
|---|---|---|
| fxrun-baseline | steps=2（t=0.067，触发前） | 同屏静态基线：RD.live()=144（场景 nodes=151） |
| fxrun-clear-peak | steps=5（t=0.167，窗口 t≈0.067） | 消 2 行闪白：控件 144→150（+6 = 2 行 × 3 节点），包络在峰值 |
| fxrun-clear-fade | steps=9（t=0.300，窗口 t≈0.200） | 同一窗口衰减中：控件仍 150（key 集恒定、**不重建**），只有颜色变淡 |
| fxrun-clear-end | steps=12（t=0.400，窗口 t≈0.300 ≥ DUR 0.28） | 本帧 despawn=1、active=0、控件回 144；**与 baseline PNG 逐像素相同** |
| fxrun-collide | steps=15（t=0.500，collide 窗口 t≈0.033） | 接触两格闪白 + 环 + 冲击星：144→149（+5） |
| fxrun-aura | steps=30（t=1.000，aura 窗口 t≈0.133） | 技能光环：144→150（+6），环随 t 外扩 |

逐像素核对（对比 baseline，通道差阈值 8）：clear-peak 只变 y∈[721,790]（第 18/19 行 + 描金边）、
x∈[377,795]；clear-fade 同区域、最大通道差 156→111（**数值**证明"衰减中"）；clear-end **0 像素差**；
collide 只变 y∈[653,688] / x∈[484,552]（= 两接触格）；aura 是半径约 178px 的圆域。
复跑两次 PNG sha256 完全一致（出图链路确定性）。

未证：真机 L3 的帧率/实例上限；`main.lua` 尚未接线（本卡只交调度层 + 出图证明）。

## 附二：2026-12-07 第四波（用户看图反馈后的修正，全部图重出）

命令（同一套 assemble + shot-lib，逐张可复跑；均 1600×900 pc-16-9）：
```bash
QXQY_SIMULATOR='<simRoot>' node .scratch/mp-proto/render/shot-lobby2.mjs
QXQY_SIMULATOR='<simRoot>' node .scratch/mp-proto/render/shot-pair.mjs
QXQY_SIMULATOR='<simRoot>' node .scratch/mp-proto/render/shot-fxrun.mjs
```

| 反馈 | 修法 | 重出的图 |
|---|---|---|
| 图一「多余线条」 | 模式卡 rrect 漏了 px()（卡 1×、内容 1.25×）⇒ 卡片内容溢出。已补齐缩放 | lobby-1-vote |
| 「票数条前景/背景对比要清晰」 | 轨道改中性灰蓝（卡色混 textDim 0.30），填充保持模式对色 | lobby-1-vote |
| 「拖住时那个圆圈好土好丑，不要常驻特效」 | view_pair.pieceTag 删除 halo 描边；接触改 view_fx.collide + shake + 音效 | pair-names / spectator |
| 「不要用白色背景挡住背后方块」 | 文字节点统一 bg=0（模板 stext 缺省白底） | 全部 t2-mp 图 |
| 顶栏盘名标签不要、四个按钮不许重叠 | mp_common.topBar 去掉两条盘名，四个按钮重排 | pair-names / spectator / fx-* / fxrun-* / settle-* |

回归判据：`view_lobby_test` **131 断言**（⑨ 组：卡内内容不出卡 / 内容与卡同中线 / 卡随画布缩放 / 文字 bg=0；
⑩ 组：T10c 热区几何 / 三态数值门槛 / 选中描边 / hitId 词表）、
`scr_lobby_test` **70 断言**（⑨ 组：点击分发 / 随机分配 / 三态 / hitId 对拍）、
`view_pair_test` 84 断言（⑤b：被托住不再画常驻描边、小字透明底）。