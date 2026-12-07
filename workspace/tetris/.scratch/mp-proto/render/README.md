# T1 本地渲染原型（1 盘 2 活动块）

**视觉基准 = 现网出图** `docs/shots/dual-audit/pc-16-9-coop.png`（单人 `pc-16-9-ai.png` 同族）：
浅底 + 白色棋面 + 浅蓝细网格 + 青色外框 + 顶部标题 + 底部键位行 + 右侧「下一个」列。
本原型**照抄**这套视觉，只加三处本轮要验的东西：玩家盘 12 列（2 对）、同盘 2 个活动块（对色描边 + P12/P35 标签）、盘下一排「对单元」面板。

## 颜色/几何的出处（不许自己调色）

| 用途 | 值 | 出处 |
|---|---|---|
| 棋面空格 | `C(255,252,253,255)` | config.lua:193 `COL_EMPTY` |
| 背景 / 网格线 / 外框 | `#E8F9FF` / `#D2F1FC` / `#3E92B0` | config.lua:534 `STYLE_A.modeTheme.coop` |
| 七种方块色 | 青/黄/紫/绿/红/蓝/橙 | config.lua:194–200 |
| 垃圾行灰 | `C(255,146,158,178)` | config.lua:202 `COL_GRAY` |
| 格距 | `PITCH = CELL + GAP`，`CELL=28 GAP=2` | config.lua:17–18 + view_board.lua |
| 格心 | `(col-4.5)*PITCH` / `(9.5-row)*PITCH` | view_board.lua 头注释 |

**已知偏差（必须记住）**：本原型固定 **S=1.10**（CELL=30/PITCH=33）；现网 pc-16-9 用 `S=min(W/1280,H/720)=1.25`（CELL=35/PITCH=37）。
原因：1.25 时 20 行高 740px，再加顶部标题与底部键位行后画布已满，**容不下「盘下对单元行」**。
⇒ 这条偏差本身就是 T2 要裁决的问题（§10 暂缓 A 宽度公式 +2/对、D 面板最小尺寸）。

## 运行

```bash
cd E:/h/genshin-ts/workspace/tetris
QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node .scratch/mp-proto/render/shot.mjs      # 4 张
QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node .scratch/mp-proto/render/shot.mjs c    # 单场景
```

产物：`docs/shots/t1-mp/{a-collide,b-stand,c-clear,d-skill}.png`（1600×900，pc-16-9）。

| 文件 | 场景 | 图里的东西 |
|---|---|---|
| col-collide.png | R1 空中互撞 | P35 左移 1 格后被 P12 挡住；接触格红色高亮 + 盘内红徽章「挡住·碰撞」；标注 SFX 20004 |
| stand-leg.png | R1+R2 垫脚石 | P35 踩在 P12 的 I 条上，`canLock=false`；接触格高亮 + 徽章「踩住·等让位」；面板「等队友让位」 |
| clear-rows.png | R3 消行下移 | 消 2 行；P35 y=10→12；P12 充能 **23/40** |
| skill-clear2.png | 技能删最底 2 行 + 全控 | 40 充能清零、底部 2 个有内容行被删；P12「全控中」绿环；P35 23/40 |
| width-i.png | 宽度样例（I 4 宽） | 两条横 I 占 8 列，中间剩 4 列 |
| width-o.png | 宽度样例（O 2 宽） | 两个 O 分居两侧，中间剩 8 列 |
| width-tl.png | 宽度样例（T/L 3 宽） | 两块 3 宽并排后中间**只剩 2 列** ⇒ +2/对 是否够，这条图就是证据 |

版面口径（用户 2026-12-06 定）：**玩家盘在左、AI 盘在右**（与现网 AI 对抗同序）；左上计分区（得分/消行/等级/已填 + 最高 + 下一个预览）；顶部标题 + 场景说明 + 音效标注；底部键位行。

## 证明 / 没证明

**证明（L2 渲染层）**：在**现网视觉体系**里，12 列玩家盘 + 2 个活动块 + 对色标签 + 盘下对单元行能同屏放下；
文字全部 `fits=true`（出图脚本内置审计）；duo.lua 的规则输出（互撞停住、垫脚石悬停、消行下移量、技能删行）与画面一致。

**没证明**：① 不是 main.lua 的真实控件树（背景云纹/星星装饰、左右角按钮省略）；② 对单元技能图标用的是现网**图元词汇**（ring 100006 + fourstar 100004 + 20 颗进度点，同 view_skill M.DOTS=20），不是官方 Q 图标那套四叉树拟合数据；③ 未验手机画布（T2）；④ 未验网络；⑤ 音效只在图上标注 id，没有真发声（静态图）。

## 踩过的坑

1. `createStudio()` 后直接 playStart 拿到的是**工程默认演示场景**；补丁后的工程必须 `exportData('save')` → 解码 → `createStudio(saveObj,{workspacePath})` 重开。
2. 模板 guid 在 `selectAsset('client-control-template')` 之后的 `get().root.children`；`get().templates` 是 undefined。
3. 脚本宿主 root = **script.object**。
4. `SetAnchoredPosition` 原点在**画布中心 + y 向上**；按左上原点写会整屏偏移。
5. 文本框高 ≥ `fontSize*1.45+4`，否则 `fits=false` → 引擎整条不画；出图脚本自带审计。
6. **注入模块命名**：场景文件自己有 file-local `DUO`，注入若也叫 `DUO` 会被遮蔽成 nil（表现为出图只剩 7 个节点）→ 注入名用全局 `MP_DUO`。
7. 引擎字体 `⇒` 是豆腐块，用 `→`；块标签放块顶会撞盘名，放块底稳。


---

## 附：2–8 人 × 合作/对抗 版面矩阵（`shot-layout.mjs` + `mp_layout.lua`）

```bash
QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node .scratch/mp-proto/render/shot-layout.mjs
```

产物 `docs/shots/t1-mp/{c2,c3,c4,c6,c8}-coop-*p.png`、`p{2,4,8}-pvp-*.png`、`m{4,8}-*.png`。

**几何（脚本内自动夹紧，保证 20 行 + 头部 + 技能按钮行都塞得下）**

| 画布 | 视图缩放 | 每格边长 | 20 行高 | 16 列玩家盘宽 | AI 盘宽 |
|---|---|---|---|---|---|
| 1600×900（PC） | 1.25 → 封顶后 34 的格距 | **32 px** | 680 | 544 | 340 |
| 1280×720（最窄手机） | 1.00 | **23 px** | 500 | 400 | 250 |
| 2400×1080（大手机） | 1.50 | **41 px** | 860 | 688 | 430 |

⇒ 8 人 4 对时，**最窄手机上每格只有 23px**（现网手机单机是 28px），这是 §10 暂缓 A「+2/对 是否够」的直接证据。

**技能按钮**：自己那一对 = 大圆盘（46px，绿环 + 名字 + Lv · 充能% + Z 键帽），别人的 = 小圆环（28px，只有名字），按用户 2026-12-06 裁决简化并与名字牌合并。
**仍是占位**：圆盘本体还没接 `view_skill`（它是 `M.new{...}:zone(opts)` 出节点，正式版直接替换 `btn()`）。

---

## 附二：真模块拼装出图（2026-12-07 新建，多人三轮共用）

`mp_final.lua` 是把 config / view_layers / view_kit / view_skill / platform / render **整份手抄**进一个
4071 行文件再手画一屏。复制一次还行，本轮三张任务卡（表现层特效 / 名字牌 / 结算）各要一套就必然漂。

现在改成**拼装**：

| 文件 | 作用 |
|---|---|
| `assemble.mjs` | 把 `lua/tetris/*.lua` 的真模块包成 `local NAME = (function() … end)()` 拼进一个可注入脚本；带 A1–A4 守卫（依赖存在 / 以 `return X` 结尾 / 无 `require` / 场景不重复声明依赖名） |
| `shot-lib.mjs` | studio 装配 → `playStart` → 步进 N 帧 → 快照 → PNG；打印 nodes 数与 `fits=false` 清单 |
| `mp_common.lua` | 对局屏共享件（背景/两盘/网格/方块/HUD/胶囊/键位行），**中心原点 y 向上**（与 view_* 同口径） |

用法（照 `shot-fx.mjs` 抄）：

```js
await runShots({
  scriptName: 'mp_fx',
  deps: ['CFG', 'LAY', 'KIT', 'FX', 'COMMON', 'PLT', 'RND'],   // 内联顺序即 upvalue 顺序
  sceneFile: 'mp_fx.lua',
  outDir: 'docs/shots/t2-mp',
  matrix: [['clear', 'pc-16-9', 'fx-clear'], …],
})
```

场景文件（`mp_*.lua`）里直接用这些名字，**不要再 `local` 同名变量**（会遮蔽成 nil，见坑 #6）。
坐标：画布中心 (0,0)、y 向上；棋盘几何走 `mp_common.layout()` + `view_fx.cellCenter()`。

**并行约定**（多张卡同时出图时）：各自新建 `mp_xxx.lua` + `shot-xxx.mjs`，
不改 `mp_common.lua` / `shot-lib.mjs` / `assemble.mjs`；需要额外 helper 就写在自己的场景文件里。
