---
name: genshin-ts-asset-operations
description: 在 Genshin-TS 中操作真实地图 .gil 的“资源”类资产：设置变量（assets:custom-variables / assets:level-variables，含全部类型与 dict）、挂载节点图（assets:node-graphs create + assets:mounts attach/list/detach + GIA 注入链路）、屏幕 UI 控件（assets:ui list/clone/create/update/template）信号（assets:signals inspect/register/update/repair）和**技能变量**（assets:skill-variables create/list，root15 type=30）。当用户提到“设置/写/改变量”“关卡变量”“实体变量”“dict 变量”“挂载节点图/把图挂到实体/图挂载/节点图挂载”“技能配置/技能资产/创建技能”“屏幕控件/UI 空间/UI 按钮/文本框”“信号注册”“**关卡成就/成就配置/极致成就图标**”“assets:xxx 写回”或任何需要修改 .gil 里非静态模型的资源数据时，必须使用本技能，即使没有点名“技能”。**写回/引用前的同类资产盘点同样走本技能**（`references/scripts/audit-map-assets.ts`，**从仓库根全路径调用**：技能变量配置 ID 段在位/空闲判定、单位状态是否已存在及其参数是否已配置）——凡涉及"技能变量 ID/单位状态 ID/状态配置/要不要请用户新建资产"的判断，先盘点再动手。它给出安全写回流程（快照备份→候选验证→回读→写回→报告备份路径）与各资源的 CLI 速查，让模型像做外科手术一样安全改真实地图资源。与 static-gil-model-builder（静态视觉模型/元件/装饰物）、gil-node-graph-editing（节点图内部读-改-写）、verify-injection（GIA 注入）、editor-incremental-gia-investigator（未知 wire 规则的编辑器差分）分工明确，不要混用。
compatibility: Genshin-TS repository with node, tsx, `gsts assets:*` CLI (assets:custom-variables / assets:level-variables / assets:mounts / assets:node-graphs / assets:ui / assets:signals), a user-verifiable real map .gil or fixture.
---

# Genshin-TS资源操作入口

> 最近校验：2026-11-30。详细命令与历史判据按需查 [完整流程](references/full-workflow.md)。

## 动手前的最小自查

- 目标地图、资源种类、当前SHA和本轮写回授权已明确；已有 manifest/交接时先核对其工件。
- 写回流程：锁源SHA→隔离候选→独立回读→展示具体范围→取得确认→备份写回→实际读回＋Temp同步。
- 编译/写回/结构回读/游戏行为分别报告；用户已确认的布局、模型、参数作为保留不变量。
- 改整文件用 src/injector/binary.ts 的 buildFile；header长度与payload一致，gil-header-check应0问题。

## 资源与命令分流

| 任务 | 命令族或技能 |
|---|---|
| 场景/元件只读盘点 | assets:resources list、assets:entities export |
| 关卡/实体/玩家变量 | assets:level-variables、assets:custom-variables |
| 挂载/空图 | assets:mounts、assets:node-graphs create；entity层执行，def-only挂载不代表场景执行 |
| UI/信号 | assets:ui、assets:signals；最小wire已闭合后增量创建 |
| 技能/技能变量 | assets:skill-config、assets:skill-variables |
| 成就/阵营 | assets:achievements、assets:factions |
| 节点图内部 | gil-node-graph-reading + gil-node-graph-editing |
| 静态外观模型 | static-gil-model-builder |
| 未知编码 | editor-incremental-gia-investigator |

参数速查：[asset-cli-reference.md](references/asset-cli-reference.md)。未知参数先查具体命令文档，不试猜形态。

### CLI 动作表与 UI 容器的既成事实（2026-12-01 核验）

- 动作名不在 `--help` 里时，查 `usage()` 或 `src/cli/*.ts` 的 `.command('assets:x')`，不要凭 `--help` 断言「没有这个命令」；`assets:ui|level-variables|mounts` 已改回打印完整动作表。
- 客户端控件只能 `--on container:<容器节点ID>`；CLI create 会自动往容器插 f503，无需「模板侧建子再提升」。
- 模板↔实例：`assets:ui container save-template --instance <实例组ID>` / `container instantiate --container <模板组ID> --layout <布局ID> [--force]`；`assets:ui delete <id>` 预览、`--write --yes` 级联删；模板本体/布局 fail-closed 不可删。
- `maps:create` 写 `Save_Level/<id>/<id>.gil`（子目录）；`assets:level-variables --map-id <id>` 等价于 `--gil`；client-* 控件文本暂不可写（经典文本框可用 `--text`，空串会被当缺值）。

## 通用安全写回七步

0. 地图来源：Win11 LocalLow/miHoYo/原神/BeyondLocal/<uid>/Beyond_Local_Save_Level/<id>/<id>.gil；Temp同UID下。已有精确路径直接使用；首次定位用gsts maps。
1. 锁SHA＋只读导出资源。需要技能变量/单位状态ID时，运行 references/scripts/audit-map-assets.ts 的同类盘点（从仓库根全路径调用）。
2. 生成工作区候选并回读。新信号可在隔离存档根注册，编译读取同一注册表并--noinject；不必提前改真实存档。
3. 展示目标/源SHA/候选SHA与大小/影响/备份/回滚，用户本轮明确写回指令即为确认；确认后沿用，不再重复问。
4. 备份真实Save/Temp/外置文件各自原件，复查所有原件未变再写；结构已验证候选直接复用，不重新生成同内容。
5. 实际GIL独立回读；检查 header/guard/变量pin/复合引用/执行流，Save与Temp同SHA。重复离线数学验证按输入/源码指纹复用，真实读回保留。
5.5 **保存存活门**（目标图从未被编辑器保存过时必做）：让编辑器打开目标图保存一次，再回读 root 数/registryEntries/external/mounts host=活跃实例节点/模板 id/图挂载/Save=Temp sha；1838 先例三存后 9/12、mounts=0。
6. 第一时间告诉用户“已写入并结构回读通过，请重载后试玩”，让试玩与文档收口并行；旧内存重载后再保存。
7. 从部署清单生成状态并精确提交；分已验证/尚未验证/用户游戏确认三栏报告。

### Win11命令入口

~~~powershell
node examples/football/gsts-win.mjs <子命令>
node scripts/py.mjs tools/gil-header-check.py <map.gil>
node scripts/py.mjs tools/gil-guard.py <Save.gil> --temp <Temp.gil>
~~~


### 足球重复交付已资产化

~~~powershell
# 已准备并验证的候选，获得本轮确认后写回（仅在授权部署任务执行）
node examples/football/scripts/deploy-coop-candidate.mjs <证据目录> --write
# release-context.json定票/报告；核实际回读；仅旧票30免context
node examples/football/scripts/sync-release-status.mjs <证据目录> --write-docs
node scripts/commit-scoped.mjs --check -- <本轮精确文件清单>
node scripts/commit-scoped.mjs --message "范围与结果" -- <同一清单>
~~~

用户开始试玩后只做仓库内的审查/文档/工具工作，真实地图保持用户独占。

## 详细规程何时打开

| 情况 | 完整流程章节 |
|---|---|
| CLI输出/子命令/组件分层有歧义 | 通用流程§2各红线 |
| root9整批修改 | 整图级写回安全门 |
| 挂载层级/变量声明/信号注册细节 | 分域操作A及后续相关章节 |
| 回读输出相同但游戏拒载 | 原始wire对照，配合日志技能 |
| donor/全量矩阵/故障排查 | 对应参考，不整篇重载 |

原有规则与案例保存在完整流程，入口不复制全部历史。能力判断按文档面→代码配置面→真实证据，知识缺口交由用户裁决最小差分。
