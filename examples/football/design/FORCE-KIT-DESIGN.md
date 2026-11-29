# 力输入套件设计（FORCE-KIT）· 足球 v3 地图 1073741827

> doc-type: D · status: active（2026-11-30 完整数值快照候选；未部署）· updated: 2026-11-30
> 作者=力输入套件子代理 · 读者=接手者/用户复测
> 判据来源：任务书（先设计后实施）+ D818/D820 力通道语义 + D623 Lua 桥 + lintPlan 真跑结果
> UI 当前权威：[HUD-v4.md](HUD-v4.md)。本文 §3 的旧坐标/配色、§5 的 v2→v3 显示方案及 §7
> 的首次部署记录保留为历史，不作为现行布局依据；施力协议与量纲仍以本文为准。

## 0. 一句话

四个数值组件（x/y/z/s）+ 击球预设 + 全按键按钮化：UI 收 (x,y,z,s) → 服务端新图 `zz-force-kit`
按「连线单位向量」语义换算世界系力 → 写发送玩家 `fb_fx/fb_fy/fb_fz` + `fb_f_seq` 自增 → 物理内核
kitLoop 既有 3 拍脉冲窗口施力。内核与面板通过 `src-fb3/physics-step.ts` 共用步长有效范围、
回退值及脉冲拍数；物理算法不因面板改动而改变。

## 1. 信号流（端到端）

**现行候选协议（2026-11-30，离线/结构通过，跨端游戏未验）**：席位由服务器枚举名册后定向推送，
Lua使用缓存席位，不依赖`PlayerSelf`读值。7发送单条`fb_force(seat:int,x:float,y:float,z:float,scale:float,request:int)`，
服务端clamp全量覆盖面板值，再发布三拍净力。每玩家`fb_force_req/fb_force_ok`去重并返回`fb_input(-101,request)`成功接收、
`(-102,request)`角色无效/水平距离过近。重发沿用原始tuple/序号，最多三次，不重复开窗；回执不证明客户端物理已消费。
普通调参仍用`fb_input(key,seat)`，但新施力不再依赖所有历史增量到达。净`fy=V*s*y`，统一内核在外力窗内只补偿一次重力。
来源：`src-fb3/zz-force-kit.ts`、`lua/fb-input.lua`、`scripts/verify-roster-server.mjs`、`scripts/check-hud.mjs`。

下图保留为首次协议历史（固定state=1、载体参数与逐玩家补g已被上述协议取代）：

```
[屏幕按钮 cursor-area / 键盘 7·8·9]      [键盘 1-6（既有）]
        │ game.ServerSignal('fb_input')        │
        │ AddInt(key);AddInt(1);SendSignal()   │
        ▼                                      ▼
  服务端 zz-force-kit（新图 1073741835，挂载体 1082130445）   kitListen（既有，键 1-6 踢球）
        │ 键 31-39/41-45：维护镜像变量 fb_kx/ky/kz/ks/fb_kstep（clamp）
        │ 键 7：读 fbvx/fbvz（玩家位）+ 球实体 1077936163 的 fb_rpx/fb_rp z（球位）
        │      û=normalize(球-玩家)水平单位向量；ŝ=垂直侧向单位向量
        │      T = 3·effective(fb_dt), H = 10/T, V = 5/T
        │      fb_fx = H·s·(x·ûx + z·ŝx)      fb_fz = H·s·(x·ûz + z·ŝz)
        │      fb_fy = effective(fb_g) + V·s·y  fb_f_seq += 1（触发脉冲窗口）
        │ 键 8：fb_fx/fb_fy/fb_fz = 0（只清外力，已有球速保留）
        │ 键 9：镜像复位 (1,0,0,1) 步进×1
        ▼
  物理内核 kitLoop（1082130436）：seq 变化后 FORCE_PULSE_TICKS=3 拍内
  acc = extF − G（y 轴）/ 水平 acc = F；Δv = T·F_net（接触、阻力与限速前）
```

**量纲换算（设计核心，用户口径的数值化）**：
- 1 单位 x（s=1）⇒ Δv = T × (10/T) = **10 m/s 沿连线**（= K1 推射速度）
- 1 单位 y（s=1）⇒ 净上加速度 5/T ⇒ Δvy = **5 m/s**（fb_fy 写 G+净值，内核减 G）
- 1 单位 z（s=1）⇒ **10 m/s 侧向**（û 的水平垂直方向，弧线的侧力近似）
- s 全局倍率 0.1~10

有效参数规则与内核同源：`0.02 < fb_dt < 0.2`，否则 `dt=1/15`；`fb_g>0.1`，否则 `g=9.8`。
`fb_g` 在内核首拍缓存，编辑器修改后要重载地图；一次脉冲执行的三拍内不要热改 `fb_dt`。
表中速度是施力的目标增量，球原有速度、接触、空气阻力与总速上限仍会改变最终速度。

**2026-11-26 修正证据**：真实地图/日志 3513 中 `fb_dt=0.1333000064`、地图 `fb_g=4`，
旧面板却按 `dt=0.04 / g=9.8` 换算，前向单位增量约 **33.32 m/s**（目标 10），
垂直另多 **2.32 m/s** 的重力补偿；总速上限 22 m/s 又会截断高值，表现成调数不线性。
日志 3513 仅有开局心跳，无施力事件；3514 只有打印、无逐节点帧，因此本轮不能据此宣称
「截图那次施力的具体输出已复现」。证据快照=`.gsts/evidence/football-force-20261126/`。

本轮新建的场景显示球为 `1077936168`，参数和物理状态继续放在 `1077936163`，通过
`fb_rball_e` 指向显示球；施力面板与内核的 `fb_dt/fb_g` 均必须读取状态容器。最终候选
`07-complete.candidate.gil` 回读的施力图为 303 节点，28 组步长/重力组合及 6 组边界行为
通过；`scripts/verify-force-kit-graph.mjs <graph.json> 1077936163` 还会沿真实实体线核对
`fb_rpx/fb_rpz/fb_dt/fb_g` 的目标，传显示球 GUID 会被拒绝。候选证据为
`.scratch/football-v2/evidence/2026-11-26-repair/final-force-verify.json`，游戏行为仍待复测。

**预设（对齐 kit-loop.ts:146-157 的 K1-K5 语义）**：

| 预设 | (x, y, z, s) | 折算 Δv | 对应内核常量 |
|---|---|---|---|
| P1 推射 | (1, 0, 0, 1) | 10 m/s 沿线 | K1=10 |
| P2 抽射 | (1, 0.5, 0, 1.6) | 16 前 + 4 上 | K2=16 |
| P3 吊射 | (0.5, 1.2, 0, 1) | 5 前 + 6 上 | K3=7@~50° |
| P4 短传 | (1, 0.1, 0, 1.2) | 12 前 + 0.6 上 | K4=12 |
| P5 弧线 | (1, 0.25, 0.7, 1.4) | 14 前 + 1.75 上 + 9.8 侧 | K5=14+旋 14 的侧力近似 |

## 2. 键位分配（fb_input key 参数，全链无冲突）

| 键 | 语义 | 消费图 |
|---|---|---|
| 1-6 | 踢球（既有） | kitListen（不动） |
| 7 | **施力**（读镜像算力向量） | zz-force-kit |
| 8 | 清力（三力分量清零，不清已有速度） | zz-force-kit |
| 9 | 镜像复位 | zz-force-kit |
| 10, 23-28 | 调参面板（既有） | aimPanel（不动） |
| 31/32 | x −/+ | zz-force-kit |
| 33/34 | y −/+ | zz-force-kit |
| 35/36 | z −/+ | zz-force-kit |
| 37/38 | s −/+ | zz-force-kit |
| 39 | 步进循环 ×0.1→×1→×10 | zz-force-kit |
| 41-45 | 预设 P1-P5 | zz-force-kit |

旧 zz-force-test（1073741832，未挂载）的 7/8/9 探针语义由本套件取代；键盘 7/8/9 标签同步更新。

`zz-force-kit.ts` 的 key 8 只调用 `writeForce(f,0,0,0)`，写载体 `fb_fx/fb_fy/fb_fz`，
不递增 `fb_f_seq`，也不写物理速度槽。因此“清力”不会把已经运动的足球刹停；后续仍由内核
重力、接触、阻力等规则继续演算，不能称“急停”。

## 3. 历史组件布局（v3 首次新增 46 条记录，宿主 1073741863）

以下坐标、配色与早期验证只供考古；现行几何、收起/展开与三态反馈见 [HUD-v4.md](HUD-v4.md)。

坐标=编辑器绝对坐标（1600×900 中心系，y 向上）。热区=client-cursor-area（无视觉，叠在
textbox 上，内缩避 P2）；按钮视觉=client-textbox。**布局已过 qxqy-ui `V.lintPlan` P1-P5
真跑（46 控件 0 issue），判据脚本 `.scratch/football-v2/fk-plan.lua`。**

| 区块 | 控件 | 坐标/尺寸 | 说明 |
|---|---|---|---|
| 标题 | fk_title | 240,640 320×40 fs22 | 「力输入试验台 · 7=施力」 |
| 数值行×4 | fk_vx/fk_vy/fk_vz/fk_vs | 170,{596,552,508,464} 200×44 fs20 | 显示「x 前后 +1.0」 |
| 行按钮 | fk_xm/fk_xp…（8 个 textbox+8 热区） | 310/374,同行 56×44 fs20 | 「−」「+」 |
| 预设 | fk_p1..p5（5 textbox+5 热区） | 104+i·92,404 84×44 fs20 | 推/抽/吊/传/弧 |
| 动作 | fk_apply/fk_clear/fk_reset | 134/262/390,352 116×44 fs20 | 施力7/清力8/复位9 |
| 步进 | fk_step | 505,352 100×44 fs18 | 「步进×1」循环 |
| 状态 | fk_status | 280,306 400×36 fs18 | 最近操作回显 |
| 踢球热区 | fk_kick1..6（6 热区） | 1380,636−(i−1)·48 376×40 | 叠既有 hud_k1..k6 上=按钮化 |

按钮=「textbox 视觉 + cursor-area 命中」二件套（cursor-area 无视觉无文本，官方字段表只有
raycastTarget；CursorEventData 无坐标字段 ⇒ 离散热区是唯一稳妥形态）。raycastTarget=true 由
Lua 运行时置（霜华纪先例 `UI.fieldArea.raycastTarget = true`，pcall 包裹）。

**配色（淡雅，复用 HUD-v1 令牌）**：面板文字 `#E2E9F4` 浅灰 / 标题 `#E8C88A` 描金 /
按钮字 `#FFFDF8` / 预设键 `#B9C3D4` / 施力键描金加粗。禁纯白底纯饱和。

## 4. 新增载体变量（1082130445，5 个 float/int）

`fb_kx`(默认1) `fb_ky`(0) `fb_kz`(0) `fb_ks`(1) `fb_kstep`(int，0=×0.1/1=×1/2=×10，默认1)。
clamp：x/y/z ∈ [−100,100]，s ∈ [0.1,10]——**服务端图与 Lua 镜像双端一致**（aimPanel 漂移教训）。

## 5. 历史 Lua 接线（examples/football/lua/fb-input.lua v2→v3）

本节描述首次接线，不代表现行文字、布局和反馈；当前 UI 以 [HUD-v4.md](HUD-v4.md) 为准。

1. FK 本地镜像 + 渲染：值框文案「x 前后 +1.0」格式化；步进/施力/清力按钮文案；
2. 23 个热区接线：getCtl 缓存 → raycastTarget=true（pcall）→ AddCursorEventListener
   ('CursorClick') → send(key,1) + 本地镜像同步 + 重渲染（不等服务端往返）；
3. 踢球热区 fk_kick1..6 → send(1..6,1)（键盘 1-6 按钮化，移动端可用）；
4. 键盘 7/8/9 标签更新（施力/清力/复位）；OnStart 心跳计数更新；
5. 全部监听 pcall 包裹（真机枚举先行，D561 纪律）。

## 6. 服务端图（examples/football/src-fb3/zz-force-kit.ts，新文件）

- 图 ID **1073741835**（v3 现无主，实施时 `assets:node-graphs` 实核后定），名 `_GSTS_forceKit`；
- 结构复刻 zz-aim-panel：`g.server({id, name}).onSignal(KitSignal.fb_input, …)` + f.* 低层节点；
- multipleBranches 键位分发：31-39 镜像 bump（clampSet 模式）/ 41-45 预设直写 / 7 施力 /
  8 清力 / 9 复位；default 空分支（不吞 1-6/10/23-28）；
- 施力数学：dx=fb_rpx−fbvx, dz=fb_rpz−fbvz, len=√(dx²+dz²)；len<0.05 防御性跳过；
  û=(dx,dz)/len，ŝ=(−dz,dx)/len（z>0 = 面向连线方向的左侧，复测确认手感方向）；
- sqrt 用内核同款节点写法（kit-loop 有先例）；节点预算估算 ~350，远低于 2000 红线；
- 挂载：`assets:mounts attach 1073741835 → 1082130445`（与 kitListen 同宿主）。

## 7. 历史首次部署链（D633 铁律：UI → 图 → 变量 → 最后 Lua 挂载）

本节的 46 条新增数与 Lua v3 为当时记录；现有地图增量更新应使用当前资产盘点和候选安全门，
不能把本节直接当成本轮重建清单。

1. SHA 锁定现图 → 46 条 create+update（每条 --write 自动备份）→ ui list 回读树+坐标；
2. 5 个镜像变量 create → 回读清单；
3. zz-force-kit.ts + `gsts.kit3-forcekit-inject.config.ts` → 编译 → node-graphs 确认 1835 在图 →
   注入（dist CLI，--noinject 不适用，走 football 注入链）；
4. mounts attach → mounts list 回读；
5. **最后**：`assets:scripts update` fb-input.lua v3 → 注册表回读 + 容器挂载完整性检查；
6. maps:resync + 双址 SHA 核对；
7. `gil-node-graph-reading` 回读 1835 真图核验执行流/数据流（读图核验红线）。

## 8. 验证计划（三栏预告）

- **已验证（结构层）**：lintPlan 布局判据；编译通过；.gil 回读（ui 树/变量/挂载/信号/脚本）；
  1835 图回读执行流与源码意图一致。
- **未验证**：真机点击热区是否命中（层序/raycastTarget 真机行为）；施力数值手感。
- **待用户复测**：见 §9。

## 9. 待用户裁决/复测项（实施后不改架构可调）

1. **数值手感**：10/5 m/s 两档目标速度增量与五预设折算（改 zz-force-kit.ts 常量重注入即可）；
2. **z 轴方向直觉**：z>0 是否=直观的「左弧」（ŝ 方向定义，可翻符号）；
3. **面板位置**：按 [HUD-v4.md](HUD-v4.md) 的当前收起/边缘布局复测，确认展开操作、摇杆与
   小地图互不冲突，默认画面能清楚看见 3D 角色与足球；旧左侧中部坐标不再适用；
4. **按钮反馈**：`fb-input.lua` 的 `uiButton` 已注册 Enter/Exit/Down/Up 改色与位移，以及
   Click 短音；离线验证通过，真机可见性、命中与听感待确认，不能再记为“尚未实现按下反馈”。
