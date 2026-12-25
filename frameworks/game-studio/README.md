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
| `node game.mjs find battle` | 列出下方八项。也可直接查“双人共操”“信号交换”“元素图标”“引导设计” |
| `node game.mjs take battle` | 旧工作室工程或 3D 按需补齐 15 个模块并运行八项用例。遇到改过的同名文件会在复制前停止。新 2D 自动带齐，和前五项共用 core_discovery，合计 21 个模块 |
| `node game.mjs icons` | 从本地组件或宿主读取 7 种基础元素与 22 条反应。列依次为类型、名称、原生编号、变体、组合。基础元素只有前三列 |
| `node game.mjs test battle` | 从目录枚举原作相关的 16 组 L0 测试。`doctor` 另测项目内提取的源码 |
| `node game.mjs test music` | 定向运行原版播放器回归，其他条目见 find 的 test 字段 |
| `node game.mjs history music codex 选` | 按复盘绑定的主会话回查用户原话，最多展示五条。仅列明的本地档案 |
| `node game.mjs history physics dsh` | 定向查原工程最近一次 DSH 对话。再加关键词查近期五份，预算 30 MB。材料只用于核对意图 |
| `node game.mjs room` | 用本机模拟器依赖构建 2D 模板网页并测本机八席房间。生成文件会重建，改动写在源码中 |

## 方块大战的多人、元素与引导

`node game.mjs find opening` 的 example 指向宿主 `frameworks/game-studio/battle.lua`，其中每个同名函数都是最小调用。单取一项用 `node game.mjs take opening`。用 `node game.mjs history opening codex 引导` 看玩家当时卡在哪里，用 `node game.mjs history icons codex 元素` 看规则取舍。会话支持原始和压缩两种本地档案。

| 入口 | 设计问题与接线 | 最小反例 |
|---|---|---|
| coop | 先让玩家看懂自己、伙伴和能按的动作。取有序 players 的 assignments，为每组绑定活动对象。元素合作 2–3 人各控一块，4 人才有一对共操。其他游戏自定每盘独控上限 | 稀疏席号不会换错搭档。同盘对象只忽略自己的碰撞 |
| signal | 发送适配器绑定实际身份。房间 60–63 凑齐同版。30 输入、31 补同步到房主，32 增量、33 全量、36 终局到参与端和观战端。20 单独判结算。53→69 是队内标记，54→70 是房间消息 | 旁观者可补帧，不能操作或替队友标记。丢包重请，旧轮迟到不改变当前局 |
| sync | 房主结算，镜像只推进表现。持续状态、附着、事件、追踪、统计、活动块用 9–14 子包。由 encode 发出，apply 还原 | 同一拍多个命中仍可区分。重连后保留产物和变体，重放不重复结算 |
| icons | rect 返回可写节点，view_element.icon 写入 StaticReference。浅底保留，附着余量调图标透明度，同格错位，多格共用重心徽记 | 同格创建顺序颠倒不换位。103026 的 0、1、2 分别为绽放、超绽放、烈绽放，回查要带 variant |
| reaction | 从配对、已有状态和余量决定反应，按同一个结算事件接动效、声音和发现 | 先有草原核再遇火会烈绽放，直接草火相遇会燃烧 |
| opening | 只提示本人能做的一手。用真实缺口练旋转、右移、直落。队内教学再核对搭档、收件人、场次、轮次和版本，重发绝对姿态 | 误落不清行。丢第一包、双方交错操作、终态重发后各端只成功一次 |
| discovery | 本盘有效事件按 kind 合并为 16 种说明。先发现，等时停结束再提示，看详情才消未读，存档还原 | 对手盘和观战不解锁。重复快照不重复弹，重新开局保留已读 |
| charge | 历史满充能浮层。由本作控制权限、跨阈值、已读和退出。传入真实数值和按键 | 手机不出现键盘提示，关闭回调只触发一次 |

这些编号和动作来自原作。新项目用自己的信号定义、原生资源和存档字段。服务端图、完整对局及美术布局从 files 读源码参考。离线用例覆盖 Lua 和本地中继，真实服务端另查图与 f22 日志，客户端另查 f23。第一关撤掉提示后换一次场景，验证玩家能否自己再做对。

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

宿主 `frameworks/game-studio/lessons.json` 保存 18 条共享经验原文。用现有记忆河流插件创建独立工作区，原生 memo-inherit.mjs 增量挂父桶。换机需恢复父桶或从原文经记忆河流重新入库。旧项目仅提供参考。插件路径可设 QXQY_MEMO_RIVER，足球仓库可设 QXQY_FOOTBALL，本机回灌目录可设 QXQY_GAME_SHELF。
