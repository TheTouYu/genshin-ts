# T1 本地渲染原型（1 盘 2 活动块）

独立场景：**不挂 lua/main.lua、不 require lua/tetris/**，只跑 .scratch/mp-proto/duo.lua 的规则，
再用**模拟器真实渲染器**（studio 的 renderPaintPng）出图。

```bash
cd E:/h/genshin-ts/workspace/tetris
QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node .scratch/mp-proto/render/shot.mjs      # 4 张
QXQY_SIMULATOR='H:/@home/h/miliastra-beyond-simulator' node .scratch/mp-proto/render/shot.mjs c    # 单场景
```

产物：docs/shots/t1-mp/{a-collide,b-stand,c-clear,d-skill}.png（1600×900，pc-16-9）。

| 场景 | 验什么 | 图里的事实 |
|---|---|---|
| a-collide | R1 活动块空中互撞 | P35 左移 2 格后被 P12 挡住，两块体积不重叠 |
| b-stand | R1+R2 垫脚石 | P35 落到 P12 的 I 条上停住；canLock=false → 面板显示「等队友让位」，块体半透明 |
| c-clear | R3 消行下移 + 充能归属 | P12 补满 2 行 → 消 2 行；P35 从 y=10 下移到 y=12；P12 充能 23/40（2 消=22+落块 1） |
| d-skill | 技能删最底 2 行 + 全控 | P12 消耗 40 充能，底部 2 个有内容行被删、上方整体下移；面板显示「全控中」，P35 充能 23/40 不变 |

## 这个原型证明了什么 / 没证明什么

**证明（L2 渲染层，模拟器真实渲染器出图 + 文字拟合审计 fits 全 true）**
- 12 列玩家盘 + 两块活动块 + 对色 P 标签 + 盘下「对单元」面板能同屏放下，不裁字不溢出；
- duo.lua 的规则输出（互撞停住 / 垫脚石悬停 / 消行下移量 / 技能删行）能被直接画出来，规则与画面一致。

**没证明**
- 不是 lua/main.lua 的真实控件树：色板、字号、模板尺寸是原型近似（正式接主线要换回 config.lua 真源色）；
- 充能环用 12 个刻度块近似（正式版该用 fillType 径向填充），只够看「有没有、够不够大」；
- 没验手机画布（mobile-16-9 / mobile-2400-1080）——那是 T2 的活；
- 没验真实网络/多客户端（模拟器不具备）。

## 踩过的坑（都当场修了）
1. `createStudio()` 直接 playStart 拿到的是**工程默认演示场景**，补丁后的工程要先 `exportData('save')` 再 `createStudio(save)` 重开。
2. 模板 guid 要从 `selectAsset('client-control-template')` 后的 `get().root.children` 取，`get().templates` 是 undefined。
3. 脚本宿主 root = `script.object`（不是 game.GetScriptControl）。
4. `SetAnchoredPosition` 的原点是**画布中心**、y 向上；按左上原点写会整屏偏移（首版出图内容全挤到右边）。
5. 文本框高必须 ≥ `fontSize*1.45+4`，否则 fits=false → 引擎整条一个字都不画；出图脚本自带这条审计。
6. 引擎字体里 `⇒` 是豆腐块，用 `→`。
