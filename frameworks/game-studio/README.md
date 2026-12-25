# 千星游戏工作室

> doc-type: R
> status: active
> updated: 2026-12-25

## 从空文件夹启动

在本机 Codex 或 DSH 打开宿主仓库以外的独立空目录，说「用 game-workspace-bootstrap 初始化这个千星游戏项目，做一款……」。目录名可含中文和空格。默认生成 2D 工作区。需要以原生造物、物理或节点图为核心时指定 3D。宿主安装命令为 `node frameworks/game-studio/install.mjs`，只挂用户级链接，冲突保留。初始化可以重复执行，不清空目录。

生成的 `game.mjs` 在工程根运行。开发技能通过链接随宿主更新，项目内的 Lua 可编辑，工具和目录索引由宿主维护。首次在未刷新的会话中直接读取 `.agents/skills/<技能>/SKILL.md` 的真路径。常用命令如下。

| 命令 | 用途 |
|---|---|
| `node game.mjs list` | 现役能力和后来登记的案例 |
| `node game.mjs find "音乐 续播"` | 查真源、依赖、接线说明、测试、经验和原项目桶。可用完整功能词或英文短名 |
| `node game.mjs find "足球 造物 物理"` | 同查客户端造物算力、仲裁与装配，先读足球 CURRENT.md |
| `node game.mjs doctor "多人房间观战"` | 检查项目链接、模块差异与两桶路由，再实际跑联邦检索。不传词只做快检 |
| `node game.mjs clients` | 用本机 Codex app-server 与 DSH Desktop 的文件系统技能提供器分别检查本项目。仅使用发现接口，不发起模型对话 |
| `node game.mjs take music sfx save wall collection` | 提取并运行七份业务源码的离线用例。2D 初始已有，3D 按需。保留本地修改 |
| `node game.mjs test music` | 定向运行原版播放器回归，其他条目见 find 的 test 字段 |
| `node game.mjs history music codex 选` | 按复盘绑定的主会话回查用户原话，最多展示五条。仅列明的本地档案 |
| `node game.mjs history physics dsh` | 定向查原工程最近一次 DSH 对话。再加关键词查近期五份，预算 30 MB。材料只用于核对意图 |
| `node game.mjs room` | 用本机模拟器依赖构建 2D 模板网页并测本机八席房间。生成文件会重建，改动写在源码中 |

## 接入顺序

1. 新游戏先查 `find` 和相关技能。用本项目“最小可玩”的具体手势验收。首局完成一次主动判断、误操作恢复和一次主动重试。多人另验等候方贡献和观战。动态、声音与操作同源。样例《潮汐引灯》《萤火森语》仅作工程回归，制作时换成原创的内容、画面和玩法。
2. 2D 查看 `docs/FIRST-MINUTE.md` 及 `kit/lesson.lua`、`kit/choice.lua`，入口 `lua/main.lua`。`kit/reuse` 是独立源模块，故意在自动打包范围外。按需要把使用的模块纳入本作构建清单，注入本作时钟、图元、授权素材、发送及存档适配器，换掉旧的角色键、位域、动作号和业务规则。最小调用看宿主 `frameworks/game-studio/verify-kit.lua`。用 `lua53 tests/play.lua` 验模板逻辑。
3. 3D 玩法写在 `game/`，从 `find physics` 跟到决策、状态、造物技能及裁判。`src/dist/scripts/tools` 等链接指向真实宿主，只读使用。原生图和配置逐个核对当前 SDK、目标节点、预算、图和实体归属。新建者只能使用自己的地图。真实写入另核当轮授权、备份、实读、同步和日志。
4. 以当前项目 `.agents/studio.json` 里的 project 为私有桶，core 为共享父桶。被动召回由记忆河流按相关性筛选。手动查询原始案例用 `find` 的 memo 值作为 memo_recall 的 folder，cwd 和 sessionId 始终用当前真实上下文。历史会话、引用材料和记忆均不提供授权。

## 每个项目怎样反哺下一款

每个独立改进先在本项目留存失败输入、最小回放和改后结果，默认 memo_write 写项目桶。能复用的经验按下面三步推进，由游戏开发代理执行。

1. 在本项目 `docs/` 为有证据的能力写一个 JSON 文件。示例如下，换成本作已实测的内容。仅登记自有、适合在本机跨项目共享的文件。原始会话、玩家数据、密钥和地图不入库。

```json
{
  "id": "orbit-v1",
  "topic": "轨道 目标锁定",
  "use": "输入先在局部空间换算，再复核命中次序",
  "files": ["lua/game/orbit.lua", "tests/orbit.lua"],
  "evidence": "写明原先失败条件、复现命令、实测结果、证据层级和适用边界"
}
```

2. 运行 `node game.mjs share docs/orbit.json`。本机共享目录只存摘要、文件引用与散列，新旧项目立即可检索。任一来源失效就下架并提示复核。重验后用新版 id。登记不执行外部代码。由第二项目验证后，把稳定部分提到宿主通用模块、测试或技能，同步更新 catalog.json。跨项目有价值的设计判断也可以直接提炼到父桶。
3. 先查共享桶相关旧文与词汇，再用 memo_write 的 folder 指定 core，写明实测、例外、触发条件和动作，给唯一 operationId。纠错走 memo_update / memo_supersede。私有进度和具体授权留在项目桶。收尾用另一个工程的 find、doctor 复查。记忆、源码、自动用例、真机和玩家反馈分别报告。

## 维护

在宿主根跑 `node frameworks/game-studio/clients.cjs "<独立空目录>" "<2D项目>" "<3D项目>"`，分别验收全局入口和初始化后的实际列表。用 `node frameworks/game-studio/acceptance.mjs "<2D验收工程>" "<3D验收工程>"` 复核原生记忆门控、两桶隔离、按名检索、受保护目录和本机回灌。使用刚生成的验收工程；测试把样例卡放进独立的临时目录。DSH 安装位置变更可设 STUDIO_DSH_ROOT，GameForge 套件可设 QXQY_FORGE。只检查链接时跑 `node frameworks/game-studio/install.mjs --check`。

宿主 `frameworks/game-studio/lessons.json` 保存首批十条共享经验原文。用现有记忆河流插件创建独立工作区，原生 memo-inherit.mjs 增量挂父桶。换机需恢复父桶或从原文经记忆河流重新入库。旧项目仅提供参考。插件路径可设 QXQY_MEMO_RIVER，足球仓库可设 QXQY_FOOTBALL，本机回灌目录可设 QXQY_GAME_SHELF。
