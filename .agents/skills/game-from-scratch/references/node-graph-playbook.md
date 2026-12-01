# 节点图生产手册：预算、膨胀、复合、核验

> 主技能只留判据与指针，完整清单在此。适用范围：服务端图（`g.server` DSL）与真实 `.gil` 里已存在的图。

## 1 节点预算（先算后写）

- 单图上限 **2000**（所有复合 impl 递归展开之和；2026-08-31 用户强制更正，实测 `gameNodeCount 2465` 拒载，
  旧 3000 口径作废）。
- 检查：`gsts assets:node-graphs nodes --gil <map.gil>`；`gameNodeCount ≤ 2000` 是硬门槛，
  `direct`（物理节点数）作为优化指标。
- 超限：拆多图，用信号 / 变量变更事件跨图触发；拆复合**不解决**负载（impl 计入宿主图）。

## 2 膨胀模式（性能杀手）

- helper 被 N 个分支调用 = N 份展开。
- **变量代替条件展开**：定时器用 `evt.timerSequenceId` 当索引单次调用（实证 8 分支→1 调用，1846→753 节点）。
- 循环体只物化 1 次；**常量表直接字面量/槽位**，不要走变量读（implTotal 3138→2909）。
- 顺带移除诊断 print / 事件监听。

## 3 复合编写硬规则

- exec 入口链首必须是普通节点（复合调用只作链中/链尾；显式 link 会 `duplicate physical route` 编译失败）。
- 声明 outflows 的 exec 复合必须显式 `f.outflow`。
- `start_timer` 延迟列表不要用 `0.0`。
- `finiteLoop` 的完成流不会自动续到循环后的节点——后续逻辑放在循环体最后一次迭代，或直接用 JS 展开。

## 4 复合生命周期

- 改名 / 改内部实现安全（ID 按定义顺序稳定）。
- **删除定义危险**：ID 前移 → 残留引用类型错位 → 游戏拒载。不要的复合改名保留。
- 改复合集合形状后必须 `tools/check-gil-composite-refs.ts` 全量校验。

## 5 性能优化范式（rubik 实证）

- 定时器序列化（8 块 0.05~0.4s → 4 槽位 0.05~0.20s）。
- 命中块预知（逻辑层表数据直接定块，不再逐位置判断）。
- 合并布尔图变量（如 `is_solved`）。
- 优化后必查 `implTotal` 与 `direct` 两个口径。

## 6 编写后二次核验（防 API 写法 / 编译器 bug）

顺序：`decode-gia` 解码核预期（复合 def / 节点数）→ 注入 → `list-gil-node-graphs` 全景（图名 `_GSTS_` / 节点数）
→ `explain` 逐条核对写的逻辑 → 定点检查（`nodes` 预算 / `scan-gil-signals` pin / `scan-gil-var-pins` /
`check-gil-composite-refs` / layout lint）。

典型问题：API 写法（连线/参数/引脚错、`duplicate physical route`）与编译器 bug（节点爆炸、漏节点、
capture 异常、丢边）。**核验通过才进游戏**，发现问题直接修、不猜测。

## 7 技能分工

| 任务 | 技能 |
|---|---|
| 写 DSL / 受限子集 / 节点爆炸 | `dsl-nodegraph-development` |
| 读真实 `.gil` 图、解释执行流 | `gil-node-graph-reading` |
| 改真实图（节点/引脚/连线/参数） | `gil-node-graph-editing` |
| 客户端图（技能实例/20002 等） | `client-nodegraph-development` |
| 复合库检索/导航 | `composite-docs-navigator`、`docs/composite-library/README.md` |
| 注入后行为取证 | `debug-log-investigator` |
