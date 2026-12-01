# examples/tetris-authority —— 服务端权威链（4 信号，原版 v6.64c 逐字移植）

## 这是什么

重建版（地图 `1073741845`）原先只有一张 102 节点图 + 1 条 `tetris_settle[seat, data:int_list]`
信号：成就在结算时按 9 int 载荷补算、没有逃跑合法性/结算关卡/座位路由/成就事件链。
本目录把**原版 1834 的权威图**（`examples/tetris-settle/src/graph.ts`，v6.38→v6.59 全部修正链，
124 节点）逐字搬过来，只替换目标地图/配置，图逻辑零改动，便于用 IR 断言对齐原版。

4 条信号（与地图注册表逐字一致，改参数必须两端 + 地图注册表同步）：

| 信号 | 方向 | 参数 | 用途 |
| --- | --- | --- | --- |
| `tetris_settle` | 客户端→服务端 | `seat:int` | 主动结算；服务端按进关时长盖好的逃跑合法性/胜负章结算并 `settleStage()` |
| `tetris_ach` | 客户端→服务端 | `id:int, delta:int, seat:int` | 玩法事件逐笔上报；服务端先查→tally→再查→刚达成才推卡 |
| `tetris_ach_toast` | 服务端→客户端 | `id:int` | 成就达成卡（文案在客户端 `copy.lua`） |
| `tetris_seat` | 服务端→客户端 | `seat:int` | 座位号定向推送；客户端回 `tetris_ach(id=98)` ack |

图内定时器：进关 3s boot（全场「逃跑合法 + 失败」+ 起座位 10s/宽限 55s 定时器）、
每 10s 座位补盖、每 55s 宽限盖章（「逃跑合法 + 胜利」，晚进场最晚等一个周期）。

## 文件

| 文件 | 作用 |
| --- | --- |
| `src/graph.ts` | 图源码（原版逐字移植，头注写明移植边界） |
| `src/resources/signals.ts` | 4 条信号定义（与原版一致） |
| `gsts.config.ts` | 生产配置：地图 `1073741845` / 图 `1073741825` |
| `gsts.1073741845.ts` | 同一配置的 per-map 命名（部署脚本约定） |
| `gsts.oracle-1834.ts` | **只读**原版地图 `1073741834` 的预部署验证配置（不注入） |
| `achievements.spec.json` | 成就表对齐 spec（#3 计数 10、稀有度、隐藏、描述、极致「提瓦特之巅」+ 图标） |
| `assets/extreme.jpg` | 极致成就图标 70,005B（从原版地图只读抽取，字节一致） |
| `assert-ir.mjs` | IR/节点断言（124 节点 / queries=4 / branches=4 / changes=2 / toasts=4 / skip=2 …） |

## 命令（全部可复现；注入需 Lead 批准）

```bash
cd E:/h/genshin-ts

# ① 预部署验证（不需要 1845 有信号；编译期从 1834 只读注册表校验 4 条信号 schema）
node dist/src/cli/gsts.js examples/tetris-authority/src/graph.ts \
  -c examples/tetris-authority/gsts.oracle-1834.ts --noinject
node examples/tetris-authority/assert-ir.mjs examples/tetris-authority/dist-1834/graph.json

# ② 1845 注册 4 信号 + 成就表 + 玩家自定义变量之后，才能按生产 config 编译
node dist/src/cli/gsts.js examples/tetris-authority/src/graph.ts \
  -c examples/tetris-authority/gsts.1073741845.ts --noinject

# ③ 注入（破坏性写地图，需批准；先备份；注入后同步 Temp 并回读）
node dist/src/cli/gsts.js examples/tetris-authority/src/graph.ts \
  -c examples/tetris-authority/gsts.1073741845.ts
```

## 已验证 / 未验证

- 已验证（结构层）：`--noinject` exit 0；GIA 124 节点；IR 断言 43/43；节点类型直方图与原版
  `examples/tetris-settle/dist/graph.json` **124/124 类型逐项一致**；图变量 `armed:bool`。
- 已验证（部署候选层，不写地图）：用 `GSTS_LOCALLOW_DIR` 假 LocalLow 根 + 1845 副本串
  `assets:signals update/register --output` → `assets:achievements apply --output` →
  `assets:custom-variables --entity 1086324737 --vars "tetris_seat=0"` 得到候选地图，
  生产 config 编译 exit 0 + 43/43 断言；真实 1845 sha 全程未变。
- **未验证（真机）**：服务端图不在模拟器执行，定时器/逃跑合法性/结算关卡/座位推送/成就卡
  必须等真机试玩日志（判据见 `.scratch/tetris-gap-20261202/server-chain/SERVER-CHAIN.md` §7）。
